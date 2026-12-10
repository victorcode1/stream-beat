import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/audio/now_playing_provider.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/favorites/presentation/controllers/favorites_controller.dart';
import 'package:flow_music/features/home/presentation/controllers/home_app_bar_action_controller.dart';
import 'package:flow_music/features/home/presentation/controllers/home_app_bar_view_state.dart';
import 'package:flow_music/features/home/presentation/controllers/now_playing_details_view_state.dart';
import 'package:flow_music/features/home/presentation/providers/text_search.dart';
import 'package:flow_music/features/home/presentation/widgets/home_app_bar_title.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_account_button.dart';
import 'package:flow_music/features/youtube_account/youtube_account_feature.dart';
import 'package:flow_music/shared/voice_search/voice_search_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// App bar principal de home.
///
/// Compone la vista y delega la lógica de acciones a su controller de presentación.
class AppAbarMain extends ConsumerStatefulWidget
    implements PreferredSizeWidget {
  final Function(String)? query;
  final Future Function() showSearch;
  final String? sectionSearchHint;
  final bool showNowPlayingDetails;
  final bool showNowPlayingTitle;

  /// El shell esta mostrando algo encima de las sugerencias (p. ej. la lista de
  /// una categoria). Sin esta flecha no habia como volver al home.
  final bool showBack;

  /// Que hacer al tocar la flecha cuando no estamos en el reproductor.
  final VoidCallback? onBack;

  const AppAbarMain({
    super.key,
    this.query,
    required this.showSearch,
    this.sectionSearchHint,
    this.showNowPlayingDetails = false,
    this.showNowPlayingTitle = true,
    this.showBack = false,
    this.onBack,
  });

  @override
  ConsumerState<AppAbarMain> createState() => _AppAbarMainState();

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (showNowPlayingDetails ? 40 : 20));
}

class _AppAbarMainState extends ConsumerState<AppAbarMain> {
  bool _isSearchingSection = false;

  void _toggleSectionSearch() {
    if (_isSearchingSection) {
      ref.read(searchProvider).clear();
    }
    setState(() => _isSearchingSection = !_isSearchingSection);
  }

