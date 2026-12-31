import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart' as ja;

import 'background_time.dart';
import 'desktop_audio_engine_stub.dart'
    if (dart.library.io) 'desktop_audio_engine_io.dart';
import 'flow_player.dart';
import 'recent_audio_stub.dart' if (dart.library.io) 'recent_audio_io.dart';
import 'remote_audio_proxy_stub.dart'
    if (dart.library.io) 'remote_audio_proxy_io.dart';

export 'flow_player.dart';

late final FlowAudioHandler flowAudioHandler;

const networkAudioExtraKey = 'networkAudio';

Future<FlowAudioHandler> initFlowAudioHandler() async {
  registerDesktopAudioEngine();
  final session = await AudioSession.instance;
  await session.configure(const AudioSessionConfiguration.music());

  flowAudioHandler = await AudioService.init(
    builder: FlowAudioHandler.new,
    config: const AudioServiceConfig(
      androidNotificationChannelId:
          'com.victorflores.streambeatmusic.channel.audio',
      androidNotificationChannelName: 'Reproduccion de audio',
      androidNotificationChannelDescription:
          'Controles de reproduccion de StreamBeat',
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      androidNotificationClickStartsActivity: true,
      rewindInterval: Duration(seconds: 10),
      fastForwardInterval: Duration(seconds: 10),
    ),
  );

  return flowAudioHandler;
}

/// Pista lista para reproducirse o encolarse en el reproductor nativo.
@immutable
class QueuedTrack {
  const QueuedTrack({
    required this.id,
    required this.title,
    required this.artist,
    this.artUrl,
    this.duration,
    this.filePath,
    this.url,
    this.retryUrl,
    this.mimeType,
    this.requestHeaders = const {},
    this.proxyRemoteSource = false,
    this.contentLength,
  }) : assert(filePath != null || url != null);

  final String id;
  final String title;
  final String artist;
  final String? artUrl;
  final Duration? duration;

  /// Copia local (descarga, cache o modo sin conexion). Tiene prioridad.
  final String? filePath;
  final String? url;
  final String? retryUrl;
  final String? mimeType;
  final Map<String, String> requestHeaders;

  /// Sirve la URL a traves del proxy local (necesario en iOS para YouTube).
  final bool proxyRemoteSource;
  final int? contentLength;

  MediaItem toMediaItem() {
    final art = artUrl;
    final knownDuration = duration;
    return MediaItem(
      id: id,
      title: title.isEmpty ? 'StreamBeat' : title,
      artist: artist.isEmpty ? 'StreamBeat' : artist,
      artUri: art == null || art.isEmpty ? null : Uri.parse(art),
      extras: {networkAudioExtraKey: filePath?.isNotEmpty != true},
      duration: knownDuration != null && knownDuration > Duration.zero
          ? knownDuration
          : null,
    );
  }
}

/// Reproductor de la app sobre `just_audio`, conectado a `audio_service`.
///
/// El autoplay no depende de que Dart despierte al terminar una cancion: en
/// cuanto una pista empieza, se pide la siguiente ([prepareNextTrack]) y se
/// agrega a la playlist nativa (AVQueuePlayer en iOS, ExoPlayer en Android).
/// Al terminar, el sistema pasa solo a la siguiente aunque iOS tenga la app
/// en segundo plano; Dart solo se entera despues ([onAutoAdvanced]) para
/// actualizar la cola, el historial y la interfaz.
class FlowAudioHandler extends BaseAudioHandler with SeekHandler {
  FlowAudioHandler({
    ja.AudioPlayer? audioPlayer,
    this.stallTimeout = const Duration(seconds: 10),
    this.silentEndGrace = const Duration(milliseconds: 1500),
    Duration stallCheckInterval = const Duration(seconds: 1),
  }) : _stallCheckInterval = stallCheckInterval,
       _player =
           audioPlayer ?? ja.AudioPlayer(useProxyForRequestHeaders: false) {
    _subscriptions
      ..add(
        _player.playerStateStream.listen(
          _onPlayerState,
          onError: _onPlayerStreamError,
        ),
      )
      ..add(_player.currentIndexStream.listen(_onCurrentIndex))
      ..add(_player.durationStream.listen(_onDuration))
      ..add(
        _player
            .createPositionStream(
              minPeriod: positionUpdateInterval,
              maxPeriod: positionUpdateInterval,
            )
            .listen(_onPosition),
      )
      ..add(_player.errorStream.listen(_onPlayerError));
    unawaited(_watchSystemPauses());
  }

  /// just_audio pausa por su cuenta en una llamada o al quitar los auriculares,
  /// pero solo si ya sonaba: una cancion que aun carga no debe arrancar luego
  /// por el altavoz.
  Future<void> _watchSystemPauses() async {
    try {
      final session = await AudioSession.instance;
      if (_disposed) return;
      _subscriptions
        ..add(session.becomingNoisyEventStream.listen((_) => systemPaused()))
        ..add(
          session.interruptionEventStream.listen((event) {
            if (event.type == AudioInterruptionType.duck) return;
            systemInterrupted(event.begin);
          }),
        );
    } catch (error) {
      debugPrint('Could not watch audio interruptions: $error');
    }
  }

  @visibleForTesting
  void markCurrentStarted() => _currentStarted = true;

  @visibleForTesting
  void systemPaused() {
    _pausedByUser = true;
    _stalledSince = null;
    _broadcastPlaybackState();
  }

  @visibleForTesting
  void systemInterrupted(bool begin) {
    _interrupted = begin;
    _stalledSince = null;
  }

  bool _disposed = false;

  final ja.AudioPlayer _player;

  /// Vista del reproductor para la interfaz.
  late final FlowPlayer player = FlowPlayer(
    _player,
    onSetVolume: setUserVolume,
  );

  /// Volumen que elige el usuario (o la normalizacion) en el reproductor.
  double _userVolume = 1;

