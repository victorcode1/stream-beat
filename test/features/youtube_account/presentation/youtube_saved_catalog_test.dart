import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/core/connectivity/internet_status_provider.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart';
import 'package:flow_music/features/youtube_account/data/youtube_library_store.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_json.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_cookie.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_catalog_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _cookieA = 'SAPISID=secreto-a; SID=1';
const _cookieB = 'SAPISID=secreto-b; SID=2';

const _song = YouTubeSearchSuggestion(
  videoId: 'v1',
  displayText: 'Despechá',
  channelTitle: 'Rosalía',
  thumbnailUrl: 'https://i.ytimg.com/vi/v1/hqdefault.jpg',
);

const _card = YouTubeMusicAlbumCard(
  browseId: 'MPREb1',
  title: 'Motomami',
  subtitle: 'Álbum • 2022',
  thumbnailUrl: 'https://lh3.googleusercontent.com/a=w226',
  playlistId: 'OLAK1',
);

const _similar = YouTubeMusicArtist(
  id: 'UC2',
  name: 'Karol G',
  subtitle: '10 M',
  thumbnailUrl: '',
);

YouTubeMusicArtistPage _artist({String name = 'Rosalía', bool? subscribed}) =>
    YouTubeMusicArtistPage(
      id: 'UC1',
      name: name,
      description: 'Bio',
      thumbnailUrl: '',
      subscriberText: '5 M',
      topSongs: const [_song],
      songsPlaylistId: 'OLAKtop',
      albumShelves: const [
        YouTubeMusicAlbumShelf(
          title: 'Álbumes',
          albums: [_card],
          moreBrowseId: 'more',
          moreParams: 'params',
        ),
      ],
      similarArtists: const [_similar],
      subscriptionChannelId: 'UC1b',
      subscribed: subscribed,
    );

const _album = YouTubeMusicAlbum(
  browseId: 'MPREb1',
  title: 'Motomami',
  artist: 'Rosalía',
  artistId: 'UC1',
  subtitle: 'Álbum • 2022',
  thumbnailUrl: '',
  tracks: [_song],
  playlistId: 'OLAK1',
  saved: false,
);

List<YouTubeMusicHomeShelf> _home(String title) => [
  YouTubeMusicHomeShelf(
    title: title,
    items: const [
      YouTubeMusicHomeItem.song(_song),
      YouTubeMusicHomeItem.playlist(
        YouTubeMusicPlaylist(
          id: 'RD1',
          title: 'Mix',
          subtitle: 'Tuyo',
          thumbnailUrl: '',
        ),
      ),
    ],
  ),
];

class _Catalog extends YouTubeMusicCatalogRepository {
  Future<YouTubeMusicArtistPage> Function()? onArtist;
  Future<YouTubeMusicAlbum> Function()? onAlbum;

  @override
  Future<YouTubeMusicArtistPage> fetchArtist(String channelId) => onArtist!();

  @override
  Future<YouTubeMusicAlbum> fetchAlbum(String browseId) => onAlbum!();
}

class _Account extends YouTubeMusicAccountRepository {
  _Account(super.cookie, this.onHome);

  final Future<List<YouTubeMusicHomeShelf>> Function() onHome;

  @override
  Future<List<YouTubeMusicHomeShelf>> fetchHome() => onHome();
}

