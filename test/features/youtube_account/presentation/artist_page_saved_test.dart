import 'dart:async';
import 'dart:convert';

import 'package:flow_music/core/audio/now_playing_provider.dart';
import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_json.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_saved_catalog.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_catalog_providers.dart';
import 'package:flow_music/features/youtube_account/presentation/pages/youtube_music_artist_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Catalog extends YouTubeMusicCatalogRepository {
  final request = Completer<YouTubeMusicArtistPage>();

  @override
  Future<YouTubeMusicArtistPage> fetchArtist(String channelId) =>
      request.future;
}

YouTubeMusicArtistPage _artist(String subscribers) => YouTubeMusicArtistPage(
  id: 'UC1',
  name: 'Rosalía',
  description: List.filled(400, 'Biografía').join(' '),
  thumbnailUrl: '',
  subscriberText: subscribers,
  topSongs: const <YouTubeSearchSuggestion>[],
  albumShelves: const [
    YouTubeMusicAlbumShelf(
      title: 'Álbumes',
      albums: [
        YouTubeMusicAlbumCard(
          browseId: 'MPREb1',
          title: 'Motomami',
          subtitle: '2022',
          thumbnailUrl: '',
        ),
      ],
    ),
  ],
  similarArtists: const [],
);

void main() {
  testWidgets('el artista guardado sale sin carga y no salta al renovar', (
    tester,
  ) async {
    // Sin iniciar Hive la cache funciona solo en memoria.
    final cache = JsonCache();
    await cache.open();
    final catalog = _Catalog();
    final saved = YouTubeMusicSavedCatalog(cache, isSignedIn: false);
    final source = saved.artist('UC1', () => catalog.fetchArtist('UC1'));
    await cache.write(
      cache.begin(source.key),
      jsonEncode(artistPageToJson(_artist('5 M'))),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          jsonCacheProvider.overrideWithValue(cache),
          youtubeSessionHeadersProvider.overrideWithValue(null),
          youtubeMusicAccountRepositoryProvider.overrideWithValue(null),
          youtubeMusicCatalogProvider.overrideWithValue(catalog),
          nowPlayingIdProvider.overrideWith((ref) => const Stream.empty()),
        ],
        child: const MaterialApp(
          home: YouTubeMusicArtistScreen(name: 'Rosalía', channelId: 'UC1'),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('5 M'), findsOneWidget);

    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    scroll.position.jumpTo(150);
    await tester.pump();
    catalog.request.complete(_artist('6 M'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pump();

    expect(find.text('6 M'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(scroll.mounted, isTrue);
    expect(scroll.position.pixels, 150);
  });
}