  /// Nivel del fundido de entrada/salida, 0..1. Fuera de un fundido es 1.
  ///
  /// El volumen nativo es siempre `_userVolume * _fadeLevel`: asi un fundido
  /// no pisa el volumen del usuario ni el silencio deja una cancion muda.
  double _fadeLevel = 1;

  /// Cambia el volumen elegido por el usuario sin tocar el fundido en curso.
  Future<void> setUserVolume(double volume) {
    _userVolume = volume.clamp(0.0, 1.0).toDouble();
    return _player.setVolume(_userVolume * _fadeLevel);
  }

  Future<void> _setFadeLevel(double level) {
    _fadeLevel = level.clamp(0.0, 1.0).toDouble();
    return _player.setVolume(_userVolume * _fadeLevel);
  }

  /// Revisa cada segundo que ningun fundido cortado deje la pista muda y que
  /// ninguna pista se quede en su final sin avisar.
  Timer? _volumeGuard;

  void _startVolumeGuard() {
    _volumeGuard ??= Timer.periodic(const Duration(seconds: 1), (_) {
      _restoreSilentVolume();
      // La posicion deja de emitirse cuando se queda quieta en el final.
      _checkSilentEnd(_player.position);
    });
  }

  void _stopVolumeGuard() {
    _volumeGuard?.cancel();
    _volumeGuard = null;
  }

  /// Reproduce silencio mientras Dart cambia de cancion sin cola nativa.
  ///
  /// iOS suspende una app de audio en segundo plano en cuanto deja de sonar.
  /// Si la siguiente cancion no llego a encolarse, el cambio depende de Dart y
  /// este reproductor evita que el audio se detenga entre una y otra.
  late final ja.AudioPlayer _gapPlayer = ja.AudioPlayer(
    handleInterruptions: false,
  );
  static const _gapAsset = 'assets/audio/silence.wav';
  bool _gapLoaded = false;

  final List<StreamSubscription<Object?>> _subscriptions = [];

  /// Id de la pista que suena (la etiqueta de su fuente nativa).
  String? _currentId;

  /// Id de la pista ya agregada a la playlist nativa detras de la actual.
  String? _queuedNextId;

  /// Pista agregada a la playlist nativa; al pasar a ella, el vigilante de
  /// atascos debe recargar esta y no la que termino.
  QueuedTrack? _queuedNextTrack;

  Duration _duration = Duration.zero;
  bool _hasTrustedDuration = false;

  /// Evita procesar dos veces el fin de la misma pista.
  bool _completionHandled = false;

  /// La pista actual llego a sonar; un error despues de esto se trata como
  /// fin de pista para que el autoplay continue.
  bool _currentStarted = false;
  bool _repeatCurrent = false;
  PlayerState? _lastLoggedState;

  /// Identifica la carga mas reciente. Las cargas pueden terminar fuera de
  /// orden cuando el usuario toca varias canciones rapidamente; solo la mas
  /// nueva puede publicar estado, iniciar un fade o reportar un error.
  int _sourceGeneration = 0;

  /// Invalida las peticiones de "siguiente pista" de una pista anterior.
  int _queueGeneration = 0;

  static const Duration _fadeOutDuration = Duration(milliseconds: 2500);
  static const Duration _fadeInDuration = Duration(milliseconds: 700);
  static const Duration _fadeStep = Duration(milliseconds: 50);
  bool _smoothTransitions = true;
  bool _appInBackground = false;
  bool get _useFades => _smoothTransitions && !_appInBackground;

  /// Los temporizadores de Dart no deben controlar el volumen en segundo
  /// plano: pueden suspenderse dejando el reproductor nativo en silencio.
  Future<void> setAppInBackground(bool value) async {
    _appInBackground = value;
    if (value) {
      _fadeGeneration++;
      _fadeOutStarted = false;
      await _setFadeLevel(1);
    }
  }

  bool _fadeOutStarted = false;
  int _fadeGeneration = 0;

  /// Ultimo paso de un fundido; sin pasos recientes el volumen debe ser 1.
  DateTime? _lastFadeStep;
  static const _fadeIdle = Duration(seconds: 2);

  /// Hook fired when the current track finishes and nothing was queued
  /// natively. The app wires this to the autoplay queue.
  Future<void> Function()? onTrackComplete;
  Future<void> Function()? onSkipToNext;
  Future<void> Function()? onSkipToPrevious;

  /// Devuelve la pista que debe sonar despues de [currentId], o `null` si no
  /// hay que encolar nada (autoplay apagado, repetir activo, radio, etc.).
  Future<QueuedTrack?> Function(String currentId)? prepareNextTrack;

  /// Avisa que el reproductor nativo paso solo a la pista [id].
  Future<void> Function(String id)? onAutoAdvanced;

  /// Disparado cuando la fuente no se puede reproducir. La UI lo usa para
  /// avisar al usuario en vez de dejar el reproductor colgado en "loading".
  Future<void> Function(Object error)? onPlaybackError;

  /// Pide de nuevo el enlace de la pista [id] cuando su audio se queda
  /// cargando. Devuelve `null` si no hay uno mejor; entonces se reintenta con
  /// el mismo.
  Future<QueuedTrack?> Function(String id)? refreshStalledTrack;

  /// Dice si el telefono no tiene ninguna red. Entonces los reintentos esperan
  /// en vez de gastarse.
  Future<bool> Function()? isOffline;

  /// Tiempo que una pista de red puede pasar sin recibir nada antes de
  /// reintentar. Una red lenta que avanza no se interrumpe.
  final Duration stallTimeout;

  /// Tiempo que una pista puede quedarse en su final sin que iOS avise.
  final Duration silentEndGrace;
  final Duration _stallCheckInterval;

  /// Reintentos por pista antes de avisar del error.
  static const maxStallRetries = 3;
  static const _reloadTimeout = Duration(seconds: 20);

