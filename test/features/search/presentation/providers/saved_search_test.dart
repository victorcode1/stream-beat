import 'dart:async';
import 'dart:io';

import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/core/connectivity/internet_status_provider.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/search/data/search_history_repository.dart';
import 'package:flow_music/features/search/presentation/controllers/search_history_controller.dart';
import 'package:flow_music/features/search/presentation/providers/list_quick_search_data.dart';
import 'package:flow_music/features/search/presentation/providers/list_search_result.dart';
import 'package:flow_music/features/search/presentation/providers/saved_search.dart';
import 'package:flow_music/features/settings/presentation/controllers/default_playback_mode_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_repository.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_catalog_providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef _Songs = List<YouTubeSearchSuggestion>;

YouTubeSearchSuggestion _song(String id) => YouTubeSearchSuggestion(
  videoId: id,
  displayText: 'Song $id',
  channelTitle: 'Artist',
  thumbnailUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
  duration: const Duration(seconds: 200),
);

class _AudioMode extends DefaultPlaybackModeController {
  @override
  PlaybackMode build() => PlaybackMode.audio;
}

class _Catalog extends YouTubeMusicCatalogRepository {
  Future<YouTubeMusicSearchResults> Function()? onSearch;

  @override
  Future<YouTubeMusicSearchResults> search(
    String query,
    YouTubeMusicSearchFilter filter,
  ) => onSearch!();
}

class _Request {
  _Request(this.query, this.onPartial);

  final String query;
  final void Function()? onPartial;
  final result = Completer<_Songs>();
}

