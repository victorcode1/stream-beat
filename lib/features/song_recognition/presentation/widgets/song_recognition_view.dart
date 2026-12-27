import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/images/artwork_image.dart';
import 'package:flow_music/features/artist_info/presentation/artist_info_card.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/song_recognition/data/recognized_songs_repository.dart';
import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flow_music/features/song_recognition/presentation/controllers/recognized_songs_controller.dart';
import 'package:flow_music/features/song_recognition/presentation/controllers/song_recognition_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_sync_controller.dart';
import 'package:flow_music/features/youtube_account/youtube_account_feature.dart';
import 'package:flow_music/shared/voice_search/voice_particle_orb.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Escucha el microfono y muestra la cancion. Pausa la musica de la app
/// para que no tape lo que suena alrededor.
Future<void> showMicrophoneRecognitionSheet(
  BuildContext context, {
  ValueChanged<String>? onSearch,
}) async {
  if (flowAudioHandler.playbackState.value.playing) {
    await flowAudioHandler.pause();
  }
  if (!context.mounted) return;
  const service = SongRecognitionService();
  return _showSheet(
    context,
    listeningText: LocaleKeys.recognize_song_listening.tr(),
    hint: LocaleKeys.recognize_song_hint.tr(),
    recognize: service.recognizeMicrophone,
    onSearch: onSearch,
  );
}

/// Identifica lo que suena en la emisora sin usar el microfono.
Future<void> showRadioRecognitionSheet(
  BuildContext context, {
  required String streamUrl,
  String stationName = '',
  ValueChanged<String>? onSearch,
}) {
  const service = SongRecognitionService();
  return _showSheet(
    context,
    listeningText: LocaleKeys.recognize_radio_listening.tr(),
    recognize: () =>
        service.identifyRadio(streamUrl: streamUrl, stationName: stationName),
    stationName: stationName,
    onSearch: onSearch,
  );
}

Future<void> _showSheet(
  BuildContext context, {
  required String listeningText,
  String? hint,
  required Future<RecognizedSong> Function() recognize,
  String stationName = '',
  ValueChanged<String>? onSearch,
}) async {
  final query = await showGeneralDialog<String>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 280),
    pageBuilder: (context, _, _) => SongRecognitionView(
      listeningText: listeningText,
      hint: hint,
      recognize: recognize,
      stationName: stationName,
      canSearch: onSearch != null,
    ),
    transitionBuilder: (context, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
  if (query != null && query.isNotEmpty) onSearch?.call(query);
}

/// Pantalla completa del reconocimiento: la esfera de particulas vibra
/// mientras escucha y se calma al encontrar la cancion. Al elegir "Buscar en
/// YouTube" se cierra devolviendo el texto a buscar.
class SongRecognitionView extends ConsumerStatefulWidget {
  const SongRecognitionView({
    super.key,
    required this.listeningText,
    required this.recognize,
    this.hint,
    this.stationName = '',
    this.canSearch = false,
  });

  final String listeningText;
  final String? hint;
  final Future<RecognizedSong> Function() recognize;

  /// Emisora donde se reconocio; se guarda junto a la cancion.
  final String stationName;
  final bool canSearch;

  @override
  ConsumerState<SongRecognitionView> createState() =>
      _SongRecognitionViewState();
}

class _SongRecognitionViewState extends ConsumerState<SongRecognitionView> {
  late final _controller = SongRecognitionController(
    recognize: widget.recognize,
  );

  /// Sin volumen del microfono, la esfera late con un ritmo suave mientras
  /// escucha, como si siguiera la musica.
  final _beat = ValueNotifier<double>(0.4);
  final _random = math.Random();
  Timer? _beatTimer;

  @override
  void initState() {
    super.initState();
    _controller
      ..addListener(_syncBeat)
      ..addListener(_saveFound);
    unawaited(_controller.start());
  }

  RecognizedSong? _saved;
  Future<String>? _youtubeStatus;