  /// Pista de red que suena, para volver a cargarla si se atasca.
  QueuedTrack? _networkTrack;
  Timer? _stallTimer;
  DateTime? _stalledSince;
  int _stallRetries = 0;
  bool _reloading = false;

  /// Cuando empezo la ultima recarga de la pista actual.
  DateTime? _lastReloadAt;

  /// Aunque siga avanzando, una carga asi de lenta se cambia por otro enlace.
  Duration get _maxSlowLoad => stallTimeout * 6;

  /// Lo ultimo que se vio descargado, y cuando aumento.
  int _loadProgress = 0;
  DateTime? _progressAt;

  /// Cambia con cada carga; una carga reemplazada deja de tener efecto.
  int _loadAttempt = 0;

  /// El usuario pauso, o desconecto los auriculares: una pista en pausa no se
  /// considera atascada ni vuelve a sonar sola.
  bool _pausedByUser = false;

  /// Una llamada u otra app tiene el audio.
  bool _interrupted = false;

  bool get _staysPaused => _pausedByUser || _interrupted;

  void setSmoothTransitions(bool value) {
    _smoothTransitions = value;
    if (!_useFades) {
      _fadeGeneration++;
      _fadeOutStarted = false;
      unawaited(_setFadeLevel(1));
    }
  }

  /// Repite la pista actual en el reproductor nativo.
  Future<void> setRepeatCurrent(bool value) async {
    _repeatCurrent = value;
    await _player.setLoopMode(value ? ja.LoopMode.one : ja.LoopMode.off);
    await refreshQueuedNext();
  }

  Future<void> playUrl({
    required String url,
    required String id,
    required String title,
    required String artist,
    String? artUrl,
    String? mimeType,
    String? retryUrl,
    Duration? canonicalDuration,
    Map<String, String> requestHeaders = const {},
    bool proxyRemoteSource = false,
    int? sourceContentLength,
  }) {
    return _playTrack(
      QueuedTrack(
        id: id,
        title: title,
        artist: artist,
        artUrl: artUrl,
        duration: canonicalDuration,
        url: url,
        retryUrl: retryUrl,
        mimeType: mimeType,
        requestHeaders: requestHeaders,
        proxyRemoteSource: proxyRemoteSource,
        contentLength: sourceContentLength,
      ),
    );
  }

  Future<void> playFile({
    required String filePath,
    required String id,
    required String title,
    required String artist,
    String? artUrl,
    Duration? canonicalDuration,
  }) {
    return _playTrack(
      QueuedTrack(
        id: id,
        title: title,
        artist: artist,
        artUrl: artUrl,
        duration: canonicalDuration,
        filePath: filePath,
      ),
    );
  }

  /// Reemplaza la playlist nativa por [track] y empieza a reproducirla.
  Future<void> _playTrack(QueuedTrack track) async {
    final generation = ++_sourceGeneration;
    _queueGeneration++;
    _queuedNextId = null;
    _queuedNextTrack = null;
    _completionHandled = false;
    _currentStarted = false;
    _fadeGeneration++;
    _fadeOutStarted = false;
    _pausedByUser = false;
    _interrupted = false;
    _watchForStall(track);
    _startVolumeGuard();
    _setCurrent(track.toMediaItem());
    playbackState.add(
      playbackState.value.copyWith(
        processingState: AudioProcessingState.loading,
        playing: true,
        updatePosition: Duration.zero,
        bufferedPosition: Duration.zero,
      ),
    );

    // Un reintento por atasco reemplaza esta carga aunque siga en curso.
    final attempt = ++_loadAttempt;
    bool isCurrentLoad() =>
        _isCurrentSource(generation) && attempt == _loadAttempt;

    try {
      final source = await _buildSource(track);
      if (!isCurrentLoad()) return;
      await _setFadeLevel(_useFades ? 0 : 1);
      if (!isCurrentLoad()) return;
      await _player.setAudioSources([source]);
      if (!isCurrentLoad()) return;
      await _reclaimAudioSession();
      if (!isCurrentLoad()) return;
      unawaited(_player.play());
      _startFadeIn();
      unawaited(_queueNextTrack(_queueGeneration));
    } on ja.PlayerInterruptedException {
      // Otra carga reemplazo a esta antes de que terminara.
      return;
    } catch (error, stack) {
      if (!isCurrentLoad()) return;
      // Un enlace caducado o rechazado se pide de nuevo antes de rendirse.
      if (_canRefreshNetworkTrack) {
        debugPrint('Audio load failed for ${track.id}, retrying: $error');
        unawaited(_retryStalled(generation));
        return;
      }
      _cancelStallWatch();
      _completionHandled = true;
      await _handlePlaybackError(error, stack, generation);
      Error.throwWithStackTrace(error, stack);
    }
  }

  Future<ja.AudioSource> _buildSource(
    QueuedTrack track, {
    bool isRetry = false,
  }) async {
    final item = track.toMediaItem();
    final filePath = track.filePath;
    if (filePath != null && filePath.isNotEmpty) {
      return ja.AudioSource.file(filePath, tag: item);
    }

    final url = (isRetry ? track.retryUrl : null) ?? track.url!;
    if (track.mimeType == 'application/vnd.apple.mpegurl') {
      return ja.HlsAudioSource(
        Uri.parse(url),
        headers: track.requestHeaders,
        tag: item,
      );
    }
    // El proxy entrega Content-Type, extension real y las cabeceras que
    // YouTube exige; AVPlayer rechaza las URLs firmadas sin extension.
    final playableUrl = track.proxyRemoteSource
        ? await prepareRemoteAudioUrl(
            url: url,
            requestHeaders: track.requestHeaders,
            mimeType: track.mimeType,
            contentLength: track.contentLength,
            videoId: track.id,
          )
        : url;
    if (!track.proxyRemoteSource) {
      offerRecentAudio(
        videoId: track.id,
        url: url,
        requestHeaders: track.requestHeaders,
        mimeType: track.mimeType,
        contentLength: track.contentLength,
      );
    }
    return ja.AudioSource.uri(
      Uri.parse(playableUrl),
      headers: track.proxyRemoteSource
          ? null
          : _directHeaders(playableUrl, track.requestHeaders),
      tag: item,
    );
  }

