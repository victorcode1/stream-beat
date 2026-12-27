import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/features/settings/presentation/widgets/keep_screen_on_scope.dart';
import 'package:flow_music/core/utils/adaptive_layout.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/audio_tools/presentation/controllers/audio_tools_controller.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/autoplay_queue_controller.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/autoplay/presentation/widgets/now_playing_queue_view.dart';
import 'package:flow_music/features/favorites/presentation/controllers/favorites_controller.dart';
import 'package:flow_music/features/home/presentation/controllers/home_app_bar_action_controller.dart';
import 'package:flow_music/features/home/presentation/providers/desktop_queue_rail.dart';
import 'package:flow_music/features/home/presentation/widgets/now_playing_menu_button.dart';
import 'package:flow_music/features/lyrics/domain/lyrics.dart';
import 'package:flow_music/features/lyrics/presentation/widgets/player_lyrics.dart';
import 'package:flow_music/features/settings/presentation/controllers/karaoke_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/default_playback_mode_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/repeat_mode_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_loading_provider.dart';
import 'package:flow_music/features/song/presentation/controllers/song_page_controller.dart';
import 'package:flow_music/features/song/presentation/widgets/modern_player_hero.dart';
import 'package:flow_music/features/song/presentation/widgets/modern_player_widget.dart';
import 'package:flow_music/features/song/presentation/widgets/share_song_sheet.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class SongWidget extends ConsumerStatefulWidget {
  final Map<String?, String?> data;

  /// Cuando es `true`, el reproductor se abrio fuera del shell `HomePage`
  /// (p.ej. empujado con `Navigator.push` desde la biblioteca o una playlist),
  /// por lo que no hay `AppAbarMain` arriba. En ese caso `ScreenPlay` dibuja su
  /// propio boton de retroceso y el titulo en el app bar para no quedar sin
  /// cabecera ni navegacion.
  final bool standalone;
  const SongWidget({super.key, required this.data, this.standalone = false});

  static const SongPageController pageController = SongPageController();

  @override
  ConsumerState<SongWidget> createState() => _PlaySongState();
}

class _PlaySongState extends ConsumerState<SongWidget> {
  @override
  void initState() {
    debugPrint('Initializing SongWidget with data: ${widget.data}');
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    final playListId = widget.data['playListId'];
    final controller = ref.watch(songController);
    SongWidget.pageController.configurePlaylist(
      controller: controller,
      playlistId: playListId,
    );
    final args = SongWidget.pageController.resolveArgs(
      data: widget.data,
      controller: controller,
    );

    if (args == null) {
      return Center(child: Text(LocaleKeys.no_id_song.tr()));
    }

    final page = ScreenPlay(
      key: ValueKey(args.id),
      id: args.id,
      initialMode: args.initialMode,
      initialDuration: args.initialDuration,
      standalone: widget.standalone,
    );
    return KeepScreenOnScope(child: page);
  }
}

class ScreenPlay extends ConsumerStatefulWidget {
  final String id;
  final PlaybackMode? initialMode;
  final Duration? initialDuration;
  final bool standalone;
  const ScreenPlay({
    super.key,
    required this.id,
    this.initialMode,
    this.initialDuration,
    this.standalone = false,
  });

  @override
  ConsumerState<ScreenPlay> createState() => _ScreenPlayState();
}

