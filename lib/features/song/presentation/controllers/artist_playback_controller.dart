import 'dart:math';

import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/autoplay_queue_controller.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final artistPlaybackControllerProvider = Provider(ArtistPlaybackController.new);

/// Reproduce la lista visible del artista con la misma cola cerrada de
/// favoritos. Con una continuacion, la cola sigue despues con sus canciones.
class ArtistPlaybackController {
  ArtistPlaybackController(this.ref);

  final Ref ref;

  Future<void> play(
    List<YouTubeSearchSuggestion> songs,
    int index, {
    required bool isPlaying,
    CollectionContinuation? continuation,
  }) async {
    if (index < 0 || index >= songs.length) return;
    final song = songs[index];
    if (song.videoId.isEmpty) return;
    final controller = ref.read(songController);
    final isCurrent = controller.currentVideoId == song.videoId;
    _enqueue(songs, index, continuation, keepIfSame: isCurrent);
    if (isCurrent) {
      if (controller.isLoading) return;
      await (isPlaying
          ? flowAudioHandler.pause()
          : controller.resumePlayback(knownDuration: song.duration));
      return;
    }

    controller.preloadMetadata(
      videoId: song.videoId,
      title: song.displayText,
      author: song.channelTitle,
      thumbnailUrl: song.thumbnailUrl,
    );
    await controller.autoPlay(id: song.videoId, knownDuration: song.duration);
  }

  /// Activa el modo aleatorio y empieza por una cancion cualquiera de [songs].
  Future<void> playShuffled(
    List<YouTubeSearchSuggestion> songs, {
    CollectionContinuation? continuation,
  }) async {
    if (songs.isEmpty) return;
    ref.read(autoplayQueueControllerProvider.notifier)
      ..clear()
      ..shuffleNextQueue();
    await play(
      songs,
      Random().nextInt(songs.length),
      isPlaying: false,
      continuation: continuation,
    );
  }

  /// Con [keepIfSame] respeta la cola si ya salio de esta misma lista:
  /// rehacerla perderia su orden aleatorio y lo que ya crecio.
  void _enqueue(
    List<YouTubeSearchSuggestion> songs,
    int index,
    CollectionContinuation? continuation, {
    required bool keepIfSame,
  }) {
    final queue = ref.read(autoplayQueueControllerProvider.notifier);
    if (keepIfSame &&
        queue.isCollectionOf(songs, continuationId: continuation?.id)) {
      return;
    }
    queue.enqueue(songs, index, collection: true);
    if (continuation != null) queue.continueCollection(continuation);
  }

  /// Deja la lista en cola centrada en [index] y precarga sus datos, sin
  /// arrancar el audio: lo arranca la vista de la cancion al abrirse. Si ya es
  /// la activa, no toca su reproduccion.
  void queue(
    List<YouTubeSearchSuggestion> songs,
    int index, {
    CollectionContinuation? continuation,
  }) {
    if (index < 0 || index >= songs.length) return;
    final song = songs[index];
    if (song.videoId.isEmpty) return;
    final controller = ref.read(songController);
    final isCurrent = controller.currentVideoId == song.videoId;
    _enqueue(songs, index, continuation, keepIfSame: isCurrent);
    if (isCurrent) return;
    controller.preloadMetadata(
      videoId: song.videoId,
      title: song.displayText,
      author: song.channelTitle,
      thumbnailUrl: song.thumbnailUrl,
    );
  }
}
