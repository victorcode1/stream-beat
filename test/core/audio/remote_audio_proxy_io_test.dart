import 'dart:io';

import 'package:flow_music/core/audio/recent_audio_io.dart';
import 'package:flow_music/core/audio/remote_audio_proxy_io.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HttpServer upstreamServer;
  late HttpClient client;
  late RemoteAudioProxy proxy;
  String? receivedAuthorization;
  String? receivedRange;
  String? receivedQueryRange;
  final queryRanges = <String>[];

  const audioBytes = <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9];

  setUp(() async {
    receivedAuthorization = null;
    receivedRange = null;
    receivedQueryRange = null;
    queryRanges.clear();
    client = HttpClient();
    proxy = RemoteAudioProxy();
    upstreamServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    upstreamServer.listen((request) async {
      receivedAuthorization = request.headers.value(
        HttpHeaders.authorizationHeader,
      );
      receivedRange = request.headers.value(HttpHeaders.rangeHeader);
      receivedQueryRange = request.uri.queryParameters['range'];
      if (receivedQueryRange != null) queryRanges.add(receivedQueryRange!);

      var first = 0;
      var last = audioBytes.length - 1;
      final match = RegExp(
        r'^(?:bytes=)?(\d+)-(\d+)$',
      ).firstMatch(receivedRange ?? receivedQueryRange ?? '');
      if (match != null) {
        first = int.parse(match.group(1)!);
        last = int.parse(match.group(2)!);
        if (receivedRange != null) {
          request.response
            ..statusCode = HttpStatus.partialContent
            ..headers.set(
              HttpHeaders.contentRangeHeader,
              'bytes $first-$last/${audioBytes.length}',
            );
        }
      }

      final body = audioBytes.sublist(first, last + 1);
      request.response
        ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..headers.contentType = ContentType('audio', 'mp4')
        ..contentLength = body.length
        ..add(body);
      await request.response.close();
    });
  });

  tearDown(() async {
    client.close(force: true);
    await proxy.close();
    await upstreamServer.close(force: true);
  });

  test('keeps what the player receives, without asking for it again', () async {
    final base = await Directory.systemTemp.createTemp('proxy_recent');
    addTearDown(() => base.delete(recursive: true));
    final recent = RecentAudioStore(baseDirectory: () async => base);
    final capturing = RemoteAudioProxy(chunkBytes: 3, recentAudio: recent);
    addTearDown(capturing.close);
    final localUrl = await capturing.register(
      url:
          'http://${upstreamServer.address.address}:${upstreamServer.port}'
          '/stream?c=IOS&itag=140&dur=0.0005',
      mimeType: 'audio/mp4',
      contentLength: audioBytes.length,
      videoId: 'dQw4w9WgXcQ',
    );

    Future<void> ask(String range) async {
      final request = await client.getUrl(Uri.parse(localUrl));
      request.headers.set(HttpHeaders.rangeHeader, range);
      await (await request.close()).drain<void>();
    }

    // El orden en que AVPlayer suele pedir: sonda, final y luego el resto.
    await ask('bytes=0-1');
    await ask('bytes=6-');
    await ask('bytes=2-5');
    final requested = queryRanges.length;
    expect(await recent.find('dQw4w9WgXcQ'), isNull);

    await recent.keepListened('dQw4w9WgXcQ', canDownload: () async => true);
    final saved = await recent.find('dQw4w9WgXcQ');
    expect(await File(saved!.filePath).readAsBytes(), audioBytes);
    expect(queryRanges, hasLength(requested));
  });

  test(
    'forwards auth and byte ranges without buffering the full audio',
    () async {
      final localUrl = await proxy.register(
        url:
            'http://${upstreamServer.address.address}:${upstreamServer.port}/stream',
        requestHeaders: const {
          HttpHeaders.authorizationHeader: 'Bearer stream-token',
        },
        mimeType: 'audio/mp4',
      );

      expect(Uri.parse(localUrl).path, endsWith('.m4a'));

      final request = await client.getUrl(Uri.parse(localUrl));
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=3-5');
      final response = await request.close();
      final body = await response.fold<List<int>>(
        <int>[],
        (bytes, chunk) => bytes..addAll(chunk),
      );

      expect(response.statusCode, HttpStatus.partialContent);
      expect(
        response.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 3-5/10',
      );
      expect(body, [3, 4, 5]);
      expect(receivedAuthorization, 'Bearer stream-token');
      expect(receivedRange, 'bytes=3-5');
    },
  );

  test(
    'translates WEB client ranges to the googlevideo query parameter',
    () async {
      final localUrl = await proxy.register(
        url:
            'http://${upstreamServer.address.address}:${upstreamServer.port}/stream?c=WEB',
        mimeType: 'audio/mp4',
        contentLength: audioBytes.length,
      );

      final probeRequest = await client.getUrl(Uri.parse(localUrl));
      probeRequest.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1');
      final probeResponse = await probeRequest.close();
      await probeResponse.drain<void>();

      expect(probeResponse.statusCode, HttpStatus.partialContent);
      expect(
        probeResponse.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 0-1/10',
      );
      expect(receivedRange, isNull);
      expect(receivedQueryRange, '0-1');

      final fullRequest = await client.getUrl(Uri.parse(localUrl));
      fullRequest.headers.set(HttpHeaders.rangeHeader, 'bytes=0-9');
      final fullResponse = await fullRequest.close();
      final body = await fullResponse.fold<List<int>>(
        <int>[],
        (bytes, chunk) => bytes..addAll(chunk),
      );

      expect(fullResponse.statusCode, HttpStatus.partialContent);
      expect(
        fullResponse.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 0-9/10',
      );
      expect(receivedRange, isNull);
      expect(receivedQueryRange, '0-9');
      expect(body, audioBytes);
    },
  );

  test('downloads a long range from YouTube in small pieces', () async {
    // YouTube entrega lentisimo los tramos grandes pedidos de una vez.
    final chunkedProxy = RemoteAudioProxy(chunkBytes: 4);
    addTearDown(chunkedProxy.close);
    final localUrl = await chunkedProxy.register(
      url:
          'http://${upstreamServer.address.address}:${upstreamServer.port}/stream?c=WEB',
      mimeType: 'audio/mp4',
      contentLength: audioBytes.length,
    );

    final request = await client.getUrl(Uri.parse(localUrl));
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=1-');
    final response = await request.close();
    final body = await response.fold<List<int>>(
      <int>[],
      (bytes, chunk) => bytes..addAll(chunk),
    );

    expect(response.statusCode, HttpStatus.partialContent);
    expect(
      response.headers.value(HttpHeaders.contentRangeHeader),
      'bytes 1-9/10',
    );
    expect(response.contentLength, 9);
    expect(queryRanges, ['1-4', '5-8', '9-9']);
    expect(body, audioBytes.sublist(1));
  });

  group('when the network cuts', () {
    late HttpServer flaky;
    late RemoteAudioProxy flakyProxy;
    late List<String> ranges;

    /// Sirve [respond] y devuelve el estado y los bytes que recibe AVPlayer.
    Future<(int, List<int>, String)> play(
      Future<void> Function(int call, int first, HttpRequest request) respond,
    ) async {
      ranges = [];
      flaky = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      flakyProxy = RemoteAudioProxy(
        responseTimeout: const Duration(milliseconds: 150),
        idleTimeout: const Duration(milliseconds: 150),
      );
      addTearDown(() => flaky.close(force: true));
      addTearDown(flakyProxy.close);
      flaky.listen((request) {
        final range = request.uri.queryParameters['range']!;
        ranges.add(range);
        final first = int.parse(range.split('-').first);
        respond(ranges.length, first, request).ignore();
      });
      final url = await flakyProxy.register(
        url: 'http://${flaky.address.address}:${flaky.port}/s?c=WEB',
        mimeType: 'audio/mp4',
        contentLength: audioBytes.length,
      );
      final request = await client.getUrl(Uri.parse(url));
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-');
      final response = await request.close();
      final body = <int>[];
      try {
        await response.forEach(body.addAll);
      } on HttpException {
        // El proxy corto la respuesta.
      }
      return (response.statusCode, body, url);
    }

    Future<void> serve(int first, HttpRequest request, {int? stopAt}) async {
      final response = request.response
        ..bufferOutput = false
        ..contentLength = audioBytes.length - first
        ..add(audioBytes.sublist(first, stopAt));
      await response.flush();
      if (stopAt == null) await response.close();
    }

    test('continues from the last byte after a silent connection', () async {
      final (status, body, url) = await play(
        (call, first, request) =>
            serve(first, request, stopAt: call == 1 ? 4 : null),
      );
      expect(status, HttpStatus.partialContent);
      expect(body, audioBytes);
      expect(ranges, ['0-9', '4-9']);
      expect(flakyProxy.bytesReceived(url), audioBytes.length);
    });

    test('gives up when nothing else arrives', () async {
      final (_, body, _) = await play((call, first, request) async {
        if (call == 1) await serve(first, request, stopAt: 4);
      });
      expect(body, [0, 1, 2, 3]);
      expect(ranges, ['0-9', '4-9', '4-9']);
    });

    test('does not insist on a rejected link', () async {
      final (_, body, _) = await play((call, first, request) async {
        if (call == 1) return serve(first, request, stopAt: 4);
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
      });
      expect(body, [0, 1, 2, 3]);
      expect(ranges, ['0-9', '4-9']);
    });

    test('answers with an error when YouTube never responds', () async {
      final (status, body, _) = await play((_, _, _) async {});
      expect(status, HttpStatus.badGateway);
      expect(body, isEmpty);
    });
  });

  test('keeps a real mp4 extension for muxed Apple playback', () async {
    final localUrl = await proxy.register(
      url:
          'http://${upstreamServer.address.address}:${upstreamServer.port}/stream',
      mimeType: 'video/mp4',
    );

    expect(Uri.parse(localUrl).path, endsWith('.mp4'));
  });

  test('keeps the playing URL valid when the next song is queued', () async {
    String upstream(String path) =>
        'http://${upstreamServer.address.address}:${upstreamServer.port}/$path';
    Future<int> statusOf(String url) async {
      final response = await (await client.getUrl(Uri.parse(url))).close();
      await response.drain<void>();
      return response.statusCode;
    }

    final playingUrl = await proxy.register(
      url: upstream('playing'),
      mimeType: 'audio/mp4',
    );
    await proxy.register(url: upstream('next'), mimeType: 'audio/mp4');

    // La cancion que suena sigue disponible aunque la siguiente ya este en la
    // cola nativa.
    expect(await statusOf(playingUrl), HttpStatus.ok);

    // Las fuentes viejas se descartan para no acumularlas sin limite.
    for (var i = 0; i < 8; i++) {
      await proxy.register(url: upstream('later-$i'), mimeType: 'audio/mp4');
    }
    expect(await statusOf(playingUrl), HttpStatus.notFound);
  });
}