class _ScreenPlayState extends ConsumerState<ScreenPlay>
    with AutomaticKeepAliveClientMixin<ScreenPlay> {
  @override
  void initState() {
    super.initState();
    _schedulePlaybackInitialization();
  }

  @override
  void didUpdateWidget(covariant ScreenPlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.id != widget.id ||
        oldWidget.initialMode != widget.initialMode ||
        oldWidget.initialDuration != widget.initialDuration) {
      _schedulePlaybackInitialization();
    }
  }

  void _schedulePlaybackInitialization() {
    final requestedId = widget.id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.id != requestedId) return;
      SongWidget.pageController.initializePlayback(
        controller: ref.read(songController),
        id: requestedId,
        initialMode: widget.initialMode,
        defaultMode: ref.read(defaultPlaybackModeControllerProvider),
        initialDuration: widget.initialDuration,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final controller = ref.watch(songController);
    final autoplayQueue = ref.watch(autoplayQueueControllerProvider);
    final autoplayNotifier = ref.read(autoplayQueueControllerProvider.notifier);
    final repeatEnabled = ref.watch(repeatModeControllerProvider);
    final repeatNotifier = ref.read(repeatModeControllerProvider.notifier);
    final audioTools = ref.watch(audioToolsControllerProvider);
    final audioToolsNotifier = ref.read(audioToolsControllerProvider.notifier);
    final currentVideoId = controller.currentVideoId ?? widget.id;
    final favorites = ref.watch(favoritesControllerProvider);
    final isFavorite = favorites.any(
      (favorite) => favorite.videoId == currentVideoId,
    );

    final theme = Theme.of(context);
    final isDesktop = useFlowDesktopShell(context);
    final lyricsQuery = _lyricsQueryFor(
      enabled: ref.watch(karaokeEnabledProvider),
      controller: controller,
      videoId: currentVideoId,
    );
    final page = Scaffold(
      backgroundColor: Colors.transparent,
      // Igual al mockup: el reproductor inmersivo no lleva toggle Audio/Video
      // arriba (el chip "Video" del pie cubre el cambio de modo). En el shell la
      // cabecera "REPRODUCIENDO" ya viene del app bar de home; solo en modo
      // standalone dibujamos un app bar propio con el boton de retroceso.
      appBar: widget.standalone
          ? AppBar(
              automaticallyImplyLeading: false,
              backgroundColor: Colors.transparent,
              elevation: 0,
              leading: IconButton(
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: theme.colorScheme.onSurface,
                ),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              // El mismo menu de opciones que la barra de Inicio.
              actions: const [NowPlayingMenu(), SizedBox(width: 8)],
            )
          : null,
      body: Column(
        children: [
          Expanded(
            child: ModernPlayerWidget(
              useSharedBackground: !widget.standalone,
              audioPlayer: controller.audioPlayer,
              videoController: controller.videoPlayerController,
              webEmbedVideoId: controller.webEmbedVideoId,
              currentVideoId: currentVideoId,
              videoTitle: controller.displayTitle,
              videoAuthor: controller.displayAuthor,
              thumbnailUrl: controller.displayThumbnailUrl,
              isLoading: ref.watch(songLoadingProvider),
              isFavorite: isFavorite,
              onToggleFavorite: currentVideoId.isEmpty
                  ? null
                  : () => _toggleFavorite(
                      context: context,
                      videoId: currentVideoId,
                      title: controller.displayTitle ?? currentVideoId,
                      author: controller.displayAuthor ?? '',
                      thumbnailUrl: controller.displayThumbnailUrl ?? '',
                    ),
              onRetryPlayback: controller.playbackFailed
                  ? controller.resumePlayback
                  : null,
              onPrevious: autoplayQueue.hasPrevious
                  ? () => SongWidget.pageController.playFromQueue(
                      controller: controller,
                      track: autoplayNotifier.playPrevious(),
                    )
                  : null,
              onNext: autoplayQueue.hasNext
                  ? () async => SongWidget.pageController.playFromQueue(
                      controller: controller,
                      track: await autoplayNotifier.playNext(),
                    )
                  : null,
              repeatEnabled: repeatEnabled,
              onToggleRepeat: repeatNotifier.toggle,
              shuffleEnabled: autoplayQueue.isShuffled,
              onShuffle: autoplayQueue.current != null
                  ? autoplayNotifier.toggleShuffle
                  : null,
              playbackRate: audioTools.playbackRate,
              normalizeVolume: audioTools.normalizeVolume,
              smoothTransitions: audioTools.smoothTransitions,
              onPlaybackRateChanged: audioToolsNotifier.setPlaybackRate,
              onNormalizeVolumeChanged: audioToolsNotifier.setNormalizeVolume,
              onSmoothTransitionsChanged:
                  audioToolsNotifier.setSmoothTransitions,
              // En escritorio el reproductor inmersivo muestra la cola a la
              // derecha.
              sourceLabel: isDesktop ? LocaleKeys.playing.tr() : null,
              // El boton de cola de la barra superior pliega el riel.
              sideRail: isDesktop && ref.watch(desktopQueueRailVisibleProvider)
                  ? TapRegion(
                      groupId: desktopQueueTapGroup,
                      behavior: HitTestBehavior.translucent,
                      onTapUpOutside: (_) => ref
                          .read(desktopQueueRailVisibleProvider.notifier)
                          .close(),
                      child: _PlayerQueueRail(lyricsQuery: lyricsQuery),
                    )
                  : null,
              // En movil la letra va sobre la caratula; en escritorio, en
              // una pestaña del riel derecho.
              lyricsQuery: isDesktop ? null : lyricsQuery,
              // En escritorio los chips del pie no se dibujan, asi que el
              // cambio a video y la cola viven en los controles del
              // reproductor (mockup "Escritorio · Reproduciendo").
              isVideo: controller.currentMode == PlaybackMode.video,
              onToggleVideo: isDesktop
                  ? () => controller.switchMode(
                      controller.currentMode == PlaybackMode.video
                          ? PlaybackMode.audio
                          : PlaybackMode.video,
                    )
                  : null,
              onToggleQueue: isDesktop
                  ? ref.read(desktopQueueRailVisibleProvider.notifier).toggle
                  : null,
            ),
          ),
          // Los accesos Video / Cola / Compartir viven en la barra superior
          // del shell; solo la pantalla suelta (sin shell) los lleva al pie.
          if (!isDesktop && widget.standalone)
            _PlayerActionChips(
              isVideo: controller.currentMode == PlaybackMode.video,
              onToggleVideo: () => controller.switchMode(
                controller.currentMode == PlaybackMode.video
                    ? PlaybackMode.audio
                    : PlaybackMode.video,
              ),
              onQueue: () =>
                  showNowPlayingQueueSheet(context: context, ref: ref),
              onShare: () => showShareSongSheet(context: context, ref: ref),
            ),
        ],
      ),
    );

    if (isDesktop) return page;
    // En movil la pantalla toma el color de la cancion: la caratula
    // desenfocada cubre todo el fondo, incluidos los accesos del pie, y el
    // texto pasa a claro para leerse encima.
    return Theme(
      data: playerOnDarkTheme(theme),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Opacity(
            opacity: 0.74,
            child: PlayerAmbientBackground(
              thumbnailUrl: controller.displayThumbnailUrl,
            ),
          ),
          page,
        ],
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;

  /// Cancion cuya letra se muestra, o null con Karaoke apagado o sin datos.
  static LyricsQuery? _lyricsQueryFor({
    required bool enabled,
    required SongController controller,
    required String videoId,
  }) {
    final title = controller.displayTitle ?? '';
    if (!enabled || videoId.isEmpty || title.isEmpty) return null;
    return LyricsQuery.fromYouTube(
      videoId: videoId,
      title: title,
      author: controller.displayAuthor ?? '',
    );
  }

  Future<void> _toggleFavorite({
    required BuildContext context,
    required String videoId,
    required String title,
    required String author,
    required String thumbnailUrl,
  }) async {
    if (videoId.isEmpty) return;
    final bool added;
    try {
      added = await ref
          .read(youtubeMusicSyncControllerProvider.notifier)
          .toggleFavorite(
            videoId: videoId,
            title: title,
            author: author,
            thumbnailUrl: thumbnailUrl,
          );
    } catch (error) {
      // No se pudo quitar el «Me gusta» en YouTube: sigue como favorita.
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            (error is YouTubeMusicSessionExpired
                    ? LocaleKeys.yt_account_session_expired_hint
                    : LocaleKeys.remove_synced_favorite_song_failed)
                .tr(),
          ),
        ),
      );
      return;
    }
    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(
          added
              ? LocaleKeys.added_to_favorites.tr()
              : LocaleKeys.removed_from_favorites.tr(),
        ),
        // Aviso breve: confirma el toque sin tapar los controles.
        duration: const Duration(milliseconds: 1200),
      ),
    );
  }
}

