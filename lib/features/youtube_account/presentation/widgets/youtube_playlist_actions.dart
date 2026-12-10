import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/library/data/downloaded_audio.dart';
import 'package:flow_music/features/playlists/presentation/widgets/playlist_actions.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/youtube_account/data/youtube_library_store.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_sync.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_sync_controller.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Listas de la cuenta que aceptan canciones: «Me gusta» y los mixes los
/// arma YouTube solo.
List<SavedYouTubePlaylist> editableYouTubePlaylists(WidgetRef ref) {
  if (ref.read(youtubeMusicAccountRepositoryProvider) == null) return const [];
  return [
    for (final saved in ref.read(youtubeLibraryProvider))
      if (saved.playlist.id != youtubeLikedPlaylistId &&
          !saved.playlist.id.startsWith('RD'))
        saved,
  ];
}

/// Si la cancion se puede mandar a una lista de YouTube Music.
bool canAddToYouTubePlaylist(WidgetRef ref, DownloadedAudio audio) {
  return audio.videoId.isNotEmpty &&
      ref.read(youtubeMusicAccountRepositoryProvider) != null;
}

/// Agrega la cancion a una lista de la cuenta de YouTube Music.
Future<void> addToYouTubePlaylist({
  required BuildContext context,
  required WidgetRef ref,
  required String playlistId,
  required DownloadedAudio audio,
}) {
  return _editYouTube(context, ref, (repository, library) async {
    await repository.addToPlaylist(playlistId, [audio.videoId]);
    await library.addTrack(playlistId, _song(audio));
  });
}

/// Crea una lista privada en YouTube Music con la cancion dentro.
Future<void> createYouTubePlaylist({
  required BuildContext context,
  required WidgetRef ref,
  required String name,
  required DownloadedAudio audio,
}) {
  return _editYouTube(context, ref, (repository, library) async {
    final id = await repository.createPlaylist(name, '');
    await repository.addToPlaylist(id, [audio.videoId]);
    await library.addPlaylist(
      SavedYouTubePlaylist(
        playlist: YouTubeMusicPlaylist(
          id: id,
          title: name,
          subtitle: '',
          thumbnailUrl: audio.thumbnailUrl,
        ),
        tracks: [_song(audio)],
      ),
    );
  });
}

/// Si la lista se puede borrar: «Me gusta» y los mixes los arma YouTube.
bool canDeleteYouTubePlaylist(String playlistId) {
  return playlistId != youtubeLikedPlaylistId && !playlistId.startsWith('RD');
}

/// Opciones de una lista de la cuenta (mantener presionada): cambiar el
/// nombre o eliminarla.
Future<void> showYouTubePlaylistOptions({
  required BuildContext context,
  required WidgetRef ref,
  required YouTubeMusicPlaylist playlist,
}) async {
  final action = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final colors = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                playlist.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.edit_rounded),
              title: Text(LocaleKeys.rename_playlist.tr()),
              onTap: () => Navigator.of(sheetContext).pop('rename'),
            ),
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: colors.error),
              title: Text(
                LocaleKeys.delete.tr(),
                style: TextStyle(color: colors.error),
              ),
              onTap: () => Navigator.of(sheetContext).pop('delete'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
  if (!context.mounted) return;
  switch (action) {
    case 'rename':
      await renameYouTubePlaylist(
        context: context,
        ref: ref,
        playlist: playlist,
      );
    case 'delete':
      await confirmDeleteYouTubePlaylist(
        context: context,
        ref: ref,
        playlist: playlist,
      );
  }
}

