import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flow_music/features/youtube_account/data/recognized_youtube_playlist.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flutter_test/flutter_test.dart';

const _song = RecognizedSong(title: 'Tusa', artist: 'Karol G');
const _official = YouTubeSearchSuggestion(
  videoId: 'official',
  displayText: 'Tusa',
  channelTitle: 'Karol G – Topic',
  thumbnailUrl: '',
);
const _cover = YouTubeSearchSuggestion(
  videoId: 'cover',
  displayText: 'Tusa',
  channelTitle: 'Another singer',
  thumbnailUrl: '',
);
const _live = YouTubeSearchSuggestion(
  videoId: 'live',
  displayText: 'Tusa (Live)',
  channelTitle: 'Karol G',
  thumbnailUrl: '',
);

void main() {
  test('creates Encontradas with the matching artist and recording', () async {
    final repository = _MemoryRepository();
    final sync = RecognizedYouTubePlaylist(repository);

    final saved = await sync.save(
      song: _song,
      candidates: [_cover, _live, _official],
      checkAccount: () {},
    );

    expect(repository.creates, 1);
    expect(repository.added, ['official']);
    expect(saved?.playlist.title, 'Encontradas');
    expect(saved?.tracks, [_official]);
  });

  test('reuses the remote playlist and skips a duplicate song', () async {
    final repository = _MemoryRepository();
    final sync = RecognizedYouTubePlaylist(repository);
    await sync.save(song: _song, candidates: [_official], checkAccount: () {});

    final saved = await sync.save(
      song: _song,
      candidates: [_official],
      checkAccount: () {},
    );

    expect(repository.creates, 1);
    expect(repository.added, ['official']);
    expect(saved?.tracks, [_official]);
  });

  test('keeps ambiguous results and station metadata out of YouTube', () async {
    final repository = _MemoryRepository();
    final sync = RecognizedYouTubePlaylist(repository);
    expect(
      await sync.save(
        song: _song,
        candidates: [_cover, _live],
        checkAccount: () {},
      ),
      isNull,
    );
    expect(
      await sync.save(
        song: const RecognizedSong(
          title: 'Tusa',
          artist: 'Karol G',
          fromStation: true,
        ),
        candidates: [_official],
        checkAccount: () {},
      ),
      isNull,
    );
    expect(repository.fetches, 0);
  });

  test('never starts an upload after the account changes', () async {
    final repository = _MemoryRepository();
    await expectLater(
      RecognizedYouTubePlaylist(repository).save(
        song: _song,
        candidates: [_official],
        checkAccount: () {
          if (repository.fetches > 0) throw StateError('Account changed');
        },
      ),
      throwsStateError,
    );
    expect(repository.creates, 0);
    expect(repository.added, isEmpty);
  });
}

class _MemoryRepository implements YouTubeMusicAccountRepository {
  YouTubeMusicPlaylist? _playlist;
  final added = <String>[];
  var creates = 0;
  var fetches = 0;

  @override
  Future<List<YouTubeMusicPlaylist>> fetchPlaylists() async {
    fetches++;
    return [?_playlist];
  }

  @override
  Future<String> createPlaylist(String title, String description) async {
    creates++;
    _playlist = YouTubeMusicPlaylist(
      id: 'found-music',
      title: title,
      subtitle: '',
      thumbnailUrl: '',
    );
    return _playlist!.id;
  }

  @override
  Future<List<YouTubeSearchSuggestion>> fetchPlaylistTracks(String id) async {
    expect(id, _playlist?.id);
    return added.contains(_official.videoId) ? [_official] : [];
  }

  @override
  Future<void> addToPlaylist(String playlistId, List<String> videoIds) async {
    expect(playlistId, _playlist?.id);
    added.addAll(videoIds);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
