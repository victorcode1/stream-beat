import 'dart:io';

import 'package:flow_music/core/audio/recent_audio_io.dart';
import 'package:flutter_test/flutter_test.dart';

String _id(int number) => 'song${'$number'.padLeft(7, '0')}';

void main() {
  late Directory base;
  late Directory folder;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('recent_audio_test');
    folder = Directory('${base.path}/recent_audio');
  });
  tearDown(() => base.delete(recursive: true));

  /// Cada llamada equivale a abrir la app otra vez.
  RecentAudioStore open({
    int maxSongs = 50,
    int maxBytes = 1000,
    int maxSongBytes = 500,
  }) => RecentAudioStore(
    baseDirectory: () async => base,
    maxSongs: maxSongs,
    maxBytes: maxBytes,
    maxSongBytes: maxSongBytes,
    downloadChunkBytes: 4,
  );

  /// [seconds] decide la calidad: 100 bytes en 5 ms son 160 kbps.
  RecentAudioCapture? capture(
    RecentAudioStore store,
    String id, {
    int length = 100,
    String seconds = '0.005',
    String itag = '140',
  }) => store.openCapture(
    videoId: id,
    uri: Uri.parse('https://x.googlevideo.com/v?itag=$itag&dur=$seconds'),
    contentLength: length,
    extension: 'm4a',
  );

  Future<void> listen(RecentAudioStore store, String id) =>
      store.keepListened(id, canDownload: () async => false);

  Future<void> keep(
    RecentAudioStore store,
    String id, {
    int length = 100,
    String seconds = '0.005',
  }) async {
    await capture(
      store,
      id,
      length: length,
      seconds: seconds,
    )!.write(0, List.filled(length, 7));
    await listen(store, id);
  }

  List<String> files() => folder.existsSync()
      ? [for (final file in folder.listSync()) file.uri.pathSegments.last]
      : [];

  test('a listened song is still there after reopening the app', () async {
    await keep(open(), _id(1));

    final saved = await open().find(_id(1));
    expect(saved!.fullQuality, isTrue);
    expect(saved.duration, const Duration(milliseconds: 5));
    expect(await File(saved.filePath).length(), 100);
  });

  test('a skipped or incomplete song is not kept', () async {
    final store = open();
    await capture(store, _id(1))!.write(0, List.filled(100, 1));
    await capture(store, _id(2))!.write(0, List.filled(60, 1));
    await listen(store, _id(2));

    expect(await store.find(_id(1)), isNull);
    expect(await store.find(_id(2)), isNull);
    // Al abrir otra vez no queda rastro de las copias a medias.
    expect((await open().usage()).count, 0);
    expect(files(), isEmpty);
  });

  test('is kept when it finishes loading after being listened', () async {
    final store = open();
    final first = capture(store, _id(1))!;
    await first.write(50, List.filled(50, 2));
    await listen(store, _id(1));
    // Tras un corte se pide un enlace nuevo del mismo archivo.
    final second = capture(store, _id(1))!;
    expect(second, same(first));
    await second.write(0, List.filled(60, 1));

    final saved = await store.find(_id(1));
    final bytes = await File(saved!.filePath).readAsBytes();
    expect(bytes, hasLength(100));
    expect(bytes.first, 1);
    expect(bytes.last, 2);
  });

  test('another version of the file starts from scratch', () async {
    final store = open();
    await capture(store, _id(1))!.write(0, List.filled(50, 1));
    await listen(store, _id(1));
    await capture(store, _id(1), itag: '251')!.write(50, List.filled(50, 2));

    expect(await store.find(_id(1)), isNull);
  });

  test('drops the least recently used beyond the limits', () async {
    final store = open(maxSongs: 2);
    for (final number in [1, 2]) {
      await keep(store, _id(number));
      final saved = await store.find(_id(number));
      await File(
        saved!.filePath,
      ).setLastModified(DateTime.now().subtract(Duration(hours: 9 - number)));
    }
    await store.find(_id(1));
    await keep(store, _id(3));

    expect(await store.find(_id(2)), isNull);
    expect(await store.find(_id(1)), isNotNull);
    expect(await store.find(_id(3)), isNotNull);

    final small = open(maxBytes: 150);
    await keep(small, _id(4));
    expect(await small.usage(), (count: 1, bytes: 100));
    expect(await small.find(_id(4)), isNotNull);
  });

  test('never drops the song in use to make room', () async {
    final store = open(maxSongs: 2)..isInUse = (id) => id == _id(1);
    for (final number in [1, 2]) {
      await keep(store, _id(number));
      final saved = await store.find(_id(number));
      await File(
        saved!.filePath,
      ).setLastModified(DateTime.now().subtract(Duration(hours: 9 - number)));
    }
    await keep(store, _id(3));

    expect(await store.find(_id(1)), isNotNull);
    expect(await store.find(_id(2)), isNull);
  });

  test('a full disk never reaches the player', () async {
    final store = RecentAudioStore(
      baseDirectory: () async => throw const FileSystemException('disk full'),
    );
    await keep(store, _id(1));
    expect(await store.find(_id(1)), isNull);
    expect(await store.usage(), (count: 0, bytes: 0));
    await store.clear();
  });

  test('a good copy replaces a low one, never the other way round', () async {
    final store = open();
    await keep(store, _id(1), length: 40);
    expect((await store.find(_id(1)))!.fullQuality, isFalse);

    await keep(store, _id(1));
    expect((await store.find(_id(1)))!.fullQuality, isTrue);
    expect(files(), hasLength(1));

    await keep(store, _id(1), length: 40);
    expect((await store.find(_id(1)))!.fullQuality, isTrue);
    expect(files(), hasLength(1));
  });

  test('a song that only exists in low quality stops being replaced', () async {
    final store = open();
    await keep(store, _id(1), length: 40);
    await keep(store, _id(1), length: 40);
    expect((await store.find(_id(1)))!.fullQuality, isTrue);
  });

  test('ignores podcasts, stations and foreign files', () async {
    final store = open();
    expect(capture(store, _id(1), length: 501), isNull);
    expect(capture(store, 'station-1'), isNull);
    expect(
      store.openCapture(
        videoId: _id(1),
        uri: Uri.parse('https://radio.test/live'),
        contentLength: 100,
        extension: 'mp3',
      ),
      isNull,
    );
    await store.usage();
    await File('${folder.path}/notes.txt').writeAsString('x');
    await File('${folder.path}/${_id(1)}~5~full.m4a').create();
    expect(await store.usage(), (count: 0, bytes: 0));
    expect(await store.find(_id(1)), isNull);
  });

  test('clearing also forgets the song still being loaded', () async {
    final store = open();
    await keep(store, _id(1));
    final loading = capture(store, _id(2))!;
    await loading.write(0, List.filled(50, 1));
    await listen(store, _id(2));

    await store.clear();
    await loading.write(50, List.filled(50, 1));

    expect(files(), isEmpty);
    expect(await store.usage(), (count: 0, bytes: 0));
  });

  group('songs the player opens on its own', () {
    late HttpServer server;
    final ranges = <String>[];

    setUp(() async {
      ranges.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final range = request.uri.queryParameters['range']!;
        ranges.add(range);
        final [first, last] = range.split('-').map(int.parse).toList();
        request.response.add(List.filled(last - first + 1, 5));
        await request.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    void offer(RecentAudioStore store) => store.offer(
      videoId: _id(1),
      url: 'http://127.0.0.1:${server.port}/v?itag=251&dur=0.0005',
      mimeType: 'audio/webm',
      contentLength: 10,
    );

    test('are downloaded in parts once listened, over wifi', () async {
      final store = open();
      offer(store);
      expect(ranges, isEmpty);
      await store.keepListened(_id(1), canDownload: () async => true);

      expect(ranges, ['0-3', '4-7', '8-9']);
      expect((await store.find(_id(1)))!.filePath, endsWith('.webm'));
    });

    test('are never downloaded with mobile data', () async {
      final store = open();
      offer(store);
      await store.keepListened(_id(1), canDownload: () async => false);
      expect(ranges, isEmpty);
      expect(await store.find(_id(1)), isNull);
    });
  });
}
