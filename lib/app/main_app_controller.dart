import 'dart:async';

import 'package:audio_service/audio_service.dart' show AudioProcessingState;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/audio/recent_audio_stub.dart'
    if (dart.library.io) 'package:flow_music/core/audio/recent_audio_io.dart';
import 'package:flow_music/core/audio/remote_audio_proxy_stub.dart'
    if (dart.library.io) 'package:flow_music/core/audio/remote_audio_proxy_io.dart';
import 'package:flow_music/core/connectivity/network_change_watcher.dart';
import 'package:flow_music/core/routes/app_navigator_key.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/core/utils/main_controller.dart';
import 'package:flow_music/features/autoplay/data/audio_cache_stub.dart'
    if (dart.library.io) 'package:flow_music/features/autoplay/data/audio_cache_io.dart';
import 'package:flow_music/features/autoplay/data/shared_youtube_client.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/autoplay_queue_controller.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/cache_status_controller.dart';
import 'package:flow_music/features/home/data/location_service.dart';
import 'package:flow_music/features/home/presentation/controllers/home_view_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/autoplay_enabled_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/repeat_mode_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final mainAppControllerProvider = Provider<MainAppController>(
  MainAppController.new,
);

class MainAppController {
  MainAppController(this.ref);

  final Ref ref;
  DateTime? _lastLocationPromptAt;
  bool _wasInBackground = false;
  final List<ProviderSubscription<Object?>> _subscriptions = [];
  StreamSubscription<AudioProcessingState>? _playerReady;
  NetworkChangeWatcher? _network;

