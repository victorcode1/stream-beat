import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flow_music/features/youtube_account/data/youtube_library_store.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';

class RecognizedYouTubePlaylist {
  const RecognizedYouTubePlaylist(this._repository);

  static const title = 'Encontradas';
  final YouTubeMusicAccountRepository _repository;

  Future<SavedYouTubePlaylist?> save({
    required RecognizedSong song,
    required List<YouTubeSearchSuggestion> candidates,
    required void Function() checkAccount,
  }) async {
    if (song.fromStation ||
        song.title.trim().isEmpty ||
        song.artist.trim().isEmpty) {
      return null;
    }
    final match = candidates
        .where((candidate) => _matches(song, candidate))
        .firstOrNull;
    if (match == null) return null;

    checkAccount();
    final playlists = await _repository.fetchPlaylists();
    checkAccount();
    final existing = playlists
        .where((playlist) => playlist.title.trim() == title)
        .firstOrNull;
    final playlist =
        existing ??
        YouTubeMusicPlaylist(
          id: await _repository.createPlaylist(
            title,
            'Canciones reconocidas con Shazam en StreamBeat Music.',
          ),
          title: title,
          subtitle: '',
          thumbnailUrl: match.thumbnailUrl,
        );

    checkAccount();
    final tracks = existing == null
        ? const <YouTubeSearchSuggestion>[]
        : await _repository.fetchPlaylistTracks(playlist.id);
    checkAccount();
    if (tracks.any(
      (track) => track.videoId == match.videoId || _matches(song, track),
    )) {
      return SavedYouTubePlaylist(playlist: playlist, tracks: tracks);
    }
    await _repository.addToPlaylist(playlist.id, [match.videoId]);
    checkAccount();
    return SavedYouTubePlaylist(playlist: playlist, tracks: [...tracks, match]);
  }

  static bool _matches(RecognizedSong song, YouTubeSearchSuggestion candidate) {
    if (candidate.videoId.trim().isEmpty) return false;
    final artist = _key(song.artist);
    final channel = _key(
      candidate.channelTitle,
    ).replaceFirst(RegExp(r' topic$'), '');
    if (artist.isEmpty || channel != artist) return false;

    final title = _key(song.title);
    final videoTitle = _key(candidate.displayText).replaceFirst(
      RegExp(r' (official (music video|video|audio)|video oficial)$'),
      '',
    );
    return title.isNotEmpty &&
        (videoTitle == title || videoTitle == '$artist $title');
  }

  static String _key(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[\p{P}\p{Z}\s]+', unicode: true), ' ')
      .trim();
}
