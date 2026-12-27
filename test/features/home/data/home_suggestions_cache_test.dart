import 'dart:convert';
import 'dart:io';

import 'package:flow_music/features/home/data/home_suggestions_cache.dart';
import 'package:flow_music/features/home/data/home_suggestions_repository.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';

void main() {
  const result = HomeSuggestionsResult(
    countryName: 'Colombia',
    suggestions: [
      YouTubeSearchSuggestion(
        videoId: 'song-one',
        displayText: 'Song one',
        channelTitle: 'Artist one',
        thumbnailUrl: 'https://example.com/one.jpg',
        duration: Duration(minutes: 3, seconds: 20),
      ),
      YouTubeSearchSuggestion(
        videoId: 'song-two',
        displayText: 'Song two',
        channelTitle: 'Artist two',
        thumbnailUrl: '',
      ),
    ],
  );

  test('a cached batch survives the round trip to disk', () {
    final savedAt = DateTime(2026, 8, 18, 10, 30);
    final restored = decodeCachedHomeSuggestions(
      encodeCachedHomeSuggestions(result: result, savedAt: savedAt),
    );

    expect(restored, isNotNull);
    expect(restored!.savedAt, savedAt);
    expect(restored.result.countryName, 'Colombia');
    expect(restored.result.suggestions.map((song) => song.videoId), [
      'song-one',
      'song-two',
    ]);
    final first = restored.result.suggestions.first;
    expect(first.displayText, 'Song one');
    expect(first.channelTitle, 'Artist one');
    expect(first.thumbnailUrl, 'https://example.com/one.jpg');
    expect(first.duration, const Duration(minutes: 3, seconds: 20));
    expect(restored.result.suggestions.last.duration, isNull);
  });

  test('a batch older than an hour is stale, a recent one is not', () {
    final fresh = decodeCachedHomeSuggestions(
      encodeCachedHomeSuggestions(
        result: result,
        savedAt: DateTime.now().subtract(const Duration(minutes: 59)),
      ),
    );
    final old = decodeCachedHomeSuggestions(
      encodeCachedHomeSuggestions(
        result: result,
        savedAt: DateTime.now().subtract(const Duration(hours: 2)),
      ),
    );

    expect(fresh!.isStale, isFalse);
    expect(old!.isStale, isTrue);
  });

  test('anything unexpected on disk is ignored instead of shown', () {
    expect(decodeCachedHomeSuggestions(''), isNull);
    expect(decodeCachedHomeSuggestions('not json'), isNull);
    expect(decodeCachedHomeSuggestions('{"savedAt":"nope"}'), isNull);
    // Sin pistas utilizables no hay nada que pintar.
    expect(
      decodeCachedHomeSuggestions(
        '{"savedAt":"2026-08-18T10:00:00.000","suggestions":[{"videoId":""}]}',
      ),
      isNull,
    );
  });

  test('a batch from an older version still opens, without its sections', () {
    final old = decodeCachedHomeSuggestions(
      '{"savedAt":"2026-08-18T10:00:00.000",'
      '"suggestions":[{"videoId":"a","title":"A"}]}',
    );

    expect(old!.result.suggestions.single.displayText, 'A');
    expect(old.result.chart, isEmpty);
    expect(old.result.forYou, isEmpty);
  });

  test('fields of another type are ignored without throwing', () {
    const savedAt = '"savedAt":"2026-08-18T10:00:00.000"';
    for (final raw in [
      '[]',
      '{$savedAt,"suggestions":"a"}',
      '{$savedAt,"suggestions":[{"videoId":"a","title":"A","artist":1}]}',
      '{$savedAt,"countryName":7,"suggestions":[{"videoId":"a","title":"A"}]}',
    ]) {
      expect(decodeCachedHomeSuggestions(raw), isNull, reason: raw);
    }
  });

  test('a batch saved in the future is stale', () {
    final future = CachedHomeSuggestions(
      result: result,
      savedAt: DateTime.now().add(const Duration(days: 1)),
    );
    expect(future.isStale, isTrue);
  });

  test('only the song details are saved, never an audio link', () {
    final json =
        jsonDecode(
              encodeCachedHomeSuggestions(
                result: result,
                savedAt: DateTime(2026),
              ),
            )
            as Map<String, dynamic>;
    final song = (json['suggestions'] as List).first as Map<String, dynamic>;

    expect(song.keys, {
      'videoId',
      'title',
      'artist',
      'thumbnailUrl',
      'durationMs',
    });
  });

  group('on disk', () {
    late Directory directory;

    setUp(() async {
      directory = await Directory.systemTemp.createTemp('home_cache_test');
      Hive.init(directory.path);
    });
    tearDown(() async {
      await Hive.close();
      await directory.delete(recursive: true);
    });

    test('a box that cannot be opened is recreated, others are kept', () async {
      final favorites = await Hive.openBox<dynamic>('favorites');
      await favorites.put('song', 'kept');
      Hive.registerAdapter(_UnknownAdapter());
      final damaged = await Hive.openBox<dynamic>(homeSuggestionsCacheBoxName);
      await damaged.put('latest', _Unknown());
      await Hive.close();
      Hive.resetAdapters();
      await expectLater(
        Hive.openBox<dynamic>(homeSuggestionsCacheBoxName),
        throwsA(isA<HiveError>()),
      );

      await openHomeSuggestionsCache();

      const cache = HomeSuggestionsCache();
      expect(cache.read(), isNull);
      await cache.write(result);
      expect(cache.read()!.result.suggestions, hasLength(2));
      final kept = await Hive.openBox<dynamic>('favorites');
      expect(kept.get('song'), 'kept');
    });

    test('the app goes on without the cache if it cannot be opened', () async {
      // Una carpeta en el sitio del archivo: ni se abre ni se puede recrear.
      await Directory(
        '${directory.path}/$homeSuggestionsCacheBoxName.hive',
      ).create();

      await openHomeSuggestionsCache();

      expect(const HomeSuggestionsCache().read(), isNull);
      await const HomeSuggestionsCache().write(result);
    });
  });
}

/// Dato escrito por una version que esta ya no conoce.
class _Unknown {}

class _UnknownAdapter extends TypeAdapter<_Unknown> {
  @override
  final int typeId = 42;

  @override
  _Unknown read(BinaryReader reader) => _Unknown();

  @override
  void write(BinaryWriter writer, _Unknown obj) {}
}