  void initialize() {
    flowAudioHandler.onTrackComplete = handleTrackComplete;
    ref.read(songController).onVideoComplete = handleTrackComplete;
    flowAudioHandler.onSkipToNext = handleSkipToNext;
    flowAudioHandler.onSkipToPrevious = handleSkipToPrevious;
    flowAudioHandler.prepareNextTrack = _prepareNextTrack;
    flowAudioHandler.onAutoAdvanced = _handleAutoAdvanced;
    flowAudioHandler.onPlaybackError = _handlePlaybackError;
    flowAudioHandler.refreshStalledTrack = _refreshStalledTrack;
    flowAudioHandler.isOffline = () =>
        hasNoNetwork(ref.read(connectionTypesProvider));
    watchRecentAudio(
      isInUse: (id) =>
          flowAudioHandler.mediaItem.value?.id == id ||
          flowAudioHandler.queuedNextId == id,
      // La siguiente podia estar encolada desde un archivo que ya no existe.
      onCleared: () => unawaited(flowAudioHandler.refreshQueuedNext()),
    );
    flowAudioHandler.onListened = (id) => unawaited(
      keepListenedAudio(
        id,
        canDownload: () => isOnWifi(ref.read(connectionTypesProvider)),
      ),
    );
    if (!kIsWeb) _watchNetworkChanges();
    _watchNativeQueueInputs();
    _holdPrefetchUntilPlaying();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_promptCountryLocationAccessIfNeeded());
    });
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      subscription.close();
    }
    _subscriptions.clear();
    unawaited(_playerReady?.cancel());
    _playerReady = null;
    ref.read(autoplayQueueControllerProvider.notifier).canPrefetch = null;
    flowAudioHandler.prepareNextTrack = null;
    flowAudioHandler.onAutoAdvanced = null;
    flowAudioHandler.refreshStalledTrack = null;
    flowAudioHandler.isOffline = null;
    flowAudioHandler.onListened = null;
    _network?.dispose();
    _network = null;
    flowAudioHandler.onPlaybackError = null;
    final controller = ref.read(songController);
    if (controller.onVideoComplete == handleTrackComplete) {
      controller.onVideoComplete = null;
    }
    if (flowAudioHandler.onTrackComplete == handleTrackComplete) {
      flowAudioHandler.onTrackComplete = null;
    }
    if (flowAudioHandler.onSkipToNext == handleSkipToNext) {
      flowAudioHandler.onSkipToNext = null;
    }
    if (flowAudioHandler.onSkipToPrevious == handleSkipToPrevious) {
      flowAudioHandler.onSkipToPrevious = null;
    }
  }

  /// La precarga de la cola espera a que la cancion elegida haya cargado.
  void _holdPrefetchUntilPlaying() {
    final queue = ref.read(autoplayQueueControllerProvider.notifier);
    queue.canPrefetch = _hasLoaded;
    _playerReady = flowAudioHandler.playbackState
        .map((state) => state.processingState)
        .distinct()
        .where((state) => state == AudioProcessingState.ready)
        .listen((_) {
          _failedInARow = 0;
          queue.resumePrefetch();
        });
    // El video y la web no pasan por el reproductor de audio.
    _subscriptions.add(
      ref.listen<bool>(
        songController.select((controller) => controller.isLoading),
        (_, loading) {
          if (!loading) queue.resumePrefetch();
        },
      ),
    );
    _subscriptions.add(
      ref.listen<bool>(
        songController.select((controller) => controller.playbackFailed),
        (_, failed) {
          if (failed) unawaited(_rememberFailureWithoutNetwork());
        },
      ),
    );
  }

  bool _hasLoaded(String videoId) {
    if (kIsWeb) return true;
    final controller = ref.read(songController);
    // Si fallo ya no hay a quien quitarle la red, y la cola sigue haciendo falta.
    if (controller.playbackFailed && controller.currentVideoId == videoId) {
      return true;
    }
    if (controller.currentMode == PlaybackMode.video) {
      return !controller.isLoading && controller.currentVideoId == videoId;
    }
    if (flowAudioHandler.mediaItem.value?.id != videoId) return false;
    final state = flowAudioHandler.playbackState.value.processingState;
    return state == AudioProcessingState.ready ||
        state == AudioProcessingState.completed;
  }

  /// Mantiene la pista encolada en el reproductor nativo alineada con la
  /// cola de autoplay y con los ajustes de repetir y autoplay.
  bool get _shouldRepeatCurrent {
    final queue = ref.read(autoplayQueueControllerProvider);
    return ref.read(repeatModeControllerProvider) ||
        (queue.isCollection && queue.totalTracks == 1);
  }

  void _watchNativeQueueInputs() {
    unawaited(flowAudioHandler.setRepeatCurrent(_shouldRepeatCurrent));
    _subscriptions
      ..add(
        ref.listen<bool>(
          autoplayQueueControllerProvider.select(
            (queue) => queue.isCollection && queue.totalTracks == 1,
          ),
          (_, _) {
            unawaited(flowAudioHandler.setRepeatCurrent(_shouldRepeatCurrent));
          },
        ),
      )
      ..add(
        ref.listen<bool>(repeatModeControllerProvider, (_, repeat) {
          unawaited(flowAudioHandler.setRepeatCurrent(_shouldRepeatCurrent));
        }),
      )
      ..add(
        ref.listen<String?>(
          songController.select((controller) => controller.currentVideoId),
          (_, videoId) {
            if (videoId == null) return;
            ref.read(homeViewProvider.notifier).followPlayingSong(videoId);
            _recordInYouTubeAccount(videoId);
          },
        ),
      )
      ..add(
        ref.listen<bool>(autoplayEnabledControllerProvider, (_, _) {
          unawaited(flowAudioHandler.refreshQueuedNext());
        }),
      )
      ..add(
        ref.listen<String?>(
          autoplayQueueControllerProvider.select(
            (queue) => queue.next?.videoId,
          ),
          (_, nextId) {
            if (flowAudioHandler.queuedNextId == nextId) return;
            unawaited(flowAudioHandler.refreshQueuedNext());
          },
        ),
      );
  }

  /// Cuenta la cancion en el historial de YouTube Music de la cuenta
  /// conectada, para que sus recomendaciones aprendan de lo que suena aqui.
  void _recordInYouTubeAccount(String videoId) {
    final repository = ref.read(youtubeMusicAccountRepositoryProvider);
    if (repository == null || videoId.isEmpty) return;
    unawaited(
      repository.recordPlayback(videoId).catchError((Object error) {
        debugPrint('Could not record $videoId in YouTube history: $error');
      }),
    );
  }

  /// Siguiente pista del autoplay para la playlist nativa, o `null` si la
  /// pista actual no viene de la cola (radio, video, repetir, autoplay off).
  Future<QueuedTrack?> _prepareNextTrack(String currentId) async {
    if (!ref.read(autoplayEnabledControllerProvider) &&
        !ref.read(autoplayQueueControllerProvider).isCollection) {
      return null;
    }
    if (ref.read(repeatModeControllerProvider)) return null;
    final controller = ref.read(songController);
    if (controller.currentMode != PlaybackMode.audio) return null;
    if (controller.currentVideoId != currentId) return null;
    final queue = ref.read(autoplayQueueControllerProvider);
    if (queue.current?.videoId != currentId) return null;

    final next = await ref
        .read(autoplayQueueControllerProvider.notifier)
        .peekNextResolved();
    if (next == null) return null;
    if (ref.read(songController).currentVideoId != currentId) return null;
    return controller.queuedTrackFor(next);
  }

  /// El reproductor nativo paso solo a [id]: avanza la cola y la cancion
  /// actual sin volver a cargar el audio.
  ///
  /// Se busca [id] en toda la cola: si la cola cambio despues de encolar la
  /// pista (p. ej. una recarga lenta con datos moviles), quedarse en la
  /// anterior impedia encolar la que sigue y la musica se detenia.
  Future<void> _handleAutoAdvanced(String id) async {
    final queue = ref.read(autoplayQueueControllerProvider);
    final notifier = ref.read(autoplayQueueControllerProvider.notifier);
    final index = queue.upcoming.indexWhere((song) => song.videoId == id);
    NextTrack? track;
    if (index >= 0) {
      track = notifier.playUpcomingAt(index);
    } else if (queue.next?.videoId == id) {
      // Una coleccion que vuelve a empezar: la siguiente esta en `played`.
      track = await notifier.playNext();
    }
    if (track?.suggestion.videoId != id) track = null;
    final playingId = flowAudioHandler.mediaItem.value?.id;
    debugPrint(
      'Auto-advanced to $id: queue index $index, '
      'track ${track != null}, playing $playingId',
    );
    if (playingId != id) return;
    _queueStartedId = id;
    ref.read(songController).adoptNativeAdvance(id: id, track: track);
  }

  Future<void> handleTrackComplete() async {
    final controller = ref.read(songController);
    final completedMode = controller.currentMode;
    if (ref.read(repeatModeControllerProvider)) {
      if (completedMode == PlaybackMode.video) {
        await controller.replayCurrentVideo();
        return;
      }
      final player = flowAudioHandler.player;
      await player.seek(Duration.zero);
      await player.resume();
      return;
    }

    if (!ref.read(autoplayEnabledControllerProvider) &&
        !ref.read(autoplayQueueControllerProvider).isCollection) {
      return;
    }
    if (completedMode == PlaybackMode.audio) {
      _alignQueueWithFinished(flowAudioHandler.mediaItem.value?.id);
    }
    final next = await ref
        .read(autoplayQueueControllerProvider.notifier)
        .playNext();
    debugPrint('Track complete: next ${next?.suggestion.videoId}');
    await _playQueueTrack(next, mode: completedMode);
  }

  /// Si la app no adopto la pista que el reproductor paso solo, la cola
  /// seguia en la anterior y al terminar se repetia la que acababa de sonar.
  void _alignQueueWithFinished(String? finishedId) {
    final queue = ref.read(autoplayQueueControllerProvider);
    if (finishedId == null || queue.current?.videoId == finishedId) return;
    final index = queue.upcoming.indexWhere(
      (song) => song.videoId == finishedId,
    );
    if (index < 0) return;
    debugPrint('Queue was behind the player; moving it to $finishedId');
    ref.read(autoplayQueueControllerProvider.notifier).playUpcomingAt(index);
  }

  Future<void> handleSkipToNext() async {
    final next = await ref
        .read(autoplayQueueControllerProvider.notifier)
        .playNext();
    await _playQueueTrack(next);
  }

  Future<void> handleSkipToPrevious() async {
    final previous = ref
        .read(autoplayQueueControllerProvider.notifier)
        .playPrevious();
    if (previous == null) {
      await flowAudioHandler.seek(Duration.zero);
      return;
    }
    await _playQueueTrack(previous);
  }

  void handleAppLifecycleState(AppLifecycleState state) {
    debugPrint('App lifecycle: ${state.name}');
    unawaited(
      flowAudioHandler.setAppInBackground(state != AppLifecycleState.resumed),
    );
    switch (state) {
      case AppLifecycleState.detached:
        unawaited(clearAudioCache());
      case AppLifecycleState.resumed:
        if (_wasInBackground) {
          _wasInBackground = false;
          _refreshNetworkConnections();
          unawaited(_network?.check());
        }
        unawaited(_promptCountryLocationAccessIfNeeded());
      case AppLifecycleState.paused:
        _wasInBackground = true;
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
        break;
    }
  }

  /// Al volver de segundo plano, las conexiones guardadas con YouTube y
  /// googlevideo pueden estar cortadas; reutilizarlas hacia que la siguiente
  /// cancion no sonara.
  void _refreshNetworkConnections() {
    refreshSharedYoutubeExplode();
    refreshRemoteAudioConnections();
  }

  /// Un atasco puede venir de una conexion muerta: el enlace nuevo se pide y
  /// se baja por conexiones nuevas.
  ///
  /// Con una red muy lenta el pedido puede durar mas que la espera del
  /// reproductor; el siguiente reintento aprovecha el que sigue en camino.
  Future<QueuedTrack?> _refreshStalledTrack(String id) {
    final pending = _pendingLink;
    if (pending != null && pending.$1 == id) return pending.$2;
    _refreshNetworkConnections();
    final request = ref.read(songController).freshStreamFor(id);
    _pendingLink = (id, request);
    void forget() {
      if (identical(_pendingLink?.$2, request)) _pendingLink = null;
    }

    request.then<void>((_) => forget(), onError: (Object _) => forget());
    return request;
  }

  (String, Future<QueuedTrack?>)? _pendingLink;

  void _watchNetworkChanges() {
    _network = NetworkChangeWatcher(
      changes: Connectivity().onConnectivityChanged,
      check: ref.read(connectionTypesProvider),
      onChanged: () => unawaited(_handleNetworkChange()),
    );
  }

  /// Al pasar de wifi a datos (o al reves) nada de la red anterior sirve: se
  /// renuevan las conexiones, los enlaces precargados y la pista encolada.
  Future<void> _handleNetworkChange() async {
    debugPrint('Network changed; renewing connections and links');
    _refreshNetworkConnections();
    _pendingLink = null;
    final controller = ref.read(songController);
    final failed = _failedWithoutNetwork;
    _failedWithoutNetwork = null;
    final queue = ref.read(autoplayQueueControllerProvider.notifier);
    queue.forgetNetworkLinks();
    if (failed != null &&
        controller.playbackFailed &&
        controller.playbackRevision == failed.$1 &&
        DateTime.now().difference(failed.$2) < _resumeWindow) {
      return controller.resumePlayback();
    }
    await flowAudioHandler.handleNetworkChange();
    queue.resumePrefetch();
  }

  void handleCacheStatusChanged(CacheStatus? previous, CacheStatus next) {
    if (!next.shouldShowDialog) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showDiskFullDialog();
    });
  }

  /// Canciones seguidas que se pueden saltar si no suenan, antes de rendirse.
  static const _maxSkippedTracks = 3;

  /// Cancion que la cola puso a sonar, sin que se tocara en una lista.
  String? _queueStartedId;

  /// Canciones seguidas de la cola que no cargaron ni con reintentos.
  int _failedInARow = 0;

  /// Peticion que fallo por falta de red, para retomarla cuando vuelva.
  (int, DateTime)? _failedWithoutNetwork;

  /// Pasado este rato ya nadie espera la cancion: no debe sonar sola.
  static const _resumeWindow = Duration(minutes: 10);

  Future<void> _rememberFailureWithoutNetwork() async {
    final controller = ref.read(songController);
    final revision = controller.playbackRevision;
    if (await hasNoNetwork(ref.read(connectionTypesProvider)) &&
        controller.playbackFailed &&
        controller.playbackRevision == revision) {
      _failedWithoutNetwork = (revision, DateTime.now());
    }
  }

  /// El audio no cargo ni con reintentos. Si la cancion la puso la cola, se
  /// pasa a la siguiente: con la pantalla bloqueada nadie puede reintentar.
  Future<void> _handlePlaybackError(Object error) async {
    final controller = ref.read(songController);
    await controller.playAsVideoAfterAudioFailure(error);
    final id = controller.currentVideoId;
    if (!controller.playbackFailed || id == null || id != _queueStartedId) {
      return;
    }
    final revision = controller.playbackRevision;
    if (await hasNoNetwork(ref.read(connectionTypesProvider)) ||
        controller.playbackRevision != revision ||
        ref.read(repeatModeControllerProvider) ||
        _failedInARow >= _maxSkippedTracks) {
      return;
    }
    _failedInARow++;
    debugPrint('Skipping $id: audio never loaded');
    final queue = ref.read(autoplayQueueControllerProvider.notifier);
    await _playQueueTrack(await queue.playNext());
  }

  Future<void> _playQueueTrack(NextTrack? next, {PlaybackMode? mode}) async {
    final controller = ref.read(songController);
    final queue = ref.read(autoplayQueueControllerProvider.notifier);
    var track = next;
    for (var attempt = 0; track != null; attempt++) {
      final playing = _playTrack(controller, track, mode: mode);
      final revision = controller.playbackRevision;
      await playing;
      // Sin red fallarian todas: la cancion se queda a la espera de un
      // reintento en vez de saltarse la cola.
      final offline =
          controller.playbackFailed &&
          await hasNoNetwork(ref.read(connectionTypesProvider));
      if (offline || controller.playbackRevision != revision) return;
      // Una cancion que YouTube no entrega no debe detener el autoplay.
      if (!controller.playbackFailed || attempt >= _maxSkippedTracks) return;
      debugPrint('Skipping ${track.suggestion.videoId}: playback failed');
      track = await queue.playNext();
    }
  }

  Future<void> _playTrack(
    SongController controller,
    NextTrack next, {
    PlaybackMode? mode,
  }) async {
    final suggestion = next.suggestion;
    _queueStartedId = suggestion.videoId;
    controller.preloadMetadata(
      videoId: suggestion.videoId,
      title: suggestion.displayText,
      author: suggestion.channelTitle,
      thumbnailUrl: suggestion.thumbnailUrl,
    );
    if ((mode ?? controller.currentMode) == PlaybackMode.video) {
      await controller.playVideo(id: next.suggestion.videoId);
      return;
    }
    final resolved = next.resolved;
    if (resolved != null) {
      await controller.playPrefetched(resolved);
      return;
    }
    await controller.playAudio(id: next.suggestion.videoId);
  }

  void _showDiskFullDialog() {
    final status = ref.read(cacheStatusControllerProvider);
    if (!status.shouldShowDialog) return;

    final navigatorContext = _navigatorDialogContext;
    if (navigatorContext == null) return;

    ref.read(cacheStatusControllerProvider.notifier).acknowledge();
    showDialog<void>(
      context: navigatorContext,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(Icons.sd_card_alert_rounded),
          title: Text(LocaleKeys.storage_full_title.tr()),
          content: Text(LocaleKeys.storage_full_message.tr()),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(LocaleKeys.understood.tr()),
            ),
          ],
        );
      },
    );
  }

  // Location is used only while the app is open to choose country-based
  // recommendations. Coordinates are never stored or sent to a backend.
  Future<void> _promptCountryLocationAccessIfNeeded() async {
    final lastPromptAt = _lastLocationPromptAt;
    if (lastPromptAt != null &&
        DateTime.now().difference(lastPromptAt) < const Duration(minutes: 10)) {
      return;
    }

    const locationService = LocationService();
    final status = await locationService.locationAccessStatus();
    if (status == LocationAccessStatus.available ||
        status == LocationAccessStatus.webUnsupported) {
      return;
    }

    final messenger = ref.read(mainController).scaffoldMessage.currentState;
    if (messenger == null) return;
    _lastLocationPromptAt = DateTime.now();

    final message = switch (status) {
      LocationAccessStatus.serviceDisabled =>
        'Activa la ubicacion para sugerirte musica popular de tu pais.',
      LocationAccessStatus.permissionDenied =>
        'Permite la ubicacion para sugerirte musica popular de tu pais.',
      LocationAccessStatus.permissionDeniedForever =>
        'Habilita la ubicacion desde ajustes para sugerirte musica por pais.',
      LocationAccessStatus.available ||
      LocationAccessStatus.webUnsupported => '',
    };

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          // Con accion, Flutter deja el aviso fijo hasta que se cierra a mano
          // y tapaba los controles del reproductor. Los exitos ya salen del
          // pais del telefono, asi que basta con mostrarlo unos segundos.
          persist: false,
          duration: const Duration(seconds: 6),
          action: SnackBarAction(
            label: 'Ajustes',
            onPressed: () {
              switch (status) {
                case LocationAccessStatus.serviceDisabled:
                  unawaited(locationService.openDeviceLocationSettings());
                case LocationAccessStatus.permissionDenied:
                  unawaited(locationService.requestLocationAccess());
                case LocationAccessStatus.permissionDeniedForever:
                  unawaited(locationService.openAppLocationSettings());
                case LocationAccessStatus.available:
                case LocationAccessStatus.webUnsupported:
                  break;
              }
            },
          ),
        ),
      );
  }

  BuildContext? get _navigatorDialogContext {
    final navigatorKey = ref.read(appNavigatorKeyProvider);
    return navigatorKey.currentContext ?? navigatorKey.currentState?.context;
  }
}