  /// Cabeceras para una URL que el reproductor abre sin el proxy.
  ///
  /// ExoPlayer no manda `Range` al abrir desde el principio, y sin ella YouTube
  /// entrega a ~31 KB/s. En los saltos ExoPlayer la reemplaza por la suya.
  Map<String, String> _directHeaders(String url, Map<String, String> headers) {
    final host = Uri.parse(url).host;
    if (!host.endsWith('.googlevideo.com')) return headers;
    return {...headers, 'Range': 'bytes=0-'};
  }

  /// Pide la siguiente pista y la agrega detras de la actual.
  Future<void> _queueNextTrack(int queueGeneration) async {
    final hook = prepareNextTrack;
    final currentId = _currentId;
    if (hook == null || currentId == null || _queuedNextId != null) return;
    if (_repeatCurrent) return;

    final QueuedTrack? next;
    try {
      next = await hook(currentId);
    } catch (error) {
      debugPrint('Could not prepare next track: $error');
      return;
    }
    if (next == null || next.id == currentId) return;
    if (queueGeneration != _queueGeneration || _queuedNextId != null) return;

    _queuedNextId = next.id;
    _queuedNextTrack = next;
    try {
      final source = await _buildSource(next);
      if (queueGeneration != _queueGeneration) return;
      await _player.addAudioSource(source);
      if (queueGeneration != _queueGeneration) return;
      _fadeGeneration++;
      _fadeOutStarted = false;
      await _setFadeLevel(1);
      debugPrint('Queued next track natively: ${next.id}');
    } catch (error) {
      if (queueGeneration == _queueGeneration) _queuedNextId = null;
      debugPrint('Could not queue next track ${next.id}: $error');
    }
  }

  /// Quita la siguiente pista encolada y vuelve a pedirla. Se usa cuando
  /// cambia la cola de autoplay o sus ajustes.
  Future<void> refreshQueuedNext() async {
    final generation = ++_queueGeneration;
    if (_queuedNextId != null) {
      _queuedNextId = null;
      _queuedNextTrack = null;
      final index = _player.currentIndex ?? 0;
      final length = _player.sequence.length;
      if (index + 1 < length) {
        try {
          await _player.removeAudioSourceRange(index + 1, length);
        } catch (error) {
          debugPrint('Could not remove queued track: $error');
        }
      }
    }
    if (generation != _queueGeneration) return;
    await _queueNextTrack(generation);
  }

  /// Id de la pista encolada en el reproductor nativo, si hay una.
  String? get queuedNextId => _queuedNextId;

  void updateTrackMetadata({
    required String id,
    required String title,
    required String artist,
    required String artUrl,
  }) {
    final current = mediaItem.value;
    if (current == null || current.id != id) return;
    mediaItem.add(
      current.copyWith(
        title: title,
        artist: artist,
        artUri: artUrl.isEmpty ? null : Uri.tryParse(artUrl),
      ),
    );
  }

  void _setCurrent(MediaItem item) {
    _currentId = item.id;
    final duration = item.duration;
    _hasTrustedDuration = duration != null && duration > Duration.zero;
    _duration = _hasTrustedDuration ? duration! : Duration.zero;
    mediaItem.add(item);
  }

  void _onCurrentIndex(int? index) {
    if (index == null) return;
    final sequence = _player.sequence;
    debugPrint(
      'Native index $index of ${sequence.length}, current $_currentId, '
      'queued $_queuedNextId',
    );
    if (index < 0 || index >= sequence.length) return;
    final item = sequence[index].tag;
    if (item is! MediaItem || item.id == _currentId) return;

    // El reproductor nativo paso solo a la siguiente pista.
    debugPrint('Native auto-advance to ${item.id}');
    final queued = _queuedNextTrack;
    _queueGeneration++;
    _queuedNextId = null;
    _queuedNextTrack = null;
    // El vigilante seguia la pista que termino: con datos moviles la nueva
    // puede quedarse cargando y el reintento recargaba la anterior.
    if (queued != null && queued.id == item.id) {
      _watchForStall(queued);
    } else {
      _cancelStallWatch();
    }
    _completionHandled = false;
    _currentStarted = true;
    _fadeGeneration++;
    _fadeOutStarted = false;
    unawaited(_setFadeLevel(1));
    _setCurrent(item);
    _broadcastPlaybackState();
    unawaited(_afterAutoAdvance(item.id, index, _sourceGeneration));
  }

  Future<void> _afterAutoAdvance(
    String id,
    int index,
    int sourceGeneration,
  ) async {
    // La app adopta la pista antes de tocar la playlist nativa: con datos
    // moviles esa llamada puede tardar y la pantalla se quedaba con la
    // cancion anterior mientras ya sonaba la siguiente.
    final hook = onAutoAdvanced;
    if (hook != null) {
      try {
        await hook(id);
      } catch (error, stack) {
        debugPrint('Auto-advance hook failed: $error\n$stack');
      }
    }
    // Quita las pistas terminadas para que la playlist no crezca.
    if (index > 0) {
      try {
        await _player.removeAudioSourceRange(0, index);
      } catch (error) {
        debugPrint('Could not trim finished tracks: $error');
      }
    }
    if (!_isCurrentSource(sourceGeneration)) return;
    // Durante el hook la cola de autoplay avanza y puede pedir la siguiente
    // antes de que la app adopte la pista nueva; esa peticion no encola nada.
    // Ya adoptada, se pide de nuevo si sigue faltando.
    if (_currentId != id || _queuedNextId != null) return;
    await refreshQueuedNext();
  }