void main() {
  late Directory directory;
  late List<_Request> requests;
  late _Catalog catalog;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('saved_search_test_');
    Hive.init(directory.path);
    await Hive.openBox<dynamic>(searchHistoryBoxName);
    requests = [];
    catalog = _Catalog();
  });

  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  /// Cada contenedor es un arranque de la app con el mismo disco.
  ProviderContainer start() {
    final container = ProviderContainer(
      overrides: [
        defaultPlaybackModeControllerProvider.overrideWith(_AudioMode.new),
        youtubeSessionHeadersProvider.overrideWithValue(null),
        youtubeMusicCatalogProvider.overrideWithValue(catalog),
        internetStatusProvider.overrideWith((ref) => const Stream.empty()),
        songSearchProvider.overrideWithValue((
          query, {
          required includeMusic,
          session,
          onPartial,
        }) {
          final request = _Request(query, onPartial);
          requests.add(request);
          return request.result.future;
        }),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    return container;
  }

  List<String> ids(AsyncValue<_Songs> state) => [
    for (final song in state.value ?? const []) song.videoId,
  ];

  /// Busca [query], recibe [results] y cierra la app.
  Future<void> searchBefore(String query, _Songs results) async {
    final container = start();
    await container
        .read(searchHistoryControllerProvider.notifier)
        .record(query);
    container.listen(searchDataReqProvider(search: query), (_, _) {});
    await pumpEventQueue();
    requests.single.result.complete(results);
    await pumpEventQueue();
    container.dispose();
    requests.clear();
    await Hive.box<dynamic>(jsonCacheBoxName).close();
  }

  Future<ProviderContainer> restart() async {
    final container = start();
    await container.read(jsonCacheProvider).open();
    return container;
  }

  test('repetir una busqueda muestra lo guardado y lo renueva', () async {
    await searchBefore('Bad Bunny', [_song('a')]);
    final container = await restart();
    final provider = searchDataReqProvider(search: ' bad  bunny ');
    final states = <AsyncValue<_Songs>>[];
    container.listen(
      provider,
      (_, next) => states.add(next),
      fireImmediately: true,
    );

    final saved = states.single.requireValue.single;
    expect(saved.videoId, 'a');
    expect(saved.displayText, 'Song a');
    expect(saved.duration, const Duration(seconds: 200));

    requests.single.result.complete([_song('b')]);
    await pumpEventQueue();
    expect(ids(states.last), ['b']);
    expect(states.every((state) => state.hasValue), isTrue);
  });

  test('la vista de escritorio usa los mismos resultados', () async {
    await searchBefore('Rosalía', [_song('a')]);
    final container = await restart();
    final provider = searchResultDataProvider('Rosalía');
    container.listen(provider, (_, _) {});
    expect(ids(container.read(provider)), ['a']);
  });

  test('sin red o con media respuesta conserva lo guardado', () async {
    await searchBefore('Rosalía', [_song('a'), _song('b')]);
    final provider = searchDataReqProvider(search: 'Rosalía');

    var container = await restart();
    container.listen(provider, (_, _) {});
    requests.single.result.completeError(Exception('sin red'));
    await pumpEventQueue();
    expect(ids(container.read(provider)), ['a', 'b']);
    container.dispose();
    requests.clear();

    container = await restart();
    container.listen(provider, (_, _) {});
    requests.single.onPartial!();
    requests.single.result.complete([_song('c')]);
    await pumpEventQueue();
    expect(ids(container.read(provider)), ['a', 'b']);
  });

  test('una respuesta tardia no pisa la busqueda actual', () async {
    final container = await restart();
    final first = container.listen(
      searchDataReqProvider(search: 'uno'),
      (_, _) {},
    );
    first.close();
    final current = searchDataReqProvider(search: 'dos');
    container.listen(current, (_, _) {});
    requests[1].result.complete([_song('dos')]);
    await pumpEventQueue();

    requests[0].result.complete([_song('uno')]);
    await pumpEventQueue();

    expect(requests.map((request) => request.query), ['uno', 'dos']);
    expect(ids(container.read(current)), ['dos']);
  });

  test('borrar una busqueda borra solo sus resultados', () async {
    await searchBefore('Rosalía', [_song('a')]);
    await searchBefore('Karol G', [_song('b')]);
    final container = await restart();
    await container
        .read(searchHistoryControllerProvider.notifier)
        .remove('rosalía');

    final removed = searchDataReqProvider(search: 'Rosalía');
    final kept = searchDataReqProvider(search: 'Karol G');
    container
      ..listen(removed, (_, _) {})
      ..listen(kept, (_, _) {});
    expect(container.read(removed).isLoading, isTrue);
    expect(ids(container.read(kept)), ['b']);
  });

  test('borrar el historial anula tambien la busqueda en curso', () async {
    await searchBefore('Rosalía', [_song('a')]);
    final container = await restart();
    final provider = searchDataReqProvider(search: 'Rosalía');
    container.listen(provider, (_, _) {});

    await container.read(searchHistoryControllerProvider.notifier).clear();
    requests.single.result.complete([_song('b')]);
    await pumpEventQueue();

    expect(await container.read(jsonCacheProvider).sizeInBytes(), 0);
    expect(
      Hive.box<dynamic>(
        jsonCacheBoxName,
      ).keys.where((key) => '$key'.startsWith('e:')),
      isEmpty,
    );
  });

  test('lo que no esta en el historial no llega a disco', () async {
    final container = await restart();
    final cache = container.read(jsonCacheProvider);
    final typing = searchDataReqProvider(search: 'rosal');
    final open = container.listen(typing, (_, _) {});
    requests.single.result.complete([_song('a')]);
    await pumpEventQueue();
    expect(await cache.sizeInBytes(), 0);

    // Al volver en la misma sesion se ve al instante.
    open.close();
    await pumpEventQueue();
    container.listen(typing, (_, _) {});
    expect(ids(container.read(typing)), ['a']);

    // Elegir una sugerencia la registra y conserva sus resultados.
    await container
        .read(searchHistoryControllerProvider.notifier)
        .record('rosal');
    expect(await cache.sizeInBytes(), greaterThan(0));
  });

  test('lo que sale del historial por antiguo pierde sus resultados', () async {
    await searchBefore('vieja', [_song('a')]);
    final container = await restart();
    final history = container.read(searchHistoryControllerProvider.notifier);
    for (var i = 0; i < defaultSearchHistoryLimit; i++) {
      await history.record('nueva $i');
    }
    expect(await container.read(jsonCacheProvider).sizeInBytes(), 0);
  });

  test('la busqueda filtrada se guarda y se borra con el historial', () async {
    final provider = youtubeMusicFilteredSearchProvider((
      'Rosalía',
      YouTubeMusicSearchFilter.albums,
    ));
    YouTubeMusicSearchResults album(String id) => YouTubeMusicSearchResults(
      albums: [
        YouTubeMusicAlbumCard(
          browseId: id,
          title: 'Motomami',
          subtitle: 'Álbum • 2022',
          thumbnailUrl: '',
          playlistId: 'OLAK1',
        ),
      ],
    );
    catalog.onSearch = () async => album('one');
    final container = await restart();
    final history = container.read(searchHistoryControllerProvider.notifier);
    await history.record('Rosalía');
    final first = container.listen(provider, (_, _) {});
    await container.read(provider.future);
    first.close();
    await pumpEventQueue();

    final renewal = Completer<YouTubeMusicSearchResults>();
    catalog.onSearch = () => renewal.future;
    final second = container.listen(provider, (_, _) {});
    expect(
      container.read(provider).requireValue.albums.single.playlistId,
      'OLAK1',
    );
    renewal.complete(album('two'));
    await pumpEventQueue();
    expect(container.read(provider).requireValue.albums.single.browseId, 'two');
    second.close();
    await pumpEventQueue();

    await history.remove('Rosalía');
    container.listen(provider, (_, _) {});
    expect(container.read(provider).hasValue, isFalse);
  });
}