/// Opciones de una cancion de una lista propia (mantener presionada).
Future<void> showYouTubeTrackOptions({
  required BuildContext context,
  required WidgetRef ref,
  required YouTubeMusicPlaylist playlist,
  required YouTubeSearchSuggestion song,
}) async {
  final remove = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (sheetContext) {
      final colors = Theme.of(sheetContext).colorScheme;
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
              child: Text(
                song.displayText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(sheetContext).textTheme.titleMedium,
              ),
            ),
            ListTile(
              leading: Icon(Icons.playlist_remove_rounded, color: colors.error),
              title: Text(
                LocaleKeys.remove_from_playlist.tr(),
                style: TextStyle(color: colors.error),
              ),
              onTap: () => Navigator.of(sheetContext).pop(true),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
  if (remove != true || !context.mounted) return;
  await removeYouTubePlaylistTrack(
    context: context,
    ref: ref,
    playlist: playlist,
    song: song,
  );
}

/// Quita la cancion de la lista en YouTube Music y en la app. Devuelve true
/// si se quito.
Future<bool> removeYouTubePlaylistTrack({
  required BuildContext context,
  required WidgetRef ref,
  required YouTubeMusicPlaylist playlist,
  required YouTubeSearchSuggestion song,
}) async {
  final repository = ref.read(youtubeMusicAccountRepositoryProvider);
  if (repository == null) return false;
  final library = ref.read(youtubeLibraryProvider.notifier);
  final messenger = ScaffoldMessenger.maybeOf(context);

  var removed = false;
  String message;
  try {
    await repository.removeFromPlaylist(playlist.id, song.videoId);
    await library.removeTrack(playlist.id, song.videoId);
    removed = true;
    message = LocaleKeys.removed_from_playlist.tr();
  } on YouTubeMusicSessionExpired {
    message = LocaleKeys.yt_account_session_expired_hint.tr();
  } catch (_) {
    message = LocaleKeys.yt_playlist_remove_track_error.tr();
  }
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(
      content: Text(message),
      duration: const Duration(milliseconds: 1200),
    ),
  );
  return removed;
}

/// Pide el nuevo nombre y lo cambia en YouTube Music y en la app.
Future<void> renameYouTubePlaylist({
  required BuildContext context,
  required WidgetRef ref,
  required YouTubeMusicPlaylist playlist,
}) async {
  final repository = ref.read(youtubeMusicAccountRepositoryProvider);
  if (repository == null || !canDeleteYouTubePlaylist(playlist.id)) return;
  final library = ref.read(youtubeLibraryProvider.notifier);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final name = await askNewPlaylistName(context, playlist.title);
  if (name == null) return;

  String message;
  try {
    await repository.renamePlaylist(playlist.id, name);
    await library.renamePlaylist(playlist.id, name);
    message = LocaleKeys.playlist_renamed.tr();
  } on YouTubeMusicSessionExpired {
    message = LocaleKeys.yt_account_session_expired_hint.tr();
  } catch (_) {
    message = LocaleKeys.yt_playlist_rename_error.tr();
  }
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
  );
}

/// Pide confirmacion y borra la lista en YouTube Music y en la app.
/// Devuelve true si se borro.
Future<bool> confirmDeleteYouTubePlaylist({
  required BuildContext context,
  required WidgetRef ref,
  required YouTubeMusicPlaylist playlist,
}) async {
  final repository = ref.read(youtubeMusicAccountRepositoryProvider);
  if (repository == null || !canDeleteYouTubePlaylist(playlist.id)) {
    return false;
  }
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(LocaleKeys.yt_playlist_delete_title.tr()),
      content: Text(
        LocaleKeys.yt_playlist_delete_body.tr(args: [playlist.title]),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(LocaleKeys.cancel.tr()),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.error,
            foregroundColor: Theme.of(context).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(LocaleKeys.delete.tr()),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return false;

  final messenger = ScaffoldMessenger.maybeOf(context);
  String message;
  var deleted = false;
  try {
    await repository.deletePlaylist(playlist.id);
    await ref.read(youtubeLibraryProvider.notifier).removePlaylist(playlist.id);
    message = LocaleKeys.yt_playlist_deleted.tr();
    deleted = true;
    ref.read(youtubeMusicSyncControllerProvider.notifier).syncInBackground();
  } on YouTubeMusicSessionExpired {
    message = LocaleKeys.yt_account_session_expired_hint.tr();
  } catch (_) {
    message = LocaleKeys.yt_playlist_delete_error.tr();
  }
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
  );
  return deleted;
}

Future<void> _editYouTube(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function(
    YouTubeMusicAccountRepository repository,
    YouTubeLibraryController library,
  )
  edit,
) async {
  final repository = ref.read(youtubeMusicAccountRepositoryProvider);
  if (repository == null) return;
  final library = ref.read(youtubeLibraryProvider.notifier);
  final messenger = ScaffoldMessenger.maybeOf(context);

  String message;
  try {
    await edit(repository, library);
    message = LocaleKeys.playlist_added.tr();
  } on YouTubeMusicSessionExpired {
    message = LocaleKeys.yt_account_session_expired_hint.tr();
  } catch (_) {
    message = LocaleKeys.yt_playlist_add_error.tr();
  }

  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
  );
}

YouTubeSearchSuggestion _song(DownloadedAudio audio) {
  return YouTubeSearchSuggestion(
    videoId: audio.videoId,
    displayText: audio.title,
    channelTitle: audio.author,
    thumbnailUrl: audio.thumbnailUrl,
  );
}