  void _onPlayerState(ja.PlayerState state) {
    final processing = state.processingState;
    if (processing != _lastProcessingState) {
      _lastProcessingState = processing;
      debugPrint(
        'Player ${processing.name} (playing ${state.playing}) '
        'for $_currentId',
      );
    }
    if (state.processingState == ja.ProcessingState.ready) {
      _currentStarted = true;
    }
    _broadcastPlaybackState();
    if (state.processingState == ja.ProcessingState.completed &&
        !_completionHandled) {
      _completionHandled = true;
      unawaited(_handleCompletion());
    }
  }

  ja.ProcessingState? _lastProcessingState;

  void _onDuration(Duration? duration) {
    if (duration == null || duration <= Duration.zero) return;
    // La duracion de los metadatos es la canonica; la nativa solo se usa si
    // no hay otra.
    if (_hasTrustedDuration) return;
    _duration = duration;
    final current = mediaItem.value;
    if (current != null && current.id == _currentId) {
      mediaItem.add(current.copyWith(duration: duration));
    }
    _broadcastPlaybackState();
  }

  /// Desde cuando la pista actual esta en su final sin que el reproductor
  /// nativo haya avisado que termino.
  DateTime? _silentEndSince;

  /// Pista (fuente e indice) que ya se intento sincronizar tras un final
  /// silencioso; un segundo intento la da por terminada.
  (int, int)? _silentEndSynced;

  /// iOS a veces no avisa que una pista termino.
  ///
  /// Con las pistas de YouTube el audio acaba unos segundos antes de la
  /// duracion que anuncia el archivo. AVQueuePlayer pasa sin cortes a la
  /// siguiente pero nunca da la anterior por terminada: el indice no cambia,
  /// la interfaz se queda en el final de la cancion vieja y, al acabar la
  /// nueva, ya nada avisa para seguir. Si la pista sigue "sonando" en su
  /// final mas de [silentEndGrace], se mueve el reproductor a la siguiente
  /// (que ya suena desde hace al menos ese tiempo) o se da por terminada.
  void _checkSilentEnd(Duration position) {
    // Vale la duracion del catalogo: con estas pistas AVPlayer a veces no la
    // conoce o anuncia el doble de la real.
    final duration = _hasTrustedDuration ? _duration : _player.duration;
    final index = _player.currentIndex;
    final atEnd =
        duration != null &&
        duration > Duration.zero &&
        position >= duration - const Duration(milliseconds: 250);
    if (!atEnd ||
        index == null ||
        _repeatCurrent ||
        _reloading ||
        _completionHandled ||
        !_player.playing ||
        _player.processingState != ja.ProcessingState.ready) {
      _silentEndSince = null;
      return;
    }
    final now = DateTime.now();
    if (_silentEndSince == null) {
      debugPrint(
        'Track $_currentId reached its end ($position of $duration, '
        'native ${_player.duration}); waiting for the player',
      );
    }
    final waited = now.difference(_silentEndSince ??= now);
    if (waited < silentEndGrace) return;
    _silentEndSince = null;

    final key = (_sourceGeneration, index);
    final next = index + 1;
    if (_silentEndSynced != key && next < _player.sequence.length) {
      _silentEndSynced = key;
      debugPrint('Track $_currentId ended without notice; syncing to $next');
      unawaited(
        _player.seek(waited, index: next).catchError((Object error) {
          debugPrint('Could not sync to the next track: $error');
        }),
      );
      return;
    }
    debugPrint('Track $_currentId ended without notice; completing it');
    _cancelStallWatch();
    _completionHandled = true;
    unawaited(_handleCompletion());
  }

  /// Avisa una vez cuando la pista actual ya se escucho de verdad.
  void Function(String id)? onListened;

  /// Desde aqui una cancion cuenta como escuchada; en las cortas, la mitad.
  static const _listenedAfter = Duration(seconds: 30);

  String? _listeningId;
  Duration _listened = Duration.zero;
  Duration _lastListenedAt = Duration.zero;

  /// Suma solo lo que sono: un salto hacia adelante no cuenta.
  void _countListened(Duration position) {
    final id = _currentId;
    if (id == null) return;
    if (_listeningId != id) {
      _listeningId = id;
      _listened = Duration.zero;
      _lastListenedAt = position;
      return;
    }
    final step = position - _lastListenedAt;
    _lastListenedAt = position;
    if (step <= Duration.zero || step > const Duration(seconds: 5)) return;
    final half = _duration ~/ 2;
    final enough = half > Duration.zero && half < _listenedAfter
        ? half
        : _listenedAfter;
    if (_listened >= enough) return;
    _listened += step;
    if (_listened >= enough) onListened?.call(id);
  }

  void _onPosition(Duration position) {
    if (_player.playing) _countListened(position);
    _checkSilentEnd(position);
    // Con la siguiente pista encolada el paso es continuo; el fundido solo se
    // usa cuando el cambio depende de Dart.
    if (_queuedNextId != null || _repeatCurrent) {
      // Con la cola nativa no hay fundido de salida; uno que empezo antes de
      // encolar dejaria la cancion muda.
      if (_fadeOutStarted) _cancelFadeOut();
      return;
    }
    _maybeStartFadeOut(position);
  }

  bool get _canRefreshNetworkTrack =>
      _networkTrack != null &&
      (refreshStalledTrack != null || _networkTrack?.retryUrl != null);

