import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/audio/now_playing_provider.dart';
import 'package:flow_music/core/utils/adaptive_layout.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/library/presentation/widgets/library_empty_card.dart';
import 'package:flow_music/features/offline/presentation/widgets/offline_collection_button.dart';
import 'package:flow_music/features/song/presentation/controllers/artist_playback_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/song/presentation/utils/open_song_view.dart';
import 'package:flow_music/features/song/presentation/widgets/artist_song_tile.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_sync_action.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_playlist_actions.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Canciones de una lista de la cuenta. Tocar una reproduce la lista entera
/// como cola cerrada, igual que la lista de un artista.
///
/// Con [savedTracks] (apartado «YouTube») muestra la copia guardada en el
/// dispositivo, que se actualiza al sincronizar; sin ellas pide la lista a
/// YouTube (filas del Inicio).
class YouTubeMusicPlaylistPage extends ConsumerWidget {
  const YouTubeMusicPlaylistPage({
    super.key,
    required this.playlist,
    this.savedTracks,
  });

  final YouTubeMusicPlaylist playlist;
  final List<YouTubeSearchSuggestion>? savedTracks;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = youtubeMusicPlaylistTracksProvider(playlist.id);
    final saved = savedTracks;
    final tracks = saved == null
        ? ref.watch(provider)
        : AsyncValue.data(
            ref.watch(
                  youtubeLibraryProvider.select(
                    (library) => library
                        .where((entry) => entry.playlist.id == playlist.id)
                        .firstOrNull
                        ?.tracks,
                  ),
                ) ??
                saved,
          );
    final currentId = ref.watch(
      songController.select((controller) => controller.currentVideoId),
    );
    final isPlaying = ref.watch(nowPlayingIsPlayingProvider).value ?? false;
    final colors = Theme.of(context).colorScheme;
    // Solo las listas propias guardadas se editan (no Me gusta ni mixes).
    final editable = saved != null && canDeleteYouTubePlaylist(playlist.id);
    final songIds = [
      for (final song in tracks.value ?? const <YouTubeSearchSuggestion>[])
        if (song.videoId.isNotEmpty) song.videoId,
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          playlist.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (songIds.isNotEmpty)
            OfflineCollectionButton(
              collectionId: 'yt:${playlist.id}',
              videoIds: songIds,
            ),
          if (editable)
            IconButton(
              tooltip: LocaleKeys.rename_playlist.tr(),
              icon: const Icon(Icons.edit_rounded),
              onPressed: () => renameYouTubePlaylist(
                context: context,
                ref: ref,
                playlist: playlist,
              ),
            ),
          if (editable)
            IconButton(
              tooltip: LocaleKeys.yt_playlist_delete_title.tr(),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: () async {
                final navigator = Navigator.of(context);
                final deleted = await confirmDeleteYouTubePlaylist(
                  context: context,
                  ref: ref,
                  playlist: playlist,
                );
                if (deleted) navigator.maybePop();
              },
            ),
        ],
      ),
      body: tracks.when(
        loading: () => const Center(
          child: CircularProgressIndicator.adaptive(strokeWidth: 2),
        ),
        error: (_, _) => _LoadError(onRetry: () => ref.invalidate(provider)),
        data: (songs) {
          if (songs.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(16),
              child: LibraryEmptyCard(
                icon: Icons.queue_music_rounded,
                message: LocaleKeys.empty_playlist.tr(),
                colors: colors,
                minHeight: 220,
              ),
            );
          }
          final inset = flowSongListInset(MediaQuery.sizeOf(context).width);
          return RefreshIndicator(
            onRefresh: () => saved == null
                ? ref.refresh(provider.future)
                : syncYouTubeMusic(context, ref),
            child: ListView.separated(
              padding: EdgeInsets.fromLTRB(
                inset,
                12,
                inset,
                flowListBottomInset(context),
              ),
              itemCount: songs.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final song = songs[index];
                final isCurrent = song.videoId == currentId;
                final tile = ArtistSongTile(
                  song: song,
                  isCurrent: isCurrent,
                  isPlaying: isCurrent && isPlaying,
                  onLongPress: editable
                      ? () => showYouTubeTrackOptions(
                          context: context,
                          ref: ref,
                          playlist: playlist,
                          song: song,
                        )
                      : null,
                  onTap: () {
                    final playback = ref.read(artistPlaybackControllerProvider);
                    // La que ya suena se pausa o reanuda; otra abre su vista.
                    if (isCurrent) {
                      unawaited(
                        playback.play(songs, index, isPlaying: isPlaying),
                      );
                      return;
                    }
                    playback.queue(songs, index);
                    unawaited(openSongView(context, song));
                  },
                );
                if (!editable) return tile;
                // Deslizar a la izquierda quita la cancion de la lista.
                return Dismissible(
                  key: ValueKey('yt-track-${playlist.id}-${song.videoId}'),
                  direction: DismissDirection.endToStart,
                  confirmDismiss: (_) => removeYouTubePlaylistTrack(
                    context: context,
                    ref: ref,
                    playlist: playlist,
                    song: song,
                  ),
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      color: colors.errorContainer,
                    ),
                    child: Icon(
                      Icons.playlist_remove_rounded,
                      color: colors.onErrorContainer,
                    ),
                  ),
                  child: tile,
                );
              },
            ),
          );
        },
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              LocaleKeys.yt_account_load_error.tr(),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: onRetry,
              child: Text(LocaleKeys.retry.tr()),
            ),
          ],
        ),
      ),
    );
  }
}