  /// Cada cancion encontrada queda en "Canciones encontradas".
  void _saveFound() {
    final song = _controller.song;
    if (_controller.phase != SongRecognitionPhase.found ||
        song == null ||
        identical(song, _saved)) {
      return;
    }
    _saved = song;
    final localSave = ref
        .read(recognizedSongsControllerProvider.notifier)
        .record(
          RecognizedSongEntry(
            song: song,
            recognizedAt: DateTime.now(),
            stationName: widget.stationName,
          ),
        );
    if (youtubeAccountAvailable &&
        !song.fromStation &&
        song.artist.trim().isNotEmpty) {
      _youtubeStatus = _syncFound(song, localSave);
    } else {
      _youtubeStatus = null;
      unawaited(localSave);
    }
  }

  Future<String> _syncFound(RecognizedSong song, Future<void> localSave) async {
    try {
      if (ref.read(youtubeMusicAccountRepositoryProvider) == null) {
        await localSave;
        return LocaleKeys.recognized_youtube_connect;
      }
      final saved = await ref
          .read(youtubeMusicSyncControllerProvider.notifier)
          .saveRecognizedSong(song, localSave: localSave);
      return saved
          ? LocaleKeys.recognized_youtube_saved
          : LocaleKeys.recognized_youtube_no_match;
    } catch (_) {
      return LocaleKeys.recognized_youtube_pending;
    }
  }

  void _retryYouTube(RecognizedSong song) {
    final status = _syncFound(song, Future<void>.value());
    setState(() {
      _youtubeStatus = status;
    });
  }

  void _syncBeat() {
    final listening = _controller.phase == SongRecognitionPhase.listening;
    if (listening && _beatTimer == null) {
      _beatTimer = Timer.periodic(const Duration(milliseconds: 420), (_) {
        _beat.value = 0.25 + _random.nextDouble() * 0.5;
      });
    } else if (!listening) {
      _beatTimer?.cancel();
      _beatTimer = null;
    }
  }

  ParticleOrbTarget _orbTarget() => switch (_controller.phase) {
    SongRecognitionPhase.listening => (
      energy: _beat.value,
      gather: 1.0,
      dim: 0.0,
    ),
    SongRecognitionPhase.found => (energy: 0.06, gather: 1.0, dim: 0.0),
    SongRecognitionPhase.failed => (energy: 0.0, gather: 0.85, dim: 1.0),
  };

  void _close([String? query]) => Navigator.of(context).pop(query);