  void _onPlayerError(ja.PlayerException error) {
    debugPrint('Audio player error: ${error.code} ${error.message}');
    // Un fallo a mitad de una pista que ya sonaba (p. ej. se corto la red) no
    // debe detener el autoplay.
    if (!_currentStarted || _completionHandled) return;
    // Primero se intenta seguir desde donde iba con un enlace nuevo.
    if (_canRefreshNetworkTrack) {
      // La recarga recien hecha tambien fallo: reintentar al instante gastaria
      // todos los intentos en un parpadeo de la red. La vigilancia de atascos
      // vuelve a probar tras [stallTimeout].
      final lastReload = _lastReloadAt;
      if (lastReload != null &&
          DateTime.now().difference(lastReload) < stallTimeout) {
        return;
      }
      if (_stallRetries < maxStallRetries) {
        unawaited(_retryStalled(_sourceGeneration));
        return;
      }
    }
    _cancelStallWatch();
    _completionHandled = true;
    unawaited(_handleCompletion());
  }

  void _onPlayerStreamError(Object error, StackTrace stack) {
    // La carga (setAudioSources) ya reporta sus errores; evita duplicarlos
    // como excepciones no atendidas.
  }

  void _maybeStartFadeOut(Duration position) {
    // La duracion del catalogo puede ser menor que el audio real.
    // Solo el reproductor nativo conoce cuando va a terminar esta fuente.
    final nativeDuration = _player.duration;
    final remaining = nativeDuration == null ? null : nativeDuration - position;
    final inFadeWindow =
        remaining != null &&
        remaining <= _fadeOutDuration &&
        remaining > Duration.zero;
    if (_fadeOutStarted && !inFadeWindow) {
      // Se salio de la ventana del fundido (seek hacia atras, o la duracion
      // nativa estaba mal estimada y el audio sigue): sin esto la cancion
      // continuaba en silencio con el volumen en 0.
      _cancelFadeOut();
      return;
    }
    if (!_useFades || _fadeOutStarted) return;
    if (!_hasTrustedDuration || _duration <= _fadeOutDuration) return;
    if (inFadeWindow) {
      _fadeOutStarted = true;
      unawaited(_runFade(from: 1, to: 0, total: remaining));
    }
  }