/// Fila de accesos rapidos al pie del reproductor: Video / Cola / Compartir.
class _PlayerActionChips extends StatelessWidget {
  const _PlayerActionChips({
    required this.isVideo,
    required this.onToggleVideo,
    required this.onQueue,
    required this.onShare,
  });

  final bool isVideo;
  final VoidCallback onToggleVideo;
  final VoidCallback onQueue;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _PlayerActionChip(
              icon: isVideo ? Icons.videocam_rounded : Icons.videocam_outlined,
              label: LocaleKeys.video.tr(),
              selected: isVideo,
              onTap: onToggleVideo,
            ),
            _PlayerActionChip(
              icon: Icons.queue_music_rounded,
              label: LocaleKeys.queue.tr(),
              onTap: onQueue,
            ),
            _PlayerActionChip(
              icon: Icons.ios_share_rounded,
              label: LocaleKeys.share.tr(),
              onTap: onShare,
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerActionChip extends StatelessWidget {
  const _PlayerActionChip({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final foreground = selected ? colors.primary : colors.onSurfaceVariant;

    return Material(
      color: selected
          ? colors.primary.withValues(alpha: 0.14)
          : colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(22),
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: foreground),
              const SizedBox(width: 8),
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(color: foreground),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Riel derecho del reproductor en escritorio con la cola de reproducción y,
/// con Karaoke encendido, una pestaña con la letra.
class _PlayerQueueRail extends ConsumerStatefulWidget {
  const _PlayerQueueRail({this.lyricsQuery});

  final LyricsQuery? lyricsQuery;

  @override
  ConsumerState<_PlayerQueueRail> createState() => _PlayerQueueRailState();
}

class _PlayerQueueRailState extends ConsumerState<_PlayerQueueRail> {
  bool _showLyrics = false;

  @override
  Widget build(BuildContext context) {
    final controller = ref.watch(songController);
    final lyricsQuery = widget.lyricsQuery;
    final showLyrics = _showLyrics && lyricsQuery != null;

    // Respaldo para la fila "sonando" cuando la canción se abrió sin cola
    // (favoritos, enlace directo…) y el autoplay todavía no la sembró.
    final fallbackTitle = controller.displayTitle ?? '';
    final currentFallback = fallbackTitle.isEmpty
        ? null
        : YouTubeSearchSuggestion(
            videoId: controller.currentVideoId ?? '',
            displayText: fallbackTitle,
            channelTitle: controller.displayAuthor ?? '',
            thumbnailUrl: controller.displayThumbnailUrl ?? '',
          );

    return SafeArea(
      left: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
            child: Row(
              children: [
                _RailTab(
                  label: LocaleKeys.up_next.tr(),
                  selected: !showLyrics,
                  onTap: () => setState(() => _showLyrics = false),
                ),
                if (lyricsQuery != null) ...[
                  const SizedBox(width: 20),
                  _RailTab(
                    label: LocaleKeys.lyrics.tr(),
                    selected: showLyrics,
                    onTap: () => setState(() => _showLyrics = true),
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: showLyrics
                ? PlayerLyricsLive(
                    player: controller.audioPlayer,
                    query: lyricsQuery,
                  )
                : NowPlayingQueueView(
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 18),
                    reorderable: false,
                    pinCurrent: true,
                    currentFallback: currentFallback,
                    onPlay: (track) => SongWidget.pageController.playFromQueue(
                      controller: ref.read(songController),
                      track: track,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// Pestaña del riel: subrayada con el acento cuando esta elegida.
class _RailTab extends StatelessWidget {
  const _RailTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Column(
            children: [
              Text(
                label,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: selected ? colors.primary : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 5),
              Container(
                width: 22,
                height: 2,
                decoration: BoxDecoration(
                  color: selected ? colors.primary : Colors.transparent,
                  borderRadius: BorderRadius.circular(1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
