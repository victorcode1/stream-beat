import 'dart:async';

import 'package:flow_music/core/audio/now_playing_provider.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/autoplay_queue_controller.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/song/presentation/controllers/artist_playback_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/song/presentation/utils/open_song_view.dart';
import 'package:flow_music/features/song/presentation/widgets/artist_song_tile.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Cancion de una lista de YouTube Music (album, artista, historial…).
///
/// Tocarla deja la lista entera como cola cerrada y abre la vista de la
/// cancion; la que ya suena sigue por donde iba. El boton redondo de la
/// activa la pausa o reanuda sin abrirla.
class YouTubeMusicSongTile extends ConsumerWidget {
  const YouTubeMusicSongTile({
    super.key,
    required this.songs,
    required this.index,
    this.onLongPress,
    this.onOpened,
    this.playInPlace = false,
    this.continuation,
  });

  final List<YouTubeSearchSuggestion> songs;
  final int index;
  final VoidCallback? onLongPress;

  /// Se llama al elegir otra cancion (p. ej. para cerrar una hoja).
  final VoidCallback? onOpened;

  /// Reproduce sin abrir la vista de la cancion: desde una hoja que se abre
  /// encima de esa vista.
  final bool playInPlace;

  /// Canciones que siguen a [songs] en la cola y aun no se ven aqui.
  final CollectionContinuation? continuation;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final song = songs[index];
    final isCurrent = ref.watch(
      songController.select(
        (controller) => controller.currentVideoId == song.videoId,
      ),
    );
    final isPlaying =
        isCurrent && (ref.watch(nowPlayingIsPlayingProvider).value ?? false);
    final playback = ref.read(artistPlaybackControllerProvider);

    void play() {
      unawaited(
        playback.play(
          songs,
          index,
          isPlaying: isPlaying,
          continuation: continuation,
        ),
      );
      if (!isCurrent) onOpened?.call();
    }

    void open() {
      playback.queue(songs, index, continuation: continuation);
      unawaited(openSongView(context, song));
    }

    return ArtistSongTile(
      song: song,
      isCurrent: isCurrent,
      isPlaying: isPlaying,
      onLongPress: onLongPress,
      onTap: playInPlace ? play : open,
      onPlayPressed: playInPlace || isCurrent ? play : open,
    );
  }
}

/// Lista de [songs] con [YouTubeMusicSongTile], como sliver.
class YouTubeMusicSongSliver extends StatelessWidget {
  const YouTubeMusicSongSliver({
    super.key,
    required this.songs,
    this.padding = const EdgeInsets.symmetric(horizontal: 16),
    this.continuation,
  });

  final List<YouTubeSearchSuggestion> songs;
  final EdgeInsets padding;
  final CollectionContinuation? continuation;

  @override
  Widget build(BuildContext context) {
    return SliverPadding(
      padding: padding,
      sliver: SliverList.separated(
        itemCount: songs.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) => YouTubeMusicSongTile(
          songs: songs,
          index: index,
          continuation: continuation,
        ),
      ),
    );
  }
}

/// Error de carga con boton de reintentar.
class YouTubeMusicLoadError extends StatelessWidget {
  const YouTubeMusicLoadError({
    super.key,
    required this.message,
    required this.retryLabel,
    required this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.tonal(onPressed: onRetry, child: Text(retryLabel)),
          ],
        ),
      ),
    );
  }
}