  Future<void> _runFade({
    required double from,
    required double to,
    required Duration total,
  }) async {
    final generation = ++_fadeGeneration;
    _lastFadeStep = DateTime.now();
    final steps = (total.inMilliseconds / _fadeStep.inMilliseconds)
        .floor()
        .clamp(1, 1000);
    await _setFadeLevel(from);
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(_fadeStep);
      if (generation != _fadeGeneration) return;
      final volume = (from + (to - from) * (i / steps)).clamp(0.0, 1.0);
      _lastFadeStep = DateTime.now();
      await _setFadeLevel(volume);
    }
  }

  void _cancelFadeOut() {
    _fadeGeneration++;
    _fadeOutStarted = false;
    unawaited(_setFadeLevel(1));
  }

  void _startFadeIn() {
    if (!_useFades) return;
    final generation = _sourceGeneration;
    unawaited(
      _runFade(from: 0, to: 1, total: _fadeInDuration).whenComplete(() {
        // Si otro cambio corto la subida a medias, la cancion no debe
        // quedarse muda: pasado el tiempo de la subida el volumen va al maximo.
        if (!_isCurrentSource(generation) || _fadeOutStarted) return;
        if (_fadeLevel < 1) unawaited(_setFadeLevel(1));
      }),
    );
  }

  bool _isCurrentSource(int generation) => generation == _sourceGeneration;

  Future<void> _handleCompletion() => _withoutAudioGap(_completeAndAdvance);

  bool get _needsGapAudio =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Ejecuta un cambio de cancion sin dejar a iOS un hueco sin audio.
  Future<void> _withoutAudioGap(Future<void> Function() body) async {
    if (!_needsGapAudio) return withBackgroundTime(body);
    await _startGapAudio();
    try {
      await withBackgroundTime(body);
    } finally {
      await _stopGapAudio();
    }
  }

  Future<void> _startGapAudio() async {
    try {
      if (!_gapLoaded) {
        await _gapPlayer.setLoopMode(ja.LoopMode.one);
        await _gapPlayer.setAudioSource(ja.AudioSource.asset(_gapAsset));
        _gapLoaded = true;
      }
      unawaited(_gapPlayer.play());
    } catch (error) {
      debugPrint('Transition gap audio failed to start: $error');
    }
  }

  Future<void> _stopGapAudio() async {
    try {
      await _gapPlayer.pause();
    } catch (error) {
      debugPrint('Transition gap audio failed to stop: $error');
    }
  }

  Future<void> _completeAndAdvance() async {
    final generation = _sourceGeneration;
    debugPrint('Track $_currentId completed with nothing queued natively');
    // Queda en pausa al final: si el autoplay no sigue, la interfaz muestra la
    // pista terminada; si sigue, la nueva carga la reemplaza.
    await _player.pause();
    if (!_isCurrentSource(generation)) return;
    playbackState.add(
      playbackState.value.copyWith(
        processingState: AudioProcessingState.completed,
        playing: false,
      ),
    );
    // Se espera al hook para que la tarea en segundo plano dure hasta que la
    // siguiente cancion haya empezado a sonar.
    final hook = onTrackComplete;
    if (hook != null) {
      try {
        await hook();
      } catch (error, stack) {
        debugPrint('Track complete hook failed: $error\n$stack');
      }
    }
  }

  Future<void> _handlePlaybackError(
    Object error,
    StackTrace stack,
    int generation,
  ) async {
    if (!_isCurrentSource(generation)) return;
    debugPrint('Audio playback error: $error');
    _fadeGeneration++;
    try {
      await _player.stop();
    } catch (_) {}
    if (!_isCurrentSource(generation)) return;
    // Restauramos volumen para que la proxima fuente no quede en silencio por
    // el fade-in que no llego a completarse.
    try {
      await _setFadeLevel(1);
    } catch (_) {}
    playbackState.add(
      playbackState.value.copyWith(
        processingState: AudioProcessingState.error,
        playing: false,
        errorMessage: error.toString(),
      ),
    );
    final hook = onPlaybackError;
    if (hook != null) {
      unawaited(hook(error));
    }
  }

  @override
  Future<void> play() async {
    _pausedByUser = false;
    _interrupted = false;
    _stalledSince = null;
    await _reclaimAudioSession();
    unawaited(_player.play());
    // En pausa sin haber llegado a cargar: `play()` solo no la trae.
    if (_networkTrack != null &&
        _player.processingState == ja.ProcessingState.idle) {
      _stallRetries = 0;
      unawaited(_retryStalled(_sourceGeneration));
    }
  }

  /// Vuelve a tomar la sesion de audio de iOS para la musica.
  ///
  /// El reproductor de video y la busqueda por voz la comparten; si alguno la
  /// deja inactiva o en modo grabacion, el audio sigue avanzando sin sonar.
  Future<void> _reclaimAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      await session.setActive(true);
    } catch (error) {
      debugPrint('Could not activate the audio session: $error');
    }
  }

  @override
  Future<void> pause() async {
    _pausedByUser = true;
    _stalledSince = null;
    await _player.pause();
    // Si aun no sonaba, el reproductor no avisa de la pausa.
    _broadcastPlaybackState();
  }

  /// Vigila que la pista de red [track] llegue a sonar; los archivos locales
  /// no se atascan por la red.
  void _watchForStall(QueuedTrack track) {
    _cancelStallWatch();
    if (track.url == null || track.filePath?.isNotEmpty == true) return;
    _networkTrack = track;
    _stallRetries = 0;
    final generation = _sourceGeneration;
    _stallTimer = Timer.periodic(
      _stallCheckInterval,
      (_) => _checkStall(generation),
    );
  }

  void _cancelStallWatch() {
    _stallTimer?.cancel();
    _stallTimer = null;
    _networkTrack = null;
    _stalledSince = null;
    _reloading = false;
    _lastReloadAt = null;
  }

  void _checkStall(int generation) {
    if (!_isCurrentSource(generation)) {
      _cancelStallWatch();
      return;
    }
    if (_reloading) return;
    final state = _player.processingState;
    // Inactivo tambien cuenta: queda asi si la carga fallo.
    final waiting =
        !_staysPaused &&
        state != ja.ProcessingState.ready &&
        state != ja.ProcessingState.completed;
    if (!waiting) {
      _stalledSince = null;
      // Sonando bien un rato: los siguientes atascos vuelven a tener todos
      // sus reintentos.
      if (state == ja.ProcessingState.ready && _player.playing) {
        _stallRetries = 0;
      }
      return;
    }
    final now = DateTime.now();
    final since = _stalledSince;
    final progress = _downloadedSoFar();
    if (since == null || progress > _loadProgress) _progressAt = now;
    _loadProgress = progress;
    if (since == null) {
      _stalledSince = now;
      return;
    }
    final idle = now.difference(_progressAt ?? since);
    if (idle < stallTimeout && now.difference(since) < _maxSlowLoad) return;
    unawaited(_retryStalled(generation));
  }

  /// Medida de lo descargado de la pista actual: solo importa si aumenta. En
  /// Apple cuentan los bytes del proxy; en Android, el bufer del reproductor.
  int _downloadedSoFar() {
    final sequence = _player.sequence;
    final index = _player.currentIndex ?? 0;
    final source = index < sequence.length ? sequence[index] : null;
    final url = source is ja.UriAudioSource ? source.uri.toString() : null;
    return remoteAudioBytesReceived(url) +
        _player.bufferedPosition.inMilliseconds;
  }

  /// El telefono cambio de red: lo que estaba cargando empieza de nuevo por la
  /// red actual, y lo que ya suena sigue con una pista siguiente renovada.
  Future<void> handleNetworkChange() async {
    final state = _player.processingState;
    final loading =
        _networkTrack != null &&
        !_staysPaused &&
        state != ja.ProcessingState.ready &&
        state != ja.ProcessingState.completed;
    if (!loading) return refreshQueuedNext();
    if (_reloading) return;
    _stallRetries = 0;
    await _retryStalled(_sourceGeneration);
  }

  /// Si un fundido quedo cortado a medias, la cancion avanza sin oirse. Con
  /// la pista sonando y sin fundido en curso, el volumen vuelve a 1.
  void _restoreSilentVolume() {
    if (!_player.playing || _fadeOutStarted || _fadeLevel >= 1) return;
    if (_player.processingState != ja.ProcessingState.ready) return;
    final lastStep = _lastFadeStep;
    if (lastStep != null && DateTime.now().difference(lastStep) < _fadeIdle) {
      return;
    }
    debugPrint(
      'Restoring audible volume for $_currentId (fade was $_fadeLevel)',
    );
    _fadeGeneration++;
    unawaited(_setFadeLevel(1));
  }

  /// Vuelve a cargar la pista atascada desde donde iba, con un enlace nuevo
  /// si [refreshStalledTrack] lo consigue. Tras [maxStallRetries] intentos
  /// avisa del error en vez de dejar el reproductor cargando para siempre.
  Future<void> _retryStalled(int generation) async {
    final track = _networkTrack;
    if (track == null || _reloading) return;
    // Solo se recarga la pista que suena, nunca una que ya termino.
    if (track.id != _currentId) return;
    if (await _waitsForNetwork(generation)) return;
    if (track.id != _currentId) return;
    if (_stallRetries >= maxStallRetries) {
      _cancelStallWatch();
      await _handlePlaybackError(
        TimeoutException('Audio stalled after $maxStallRetries retries'),
        StackTrace.current,
        generation,
      );
      return;
    }
    _stallRetries++;
    final attempt = ++_loadAttempt;
    bool isCurrentLoad() =>
        _isCurrentSource(generation) && attempt == _loadAttempt;
    _reloading = true;
    _broadcastPlaybackState();
    final position = _player.position;
    debugPrint(
      'Audio stalled for ${track.id} at $position, '
      'retry $_stallRetries/$maxStallRetries',
    );
    try {
      final hook = refreshStalledTrack;
      QueuedTrack? fresh;
      if (hook != null) {
        try {
          fresh = await hook(track.id).timeout(_reloadTimeout);
        } catch (error) {
          debugPrint('Could not refresh stalled track: $error');
        }
      }
      if (!_isCurrentSource(generation) || _currentId != track.id) return;
      final next = fresh != null && fresh.id == track.id ? fresh : track;
      _networkTrack = next;
      _queueGeneration++;
      _queuedNextId = null;
      _queuedNextTrack = null;
      final source = await _buildSource(next, isRetry: true);
      if (!isCurrentLoad()) return;
      // La carga no lleva limite propio: la vigilancia de atascos decide si
      // avanza o hay que reemplazarla.
      _reloading = false;
      _stalledSince = null;
      _lastReloadAt = DateTime.now();
      await _player.setAudioSources([source], initialPosition: position);
      if (!isCurrentLoad()) return;
      await _setFadeLevel(1);
      if (!isCurrentLoad() || _staysPaused) return;
      await _reclaimAudioSession();
      if (!isCurrentLoad() || _staysPaused) return;
      unawaited(_player.play());
      unawaited(_queueNextTrack(_queueGeneration));
    } on ja.PlayerInterruptedException {
      return;
    } catch (error) {
      debugPrint('Stalled track reload failed: $error');
    } finally {
      if (isCurrentLoad()) {
        _reloading = false;
        _stalledSince = null;
      }
    }
  }

  /// Sin red no se gasta un reintento: se vuelve a mirar mas tarde, y un
  /// cambio de red reintenta de inmediato.
  Future<bool> _waitsForNetwork(int generation) async {
    final hook = isOffline;
    if (hook == null) return false;
    _reloading = true;
    var offline = false;
    try {
      offline = await hook();
    } catch (error) {
      debugPrint('Could not check the network: $error');
    }
    if (!_isCurrentSource(generation)) return true;
    _reloading = false;
    if (offline) {
      debugPrint('No network; $_currentId waits for it');
      _stalledSince = null;
      _broadcastPlaybackState();
    }
    return offline;
  }

  @override
  Future<void> stop() async {
    final generation = ++_sourceGeneration;
    _queueGeneration++;
    _queuedNextId = null;
    _queuedNextTrack = null;
    _completionHandled = true;
    _currentStarted = false;
    _fadeGeneration++;
    _cancelStallWatch();
    _stopVolumeGuard();
    try {
      await _player.stop();
    } catch (error) {
      debugPrint('Could not stop previous audio source: $error');
    }
    if (!_isCurrentSource(generation)) return;
    _duration = Duration.zero;
    _hasTrustedDuration = false;
    playbackState.add(
      playbackState.value.copyWith(
        processingState: AudioProcessingState.idle,
        playing: false,
        updatePosition: Duration.zero,
        bufferedPosition: Duration.zero,
      ),
    );
    return super.stop();
  }

  @override
  Future<void> seek(Duration position) async {
    if (_fadeOutStarted) _cancelFadeOut();
    await _player.seek(position);
    _broadcastPlaybackState();
  }

  @override
  Future<void> fastForward() {
    return seek(
      _boundedPosition(
        _player.position + AudioService.config.fastForwardInterval,
      ),
    );
  }

  @override
  Future<void> rewind() {
    return seek(
      _boundedPosition(_player.position - AudioService.config.rewindInterval),
    );
  }

  @override
  Future<void> skipToNext() async {
    // Si la siguiente ya esta en la playlist nativa, el salto es inmediato y
    // la app se entera por [onAutoAdvanced], igual que al terminar la pista.
    if (_queuedNextId != null && _player.hasNext) {
      await _player.seekToNext();
      return;
    }
    final hook = onSkipToNext;
    if (hook == null) return;
    await _withoutAudioGap(hook);
  }

  @override
  Future<void> skipToPrevious() async {
    final hook = onSkipToPrevious;
    if (hook != null) {
      await _withoutAudioGap(hook);
      return;
    }
    await seek(Duration.zero);
  }

  Future<void> dispose() async {
    _disposed = true;
    _cancelStallWatch();
    _stopVolumeGuard();
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _player.dispose();
    await _gapPlayer.dispose();
  }

  Duration _boundedPosition(Duration position) {
    if (position < Duration.zero) return Duration.zero;
    if (_duration > Duration.zero && position > _duration) return _duration;
    return position;
  }

  void _broadcastPlaybackState() {
    final playing = _player.playing;
    final processingState = switch (_player.processingState) {
      // Entre un fallo de red y su reintento el reproductor queda inactivo,
      // pero la cancion sigue en camino: la interfaz debe mostrar la carga.
      // En pausa se queda lista para reanudar.
      ja.ProcessingState.idle when _networkTrack != null =>
        _pausedByUser
            ? AudioProcessingState.ready
            : AudioProcessingState.loading,
      ja.ProcessingState.idle => AudioProcessingState.idle,
      ja.ProcessingState.loading => AudioProcessingState.loading,
      ja.ProcessingState.buffering => AudioProcessingState.buffering,
      ja.ProcessingState.ready => AudioProcessingState.ready,
      ja.ProcessingState.completed => AudioProcessingState.completed,
    };

    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.skipToNext,
          MediaControl.stop,
        ],
        androidCompactActionIndices: const [0, 1, 2],
        systemActions: const {MediaAction.seek},
        processingState: processingState,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
      ),
    );

    final state = player.state;
    if (state != _lastLoggedState) {
      _lastLoggedState = state;
      debugPrint(
        'Background audio state: $state id=$_currentId next=$_queuedNextId volume=$_userVolume fade=$_fadeLevel processing=${_player.processingState}',
      );
    }
  }
}
