import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/favorites/presentation/controllers/favorites_controller.dart';
import 'package:flow_music/features/home/presentation/controllers/home_app_bar_action_controller.dart';
import 'package:flow_music/features/home/presentation/controllers/home_app_bar_view_state.dart';
import 'package:flow_music/features/home/presentation/controllers/now_playing_details_view_state.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Menu de opciones de la cancion que suena (video, cola, favoritos,
/// temporizador, descargas…).
///
/// Se arma solo con el estado de la reproduccion, asi que sirve igual en la
/// barra de Inicio y en la vista de la cancion que se abre desde Favoritos o
/// la Biblioteca.
class NowPlayingMenu extends ConsumerWidget {
  const NowPlayingMenu({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final songState = ref.watch(songController);
    final item = HomeAppBarViewState.fromSongState(
      songState: songState,
      nowPlayingTitle: null,
      showNowPlayingTitle: false,
    ).nowPlayingItem;
    final state = NowPlayingDetailsViewState.fromPlayback(
      item: item,
      isDownloaded: songState.hasDownloadedCurrentMedia,
      isOfflineSaved: songState.hasOfflineCurrentAudio,
      isLoading: songState.isLoading,
      isDownloading: songState.isDownloading,
      isSavingOffline: songState.isSavingOffline,
      downloadProgress: songState.downloadProgress,
      offlineProgress: songState.offlineProgress,
      isFavorite:
          item.videoId.isNotEmpty &&
          ref
              .watch(favoritesControllerProvider)
              .any((favorite) => favorite.videoId == item.videoId),
    );
    final actions = HomeAppBarActionController(ref: ref);
    return NowPlayingMenuButton(
      state: state,
      onSelected: (action) => actions.handleNowPlayingMenuAction(
        context: context,
        action: action,
        item: state.item,
      ),
    );
  }
}

class NowPlayingMenuButton extends StatelessWidget {
  final NowPlayingDetailsViewState state;
  final ValueChanged<HomeAppBarMenuAction> onSelected;

  const NowPlayingMenuButton({
    super.key,
    required this.state,
    required this.onSelected,
  });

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
            child: _MenuRow(
              icon: state.item.isVideo
                  ? Icons.videocam_rounded
                  : Icons.videocam_outlined,
              label: LocaleKeys.video.tr(),
            ),
          ),
          PopupMenuItem(
            value: HomeAppBarMenuAction.queue,
            child: _MenuRow(
              icon: Icons.queue_music_rounded,
              label: LocaleKeys.queue.tr(),
            ),
          ),
          if (!kIsWeb && state.item.videoId.isNotEmpty)
            PopupMenuItem(
              value: HomeAppBarMenuAction.moreLikeThis,
              child: _MenuRow(
                icon: Icons.auto_awesome_rounded,
                label: LocaleKeys.yt_more_like_this.tr(),
              ),
            ),
          PopupMenuItem(
            value: HomeAppBarMenuAction.share,
            child: _MenuRow(
              icon: Icons.ios_share_rounded,
              label: LocaleKeys.share.tr(),
            ),
          ),
          const PopupMenuDivider(),
          PopupMenuItem(
            value: HomeAppBarMenuAction.favorite,
            child: _MenuRow(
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
            child: _MenuRow(
              icon: Icons.playlist_add_rounded,
              label: LocaleKeys.add_to_playlist.tr(),
            ),
          ),
          PopupMenuItem(
            value: HomeAppBarMenuAction.sleepTimer,
            child: _MenuRow(
              icon: Icons.bedtime_rounded,
              label: LocaleKeys.sleep_timer.tr(),
            ),
          ),
          PopupMenuItem(
            value: HomeAppBarMenuAction.audioTools,
            child: _MenuRow(
              icon: Icons.tune_rounded,
              label: LocaleKeys.audio_tools.tr(),
            ),
          ),
          if (!kIsWeb) ...[
            const PopupMenuDivider(),
            PopupMenuItem(
              value: HomeAppBarMenuAction.download,
              enabled: !state.isLoading,
              child: _MenuRow(
                icon: state.isDownloaded
                    ? Icons.folder_open_rounded
                    : Icons.download_rounded,
                label: downloadLabel,
              ),
            ),
            PopupMenuItem(
              value: HomeAppBarMenuAction.offline,
              enabled: !state.item.isVideo && !state.isLoading,
              child: _MenuRow(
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

class _MenuRow extends StatelessWidget {
  final IconData icon;
  final String label;

  const _MenuRow({required this.icon, required this.label});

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