void main() {
  late Directory directory;
  late _Catalog catalog;
  late List<Completer<List<YouTubeMusicHomeShelf>>> homeRequests;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('saved_catalog_test_');
    Hive.init(directory.path);
    await Hive.openBox<dynamic>(settingsBoxName);
    await Hive.openBox<dynamic>(youtubeLibraryBoxName);
    catalog = _Catalog();
    homeRequests = [];
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  Future<ProviderContainer> start() async {
    final container = ProviderContainer(
      overrides: [
        youtubeMusicCatalogProvider.overrideWithValue(catalog),
        internetStatusProvider.overrideWith((ref) => const Stream.empty()),
        youtubeMusicAccountRepositoryProvider.overrideWith((ref) {
          final cookie = ref.watch(youtubeMusicAccountControllerProvider);
          if (cookie == null) return null;
          return _Account(cookie, () {
            final request = Completer<List<YouTubeMusicHomeShelf>>();
            homeRequests.add(request);
            return request.future;
          });
        }),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    await container.read(jsonCacheProvider).open();
    return container;
  }

  Future<void> connect(ProviderContainer container, String cookie) =>
      http.runWithClient(
        () => container
            .read(youtubeMusicAccountControllerProvider.notifier)
            .connect(cookie),
        () => MockClient((_) async => http.Response('{}', 200)),
      );

  Future<void> disconnect(ProviderContainer container) => container
      .read(youtubeMusicAccountControllerProvider.notifier)
      .disconnect();

  List<String> titles(ProviderContainer container) => [
    for (final shelf in container.read(youtubeMusicHomeProvider).value ?? [])
      shelf.title,
  ];

  test('guardar y leer conserva todos los datos', () {
    void check<T>(
      T value,
      Object? Function(T) write,
      T Function(Object?) read,
    ) {
      final json = jsonEncode(write(value));
      expect(jsonEncode(write(read(jsonDecode(json)))), json);
    }

    check(_artist(subscribed: true), artistPageToJson, artistPageFromJson);
    check(_album, albumToJson, albumFromJson);
    check(_home('Para ti'), homeShelvesToJson, homeShelvesFromJson);
    final artist = artistPageFromJson(
      jsonDecode(jsonEncode(artistPageToJson(_artist(subscribed: true)))),
    );
    expect(artist.subscribed, isTrue);
    expect(artist.topSongs.single.displayText, 'Despechá');
    expect(artist.albumShelves.single.moreParams, 'params');
    expect(artist.similarArtists.single.name, 'Karol G');
  });

  test('artista y album visitados salen al instante y se renuevan', () async {
    catalog
      ..onArtist = (() async => _artist())
      ..onAlbum = (() async => _album);
    final artist = youtubeMusicArtistProvider('UC1');
    final album = youtubeMusicAlbumProvider('MPREb1');
    final container = await start();
    final visits = [
      container.listen(artist, (_, _) {}),
      container.listen(album, (_, _) {}),
    ];
    await container.read(artist.future);
    await container.read(album.future);
    for (final visit in visits) {
      visit.close();
    }
    await pumpEventQueue();

    final renewal = Completer<YouTubeMusicArtistPage>();
    catalog
      ..onArtist = (() => renewal.future)
      ..onAlbum = (() async => throw const SocketException('sin red'));
    final states = <AsyncValue<YouTubeMusicArtistPage>>[];
    container
      ..listen(artist, (_, next) => states.add(next), fireImmediately: true)
      ..listen(album, (_, _) {});
    expect(states.single.requireValue.name, 'Rosalía');

    renewal.complete(_artist(name: 'ROSALÍA'));
    await pumpEventQueue();
    expect(states.last.requireValue.name, 'ROSALÍA');
    expect(states.every((state) => state.hasValue), isTrue);
    expect(container.read(album).requireValue.title, 'Motomami');
    expect(container.read(album).hasError, isFalse);
  });

  test('el Inicio de la cuenta sale de lo guardado al reabrir', () async {
    var container = await start();
    await connect(container, _cookieA);
    container.listen(youtubeMusicHomeProvider, (_, _) {});
    homeRequests.single.complete(_home('A'));
    await pumpEventQueue();
    expect(titles(container), ['A']);
    container.dispose();
    await Hive.box<dynamic>(jsonCacheBoxName).close();

    container = await start();
    container.listen(youtubeMusicHomeProvider, (_, _) {});
    expect(titles(container), ['A']);
    homeRequests.last.completeError(const YouTubeMusicSessionExpired());
    await pumpEventQueue();
    expect(titles(container), ['A']);
  });

  test(
    'cerrar sesion borra lo de la cuenta y anula lo que estaba en curso',
    () async {
      final container = await start();
      await connect(container, _cookieA);
      container.listen(youtubeMusicHomeProvider, (_, _) {});
      homeRequests.single.complete(_home('A'));
      await pumpEventQueue();
      container.invalidate(youtubeMusicHomeProvider);
      await pumpEventQueue();
      expect(homeRequests, hasLength(2));
      final cache = container.read(jsonCacheProvider);
      expect(await cache.sizeInBytes(), greaterThan(0));

      await disconnect(container);
      homeRequests.last.complete(_home('tarde'));
      await pumpEventQueue();

      expect(titles(container), isEmpty);
      expect(await cache.sizeInBytes(), 0);
    },
  );

  test('otra cuenta nunca ve lo de la anterior', () async {
    final container = await start();
    await connect(container, _cookieA);
    container.listen(youtubeMusicHomeProvider, (_, _) {});
    homeRequests.single.complete(_home('A'));
    await pumpEventQueue();
    container.invalidate(youtubeMusicHomeProvider);
    await pumpEventQueue();

    // Cambio directo, sin cerrar sesion antes.
    await connect(container, _cookieB);
    await pumpEventQueue();
    expect(titles(container), isEmpty);
    homeRequests[1].complete(_home('A tarde'));
    await pumpEventQueue();
    expect(titles(container), isEmpty);

    homeRequests.last.complete(_home('B'));
    await pumpEventQueue();
    expect(titles(container), ['B']);
  });

  test('lo publico y lo de la cuenta van separados', () async {
    catalog.onArtist = () async => _artist(name: 'publico');
    final provider = youtubeMusicArtistProvider('UC1');
    final container = await start();
    container.listen(provider, (_, _) {});
    await container.read(provider.future);
    await pumpEventQueue();

    final signedIn = Completer<YouTubeMusicArtistPage>();
    catalog.onArtist = () => signedIn.future;
    await connect(container, _cookieA);
    await pumpEventQueue();
    expect(container.read(provider).isLoading, isTrue);
    signedIn.complete(_artist(name: 'cuenta', subscribed: false));
    await pumpEventQueue();
    expect(container.read(provider).requireValue.name, 'cuenta');

    catalog.onArtist = () => Completer<YouTubeMusicArtistPage>().future;
    await container
        .read(youtubeMusicSavedCatalogProvider)
        .setSubscribed('UC1', true);
    container.invalidate(provider);
    expect(container.read(provider).requireValue.subscribed, isTrue);

    await disconnect(container);
    await pumpEventQueue();
    expect(container.read(provider).requireValue.name, 'publico');
    expect(container.read(provider).requireValue.subscribed, isNull);
  });

  test('ni la clave ni los datos llevan la sesion', () async {
    final container = await start();
    await connect(container, _cookieA);
    container.listen(youtubeMusicHomeProvider, (_, _) {});
    homeRequests.single.complete(_home('A'));
    await pumpEventQueue();

    final box = Hive.box<dynamic>(jsonCacheBoxName);
    final content = box.toMap().toString();
    final cookie = YouTubeMusicCookie.tryParse(_cookieA)!;
    expect(box.isNotEmpty, isTrue);
    expect(content, isNot(contains('secreto')));
    expect(content, isNot(contains('SAPISID')));
    expect(content, isNot(contains(cookie.header)));
  });
}
