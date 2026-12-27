import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/youtube_account/data/artist_discography.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_repository.dart';
import 'package:flutter_test/flutter_test.dart';

YouTubeSearchSuggestion _song(String id, String title, [int? seconds]) =>
    YouTubeSearchSuggestion(
      videoId: id,
      displayText: title,
      channelTitle: 'Artist',
      thumbnailUrl: '',
      duration: seconds == null ? null : Duration(seconds: seconds),
    );

YouTubeMusicAlbumCard _album(String id, String title, String subtitle) =>
    YouTubeMusicAlbumCard(
      browseId: id,
      title: title,
      subtitle: subtitle,
      thumbnailUrl: '',
    );

/// Catalogo en memoria: lo que no esta en los mapas falla.
class _FakeCatalog extends YouTubeMusicCatalogRepository {
  final playlists = <String, List<YouTubeSearchSuggestion>>{};
  final albums = <String, List<YouTubeSearchSuggestion>>{};
  final more = <String, List<YouTubeMusicAlbumCard>>{};
  final requested = <String>[];
  int active = 0;
  int mostActive = 0;

  Future<T> _answer<T>(String id, T? value) async {
    requested.add(id);
    active++;
    if (active > mostActive) mostActive = active;
    await Future<void>.delayed(Duration.zero);
    active--;
    if (value == null) throw StateError('$id failed');
    return value;
  }

  @override
  Future<List<YouTubeSearchSuggestion>> fetchPlaylistTracks(String id) =>
      _answer(id, playlists[id]);

  @override
  Future<List<YouTubeMusicAlbumCard>> fetchShelfAlbums(
    YouTubeMusicAlbumShelf shelf,
  ) async {
    final id = shelf.moreBrowseId;
    return id == null ? shelf.albums : _answer(id, more[id]);
  }

  @override
  Future<YouTubeMusicAlbum> fetchAlbum(String browseId) async {
    return YouTubeMusicAlbum(
      browseId: browseId,
      title: '',
      artist: 'Artist',
      subtitle: '',
      thumbnailUrl: '',
      tracks: await _answer(browseId, albums[browseId]),
    );
  }
}

void main() {
  late _FakeCatalog catalog;
  late ArtistDiscography discography;

  final artist = YouTubeMusicArtistPage(
    id: 'UCartist',
    name: 'Artist',
    description: '',
    thumbnailUrl: '',
    subscriberText: '',
    topSongs: [_song('top1', 'Hit (Video Oficial)', 200)],
    songsPlaylistId: 'popular',
    albumShelves: [
      YouTubeMusicAlbumShelf(
        title: 'Albums',
        albums: [_album('A1', 'First', '2020'), _album('A2', 'Second', '2018')],
      ),
      YouTubeMusicAlbumShelf(
        title: 'Singles',
        albums: [_album('S1', 'Popular', 'Single • 2021')],
        moreBrowseId: 'moreSingles',
      ),
    ],
    similarArtists: const [],
  );

  setUp(() {
    catalog = _FakeCatalog()
      ..playlists['popular'] = [
        _song('top1', 'Hit (Video Oficial)', 200),
        _song('pop1', 'Popular', 180),
      ]
      ..albums['A1'] = [
        _song('a1-hit', 'Hit', 190),
        _song('a1-remix', 'Hit (Remix)', 200),
        _song('a1-intro', 'Intro', 30),
      ]
      ..albums['A2'] = [
        _song('a2-intro', 'Intro', 150),
        _song('a2-pop', 'Popular (con Guest)', 181),
      ]
      ..albums['S1'] = [_song('s1', 'Popular', 180)]
      ..albums['S2'] = [_song('s2', 'Hidden', 170)]
      ..more['moreSingles'] = [
        _album('S1', 'Popular', 'Single • 2021'),
        _album('S2', 'Hidden', 'Single • 2016'),
      ];
    discography = ArtistDiscography(catalog);
  });

  late bool isIncomplete;
  Future<List<String>> load() async {
    final ids = <String>[];
    isIncomplete = false;
    try {
      await for (final batch in discography.songsAfterTop(artist)) {
        ids.addAll([for (final song in batch) song.videoId]);
      }
    } on IncompleteDiscography {
      isIncomplete = true;
    }
    return ids;
  }

  test('popular songs come first, then albums, without repeats', () async {
    expect(await load(), ['pop1', 'a1-remix', 'a1-intro', 'a2-intro', 's2']);
  });

  test('singles already among the popular songs are not requested', () async {
    await load();
    expect(catalog.requested, isNot(contains('S1')));
    expect(catalog.requested, contains('S2'));
  });

  test('a failed album is skipped and retried the next time', () async {
    final tracks = catalog.albums.remove('A1')!;
    expect(await load(), ['pop1', 'a2-intro', 's2']);
    expect(isIncomplete, isTrue);

    catalog.albums['A1'] = tracks;
    catalog.requested.clear();
    expect(await load(), ['pop1', 'a1-remix', 'a1-intro', 'a2-intro', 's2']);
    expect(catalog.requested, ['A1']);
    expect(isIncomplete, isFalse);
  });

  test('without the full lists it uses what the page shows', () async {
    catalog.playlists.clear();
    catalog.more.clear();
    expect(await load(), ['a1-remix', 'a1-intro', 'a2-intro', 'a2-pop']);
  });

  test('few albums are requested at once', () async {
    catalog.more['moreSingles'] = [
      for (var i = 0; i < 12; i++) _album('N$i', 'New $i', 'EP • 2021'),
    ];
    for (var i = 0; i < 12; i++) {
      catalog.albums['N$i'] = [_song('n$i', 'New $i')];
    }
    expect(await load(), hasLength(16));
    expect(catalog.mostActive, lessThanOrEqualTo(3));
  });

  test('cancelling stops the remaining requests', () async {
    final subscription = discography.songsAfterTop(artist).listen(null);
    await Future<void>.delayed(Duration.zero);
    await subscription.cancel();
    catalog.requested.clear();
    await pumpEventQueue();
    expect(catalog.requested, isEmpty);
  });
}