  @override
  Widget build(BuildContext context) {
    final sectionSearchHint = widget.sectionSearchHint;
    final isSearchingSection = sectionSearchHint != null && _isSearchingSection;
    final songState = ref.watch(songController);
    final nowPlayingTitle = ref.watch(nowPlayingTitleProvider).asData?.value;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final actions = HomeAppBarActionController(ref: ref);
    final viewState = HomeAppBarViewState.fromSongState(
      songState: songState,
      nowPlayingTitle: nowPlayingTitle,
      showNowPlayingTitle: widget.showNowPlayingTitle,
    );
    final detailsState = NowPlayingDetailsViewState.fromPlayback(
      item: viewState.nowPlayingItem,
      isDownloaded: songState.hasDownloadedCurrentMedia,
      isOfflineSaved: songState.hasOfflineCurrentAudio,
      isLoading: songState.isLoading,
      isDownloading: songState.isDownloading,
      isSavingOffline: songState.isSavingOffline,
      downloadProgress: songState.downloadProgress,
      offlineProgress: songState.offlineProgress,
      isFavorite:
          widget.showNowPlayingDetails &&
          viewState.nowPlayingItem.videoId.isNotEmpty &&
          ref
              .watch(favoritesControllerProvider)
              .any((fav) => fav.videoId == viewState.nowPlayingItem.videoId),
    );

    return AppBar(
      // Transparente para integrarse con el fondo ambiente (gradiente teñido
      // por el acento); antes era un bloque solido que no combinaba con el
      // cuerpo.
      backgroundColor: Colors.transparent,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      // Sin drawer: la navegacion vive en la barra inferior. Solo mostramos el
      // boton de retroceso cuando estamos en el reproductor a pantalla completa.
      automaticallyImplyLeading: false,
      leading: widget.showNowPlayingDetails || widget.showBack
          ? IconButton(
              icon: Icon(
                Icons.arrow_back_ios_new_rounded,
                color: colorScheme.onSurface,
              ),
              onPressed: widget.showNowPlayingDetails
                  ? () => actions.handleBack(context)
                  : (widget.onBack ?? () => actions.handleBack(context)),
            )
          : null,
      title: widget.showNowPlayingDetails
          ? _NowPlayingDetailsBar(
              state: detailsState,
              onSelected: (action) => actions.handleNowPlayingMenuAction(
                context: context,
                action: action,
                item: detailsState.item,
              ),
            )
          : isSearchingSection
          ? TextField(
              controller: ref.watch(searchProvider),
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: sectionSearchHint,
                isDense: true,
                suffixIcon: VoiceSearchButton.isSupported
                    ? VoiceSearchButton(
                        key: ValueKey(sectionSearchHint),
                        onResult: ref.read(searchProvider.notifier).setValue,
                      )
                    : null,
              ),
            )
          : Row(
              children: [
                // Cuenta de YouTube Music junto al titulo (no existe en web).
                if (youtubeAccountAvailable) ...[
                  const YouTubeMusicAccountButton(),
                  const SizedBox(width: 12),
                ],
                Flexible(
                  child: HomeAppBarTitle(
                    titleText: viewState.titleText,
                    hasNowPlaying: viewState.hasNowPlaying,
                  ),
                ),
              ],
            ),
      actions: [
        if (viewState.playlistItem != null &&
            !widget.showNowPlayingDetails &&
            !isSearchingSection) ...[
          Container(
            margin: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              color: colorScheme.surfaceContainerHighest,
            ),
            child: IconButton(
              tooltip: LocaleKeys.add_to_playlist.tr(),
              icon: Icon(
                Icons.playlist_add_rounded,
                color: colorScheme.onSurface,
                size: 22,
              ),
              onPressed: () => actions.addToPlaylist(
                context: context,
                audio: viewState.playlistItem!,
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
        if (!widget.showNowPlayingDetails) ...[
          // Buscador como icono cuadrado (diseno StreamBeat): abre la busqueda;
          // ya no hay campo de texto grande en el header.
          Container(
            width: 40,
            height: 40,
            margin: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              color: colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: colorScheme.outlineVariant),
            ),
            child: IconButton(
              padding: EdgeInsets.zero,
              iconSize: 20,
              tooltip: isSearchingSection
                  ? LocaleKeys.close.tr()
                  : sectionSearchHint ?? LocaleKeys.search.tr(),
              onPressed: sectionSearchHint == null
                  ? widget.showSearch
                  : _toggleSectionSearch,
              icon: Icon(
                isSearchingSection ? Icons.close_rounded : Icons.search_rounded,
                color: colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(width: 10),
          const SizedBox(width: 12),
        ],
      ],
    );
  }
}

class _NowPlayingDetailsBar extends StatelessWidget {
  final NowPlayingDetailsViewState state;
  final ValueChanged<HomeAppBarMenuAction> onSelected;

  const _NowPlayingDetailsBar({required this.state, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        // El centro va vacio: titulo y artista ya estan grandes en el
        // reproductor, repetirlos aqui solo hacia ruido.
        const Spacer(),
        _NowPlayingMenuButton(state: state, onSelected: onSelected),
      ],
    );
  }
}

class _NowPlayingMenuButton extends StatelessWidget {
  final NowPlayingDetailsViewState state;
  final ValueChanged<HomeAppBarMenuAction> onSelected;

  const _NowPlayingMenuButton({required this.state, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final downloadLabel = state.isDownloaded
        ? LocaleKeys.view_downloaded_file.tr()
        : state.item.isVideo
        ? LocaleKeys.download_video.tr()
        : LocaleKeys.download_audio.tr();
    final offlineLabel = state.isOfflineSaved
        ? LocaleKeys.remove_offline.tr()
        : LocaleKeys.save_offline.tr();

    return SizedBox(
      width: 38,
      height: 38,
      child: PopupMenuButton<HomeAppBarMenuAction>(
        tooltip: LocaleKeys.audio_tools.tr(),
        icon: Icon(Icons.more_vert_rounded, color: colors.onSurface),
        onSelected: onSelected,
        itemBuilder: (context) => [
          PopupMenuItem(
            value: HomeAppBarMenuAction.toggleVideo,
            child: _NowPlayingMenuRow(
              icon: state.item.isVideo
                  ? Icons.videocam_rounded
                  : Icons.videocam_outlined,
              label: LocaleKeys.video.tr(),
            ),
          ),
          PopupMenuItem(
            value: HomeAppBarMenuAction.queue,
            child: _NowPlayingMenuRow(
              icon: Icons.queue_music_rounded,
              label: LocaleKeys.queue.tr(),
            ),
          ),
          PopupMenuItem(
            value: HomeAppBarMenuAction.share,
            child: _NowPlayingMenuRow(
              icon: Icons.ios_share_rounded,
              label: LocaleKeys.share.tr(),
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: HomeAppBarMenuAction.favorite,
            child: _NowPlayingMenuRow(
              icon: state.isFavorite
                  ? Icons.favorite_rounded
                  : Icons.favorite_border_rounded,
              label: state.isFavorite
                  ? LocaleKeys.remove_from_favorites.tr()
                  : LocaleKeys.add_to_favorites.tr(),
            ),
          ),
          PopupMenuItem(
            value: HomeAppBarMenuAction.addToPlaylist,
            child: _NowPlayingMenuRow(
              icon: Icons.playlist_add_rounded,
              label: LocaleKeys.add_to_playlist.tr(),
            ),
          ),
          PopupMenuItem(
            value: HomeAppBarMenuAction.sleepTimer,
            child: _NowPlayingMenuRow(
              icon: Icons.bedtime_rounded,
              label: LocaleKeys.sleep_timer.tr(),
            ),
          ),
          PopupMenuItem(
            value: HomeAppBarMenuAction.audioTools,
            child: _NowPlayingMenuRow(
              icon: Icons.tune_rounded,
              label: LocaleKeys.audio_tools.tr(),
            ),
          ),
          if (!kIsWeb) ...[
            const PopupMenuDivider(),
            PopupMenuItem(
              value: HomeAppBarMenuAction.download,
              enabled: !state.isLoading,
              child: _NowPlayingMenuRow(
                icon: state.isDownloaded
                    ? Icons.folder_open_rounded
                    : Icons.download_rounded,
                label: downloadLabel,
              ),
            ),
            PopupMenuItem(
              value: HomeAppBarMenuAction.offline,
              enabled: !state.item.isVideo && !state.isLoading,
              child: _NowPlayingMenuRow(
                icon: state.isOfflineSaved
                    ? Icons.offline_pin_rounded
                    : Icons.offline_bolt_rounded,
                label: offlineLabel,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _NowPlayingMenuRow extends StatelessWidget {
  final IconData icon;
  final String label;

  const _NowPlayingMenuRow({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Icon(icon, size: 20, color: colors.primary),
        const SizedBox(width: 12),
        Flexible(
          child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}
