import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flow_music/core/images/artwork_store_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _url = 'https://img.test/normal.jpg';
const _lightUrl = 'https://img.test/light.webp';

void main() {
  late Directory base;
  late List<String> requests;
  late Future<http.Response> Function(http.Request request) respond;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('artwork_store_test');
    requests = [];
    respond = (_) async => _image(100);
  });
  tearDown(() => base.delete(recursive: true));

  /// Cada llamada equivale a abrir la app otra vez.
  ArtworkStore open({int maxBytes = 1024 * 1024}) => ArtworkStore(
    baseDirectory: () async => base,
    maxBytes: maxBytes,
    client: MockClient((request) {
      requests.add('${request.url}');
      return respond(request);
    }),
  );

  Future<List<File>> files() async {
    final directory = Directory('${base.path}/artwork_cache');
    if (!await directory.exists()) return [];
    return (await directory.list().toList()).cast<File>();
  }

  Future<int> storedBytes() async {
    var total = 0;
    for (final file in await files()) {
      total += await file.length();
    }
    return total;
  }

  test('reads the artwork from disk after reopening the app', () async {
    final first = await open().load(_url);
    respond = (_) async => throw const SocketException('offline');

    expect(await open().load(_url), first);
    expect(requests, [_url]);
  });

  test('reports its size and can be emptied', () async {
    final store = open();
    expect(await store.sizeBytes(), 0);
    await store.load(_url);
    expect(await store.sizeBytes(), await storedBytes());

    await store.clear();
    expect(await store.sizeBytes(), 0);
    await store.load(_url);
    expect(requests, [_url, _url]);
  });

  test('does not save error responses', () async {
    respond = (_) async => http.Response.bytes(
      Uint8List(50),
      404,
      headers: {'content-type': 'image/jpeg'},
    );
    final store = open();
    await expectLater(
      store.load(_url),
      throwsA(isA<ArtworkUnavailableException>()),
    );
    expect(await files(), isEmpty);

    respond = (_) async => _image(100);
    expect(await store.load(_url), hasLength(100));
    expect(requests, hasLength(2));
  });

  test('does not save a page served in place of the image', () async {
    respond = (_) async => http.Response(
      '<html></html>',
      200,
      headers: {'content-type': 'text/html'},
    );
    await open().load(_url);
    expect(await files(), isEmpty);
  });

  test('shares simultaneous downloads of the same address', () async {
    final answer = Completer<http.Response>();
    respond = (_) => answer.future;
    final store = open();
    final loads = [for (var i = 0; i < 5; i++) store.load(_url)];
    answer.complete(_image(100));

    expect(await Future.wait(loads), everyElement(hasLength(100)));
    expect(requests, [_url]);
  });

  test('gives up when the server never answers', () async {
    respond = (_) => Completer<http.Response>().future;
    final store = ArtworkStore(
      baseDirectory: () async => base,
      client: MockClient((request) => respond(request)),
      idleTimeout: const Duration(milliseconds: 20),
    );
    await expectLater(store.load(_url), throwsA(isA<TimeoutException>()));
  });

  test('gives up on a download that stalls or never ends', () async {
    Future<void> expectTimeout(
      Stream<List<int>> body, {
      required Duration idle,
      required Duration total,
    }) => expectLater(
      ArtworkStore(
        baseDirectory: () async => base,
        client: MockClient.streaming(
          (_, _) async => http.StreamedResponse(
            body,
            200,
            headers: {'content-type': 'image/jpeg'},
          ),
        ),
        idleTimeout: idle,
        downloadTimeout: total,
      ).load(_url),
      throwsA(isA<TimeoutException>()),
    );

    final stalled = StreamController<List<int>>()..add([1]);
    addTearDown(stalled.close);
    await expectTimeout(
      stalled.stream,
      idle: const Duration(milliseconds: 20),
      total: const Duration(seconds: 30),
    );
    await expectTimeout(
      Stream.periodic(const Duration(milliseconds: 5), (_) => [1]),
      idle: const Duration(seconds: 10),
      total: const Duration(milliseconds: 40),
    );
    expect(await files(), isEmpty);
  });

  test('keeps the folder under its limit, dropping the least used', () async {
    final store = open(maxBytes: 1000);
    for (var i = 0; i < 10; i++) {
      await store.load('$_url?$i');
    }
    expect(await storedBytes(), 1000);

    final now = DateTime.now();
    for (final file in await files()) {
      await file.setLastAccessed(now.subtract(const Duration(days: 2)));
    }
    // Usar la primera la protege de la limpieza.
    await store.load('$_url?0');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await store.load('$_url?new');
    expect(await storedBytes(), lessThanOrEqualTo(1000));

    requests.clear();
    await store.load('$_url?0');
    await store.load('$_url?new');
    expect(requests, isEmpty);
  });

  test('counts what earlier sessions left on disk', () async {
    final earlier = open();
    for (var i = 0; i < 15; i++) {
      await earlier.load('$_url?$i');
    }
    await open(maxBytes: 1000).load(_url);
    expect(await storedBytes(), lessThanOrEqualTo(1000));
  });

  test('does not save an image too big for the folder', () async {
    respond = (_) async => _image(200);
    expect(await open(maxBytes: 1000).load(_url), hasLength(200));
    expect(await files(), isEmpty);
  });

  test('trim removes unused artwork and abandoned partial files', () async {
    final store = open();
    await store.load(_url);
    final old = DateTime.now().subtract(const Duration(days: 31));
    await (await files()).single.setLastAccessed(old);
    final partial = File('${base.path}/artwork_cache/x.0.partial');
    await partial.writeAsBytes([1]);
    await partial.setLastModified(old);

    await store.trim();
    expect(await files(), isEmpty);
  });

  test('renews expired artwork but keeps it while offline', () async {
    await open().load(_url);
    final old = DateTime.now().subtract(const Duration(days: 31));
    await (await files()).single.setLastModified(old);

    respond = (_) async => throw const SocketException('offline');
    expect(await open().load(_url), hasLength(100));

    respond = (_) async => _image(120);
    expect(await open().load(_url), hasLength(120));
    expect(await open().load(_url), hasLength(120));
    expect(requests, hasLength(3));
  });

  test('still downloads when there is no folder available', () async {
    final store = ArtworkStore(
      baseDirectory: () async => throw const FileSystemException('no disk'),
      client: MockClient((_) async => _image(100)),
    );
    expect(await store.load(_url), hasLength(100));
  });

  group('light version', () {
    Future<Uint8List> load({required bool mobile}) =>
        open().load(_url, lightUrl: _lightUrl, preferLight: () async => mobile);

    test('is used only on mobile data', () async {
      await load(mobile: false);
      expect(requests, [_url]);
    });

    test('stays the same when the network changes later', () async {
      await load(mobile: true);
      await load(mobile: false);
      expect(requests, [_lightUrl]);
    });

    test('is not downloaded when the normal one is on disk', () async {
      await load(mobile: false);
      await load(mobile: true);
      expect(requests, [_url]);
    });

    test('falls back to the normal one when it does not exist', () async {
      respond = (request) async =>
          '${request.url}' == _lightUrl ? http.Response('', 404) : _image(100);
      expect(await load(mobile: true), hasLength(100));
      expect(requests, [_lightUrl, _url]);
    });
  });
}

http.Response _image(int size) => http.Response.bytes(
  Uint8List(size)..fillRange(0, size, 7),
  200,
  headers: {'content-type': 'image/jpeg'},
);