  @override
  void dispose() {
    _beatTimer?.cancel();
    _controller
      ..removeListener(_syncBeat)
      ..removeListener(_saveFound);
    _controller.dispose();
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final animate = !MediaQuery.disableAnimationsOf(context);
    return Material(
      type: MaterialType.transparency,
      child: CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _close},
        child: Focus(
          autofocus: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: const Alignment(0, -0.15),
                radius: 1.1,
                colors: [
                  Color.lerp(colors.surface, colors.primary, 0.08)!,
                  colors.surface.withValues(alpha: 0.97),
                ],
              ),
            ),
            child: SafeArea(
              child: ListenableBuilder(
                listenable: _controller,
                builder: (context, _) {
                  final phase = _controller.phase;
                  final found = phase == SongRecognitionPhase.found;
                  return Column(
                    children: [
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: IconButton(
                            tooltip: MaterialLocalizations.of(
                              context,
                            ).closeButtonTooltip,
                            icon: const Icon(Icons.close_rounded),
                            onPressed: _close,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 6,
                        child: Center(
                          child: AnimatedScale(
                            // Al encontrarla, la esfera se recoge para dejar
                            // sitio a la cancion.
                            scale: found ? 0.62 : 1,
                            duration: const Duration(milliseconds: 450),
                            curve: Curves.easeOutCubic,
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: AspectRatio(
                                aspectRatio: 1,
                                child: ParticleOrb(
                                  listenable: Listenable.merge([
                                    _controller,
                                    _beat,
                                  ]),
                                  target: _orbTarget,
                                  animate: animate,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 5,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 28),
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 300),
                            child: KeyedSubtree(
                              key: ValueKey(phase),
                              child: switch (phase) {
                                SongRecognitionPhase.listening => _Listening(
                                  text: widget.listeningText,
                                  hint: widget.hint,
                                ),
                                SongRecognitionPhase.found => _Found(
                                  song: _controller.song!,
                                  canSearch: widget.canSearch,
                                  onSearch: _close,
                                  onRetry: _controller.start,
                                  youtubeStatus: _youtubeStatus,
                                  onRetryYouTube: () =>
                                      _retryYouTube(_controller.song!),
                                ),
                                SongRecognitionPhase.failed => _Failed(
                                  failure: _controller.failure!,
                                  onRetry: _controller.start,
                                ),
                              },
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Listening extends StatelessWidget {
  const _Listening({required this.text, this.hint});

  final String text;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            text.toUpperCase(),
            textAlign: TextAlign.center,
            style: theme.textTheme.labelLarge?.copyWith(
              color: colors.primary,
              letterSpacing: 1.2,
            ),
          ),
        ),
        if (hint != null) ...[
          const SizedBox(height: 14),
          Text(
            hint!,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
              height: 1.25,
            ),
          ),
        ],
      ],
    );
  }
}

class _Found extends StatelessWidget {
  const _Found({
    required this.song,
    required this.canSearch,
    required this.onSearch,
    required this.onRetry,
    required this.youtubeStatus,
    required this.onRetryYouTube,
  });

  final RecognizedSong song;
  final bool canSearch;
  final ValueChanged<String> onSearch;
  final VoidCallback onRetry;
  final Future<String>? youtubeStatus;
  final VoidCallback onRetryYouTube;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return SingleChildScrollView(
      primary: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Artwork(url: song.artworkUrl),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      song.artist,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    if (song.fromStation) ...[
                      const SizedBox(height: 8),
                      Text(
                        LocaleKeys.recognize_song_from_station.tr(),
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          if (youtubeStatus != null)
            FutureBuilder<String>(
              key: ValueKey(youtubeStatus),
              future: youtubeStatus,
              builder: (context, snapshot) {
                final label =
                    snapshot.data ?? LocaleKeys.recognized_youtube_saving;
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: label == LocaleKeys.recognized_youtube_pending
                      ? TextButton(
                          onPressed: onRetryYouTube,
                          child: Text(label.tr()),
                        )
                      : Text(label.tr(), textAlign: TextAlign.center),
                );
              },
            ),
          const SizedBox(height: 24),
          if (canSearch) ...[
            FilledButton.icon(
              icon: const Icon(Icons.search_rounded),
              label: Text(LocaleKeys.recognize_song_search_youtube.tr()),
              onPressed: () => onSearch(song.searchQuery),
            ),
            const SizedBox(height: 8),
          ],
          TextButton(
            onPressed: onRetry,
            child: Text(LocaleKeys.recognize_song_try_again.tr()),
          ),
          ArtistInfoCard(artist: song.artist),
        ],
      ),
    );
  }
}

class _Artwork extends StatelessWidget {
  const _Artwork({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Icon(Icons.music_note_rounded, color: colors.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox.square(
        dimension: 88,
        child: url.isEmpty
            ? placeholder
            : ArtworkImage(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}

class _Failed extends StatelessWidget {
  const _Failed({required this.failure, required this.onRetry});

  final SongRecognitionFailure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = switch (failure) {
      SongRecognitionFailure.noMatch => LocaleKeys.recognize_song_no_match,
      SongRecognitionFailure.unsupportedStream =>
        LocaleKeys.recognize_song_unsupported,
      SongRecognitionFailure.permissionDenied =>
        LocaleKeys.recognize_song_permission,
      SongRecognitionFailure.error ||
      SongRecognitionFailure.cancelled => LocaleKeys.recognize_song_error,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(height: 8),
        Icon(
          Icons.music_off_rounded,
          size: 48,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 16),
        Text(
          message.tr(),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium,
        ),
        const SizedBox(height: 20),
        if (failure != SongRecognitionFailure.unsupportedStream)
          FilledButton.tonal(
            onPressed: onRetry,
            child: Text(LocaleKeys.recognize_song_try_again.tr()),
          ),
      ],
    );
  }
}
