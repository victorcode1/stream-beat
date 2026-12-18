import 'dart:async';

import 'package:flow_music/features/favorites/presentation/controllers/favorites_controller.dart';
import 'package:flow_music/features/playlists/presentation/controllers/playlists_controller.dart';
import 'package:flow_music/features/search/data/repositories/youtube_suggestions_repository.dart';
import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flow_music/features/youtube_account/data/recognized_youtube_playlist.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_sync.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final youtubeMusicSyncControllerProvider =
    NotifierProvider<YouTubeMusicSyncController, bool>(
      YouTubeMusicSyncController.new,
    );

/// Resumen para el aviso al terminar.
class YouTubeMusicSyncSummary {
  const YouTubeMusicSyncSummary({
    required this.playlistsSaved,
    required this.favoritesAdded,
    required this.changesSent,
  });

  /// Listas de YouTube guardadas en el apartado «YouTube».
  final int playlistsSaved;

  /// «Me gusta» de YouTube que se sumaron a Favoritas.
  final int favoritesAdded;

  /// «Me gusta» y canciones de listas enviados a YouTube.
  final int changesSent;
}

/// Sincroniza favoritas y Biblioteca con la cuenta de YouTube Music. El
/// estado indica si hay una sincronizacion en curso.
class YouTubeMusicSyncController extends Notifier<bool> {
  Future<void> _pendingOperation = Future.value();

  @override
  bool build() => false;

  /// Guarda en la cuenta actual una coincidencia de Shazam verificada.
  /// Si no se encuentra la canción en YouTube, conserva el historial local.
  Future<bool> saveRecognizedSong(
    RecognizedSong song, {
    required Future<void> localSave,
  }) async {
    final repository = ref.read(youtubeMusicAccountRepositoryProvider);
    await localSave;
    if (repository == null || song.fromStation || song.artist.trim().isEmpty) {
      return false;
    }
    return _enqueue(() async {
      _checkCurrentAccount(repository);
      final candidates = await searchSongsAndVideos(
        song.searchQuery,
        includeMusic: true,
      );
      final saved = await RecognizedYouTubePlaylist(repository).save(
        song: song,
        candidates: candidates,
        checkAccount: () => _checkCurrentAccount(repository),
      );
      if (saved == null) return false;
      final playlists = ref.read(youtubeLibraryProvider);
      await ref.read(youtubeLibraryProvider.notifier).replaceAll([
        saved,
        for (final playlist in playlists)
          if (playlist.playlist.id != saved.playlist.id) playlist,
      ]);
      return true;
    });
  }

  /// Devuelve null si ya habia una en curso o no hay cuenta conectada.
  Future<YouTubeMusicSyncSummary?> sync() async {
    final repository = ref.read(youtubeMusicAccountRepositoryProvider);
    if (state || repository == null) return null;
    state = true;
    try {
      return await _enqueue(() => _sync(repository));
    } finally {
      state = false;
    }
  }

  /// Sincroniza todo en segundo plano tras un cambio (borrar una lista,
  /// quitar o poner una favorita). Sin cuenta, o si ya hay una en curso, no
  /// hace nada; los errores se ignoran porque el cambio ya quedo hecho.
  void syncInBackground() {
    if (ref.read(youtubeMusicAccountRepositoryProvider) == null) return;
    unawaited(sync().then<void>((_) {}, onError: (_, _) {}));
  }

  /// Pone o quita la cancion de Favoritas y lo refleja en la cuenta: al
  /// quitarla se le quita el «Me gusta» (si no, la proxima sincronizacion la
  /// volveria a traer). Devuelve true si quedo como favorita.
  Future<bool> toggleFavorite({
    required String videoId,
    required String title,
    required String author,
    required String thumbnailUrl,
  }) async {
    if (videoId.isEmpty) return false;
    final favorites = ref.read(favoritesControllerProvider.notifier);
    if (favorites.isFavorite(videoId)) {
      await removeFavorite(
        videoId,
        repository: ref.read(youtubeMusicAccountRepositoryProvider),
      );
      return false;
    }
    await _enqueue(
      () => favorites.add(
        videoId: videoId,
        title: title,
        author: author,
        thumbnailUrl: thumbnailUrl,
      ),
    );
    // La sincronizacion marca el «Me gusta» de las favoritas nuevas.
    syncInBackground();
    return true;
  }

  /// Quita la favorita (y su «Me gusta» en la cuenta) y sincroniza todo.
  Future<void> removeFavorite(
    String videoId, {
    required YouTubeMusicAccountRepository? repository,
  }) async {
    await _removeFavorite(videoId, repository: repository);
    if (repository != null) syncInBackground();
  }

  Future<void> _removeFavorite(
    String videoId, {
    required YouTubeMusicAccountRepository? repository,
  }) => _enqueue(() async {
    final favorites = ref.read(favoritesControllerProvider.notifier);
    if (!favorites.isFavorite(videoId)) return;
    if (repository != null) {
      _checkCurrentAccount(repository);
      await repository.removeLike(videoId);
      _checkCurrentAccount(repository);
      final library = ref.read(youtubeLibraryProvider.notifier);
      await library.removeLikedTrack(videoId);
    }
    await favorites.remove(videoId);
  });

  Future<YouTubeMusicSyncSummary> _sync(
    YouTubeMusicAccountRepository repository,
  ) async {
    _checkCurrentAccount(repository);
    final favorites = ref.read(favoritesControllerProvider);
    final playlists = ref.read(playlistsControllerProvider);
    final result = await YouTubeMusicSync(repository).run(
      favoriteIds: [for (final song in favorites) song.videoId],
      playlists: [
        for (final playlist in playlists)
          StreamBeatSyncList(
            name: playlist.name,
            // Los archivos sueltos sin video de YouTube no se pueden copiar.
            videoIds: [for (final audio in playlist.items) audio.videoId],
          ),
      ],
    );

    _checkCurrentAccount(repository);
    await ref.read(youtubeLibraryProvider.notifier).replaceAll(result.library);
    final favoritesAdded = await _addLikedToFavorites(result);
    await ref.read(youtubeLastSyncProvider.notifier).markSynced(DateTime.now());

    return YouTubeMusicSyncSummary(
      playlistsSaved: result.library.length,
      favoritesAdded: favoritesAdded,
      changesSent: result.likesSent + result.songsSent,
    );
  }

  void _checkCurrentAccount(YouTubeMusicAccountRepository repository) {
    if (ref.read(youtubeMusicAccountRepositoryProvider) != repository) {
      throw StateError('La cuenta de YouTube Music cambió.');
    }
  }

  // Las escrituras de favoritos esperan a la sincronización en curso para no
  // reimportar ni volver a marcar una canción que el usuario acaba de quitar.
  Future<T> _enqueue<T>(Future<T> Function() operation) {
    final result = _pendingOperation.then((_) => operation());
    _pendingOperation = result.then<void>((_) {}, onError: (_, _) {});
    return result;
  }

  /// Suma a Favoritas los «Me gusta» de YouTube que no esten ya. Se agregan
  /// del mas antiguo al mas reciente para que queden en el orden de YouTube.
  Future<int> _addLikedToFavorites(YouTubeMusicSyncResult result) async {
    final favorites = ref.read(favoritesControllerProvider.notifier);
    var added = 0;
    for (final song in result.likedSongs.reversed) {
      if (favorites.isFavorite(song.videoId)) continue;
      await favorites.add(
        videoId: song.videoId,
        title: song.displayText,
        author: song.channelTitle,
        thumbnailUrl: song.thumbnailUrl,
      );
      added++;
    }
    return added;
  }
}
