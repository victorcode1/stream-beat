import 'dart:convert';

import 'package:flow_music/features/autoplay/data/autoplay_resolver.dart';
import 'package:flow_music/features/autoplay/data/youtube_playback_stream.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

/// Respaldo de youtube_explode; anota si se llego a usar.
class _FallbackStreams implements StreamClient {
  _FallbackStreams(this.manifest);

  final StreamManifest manifest;
  int calls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #getManifest) {
      return super.noSuchMethod(invocation);
    }
    calls++;
    return Future.value(manifest);
  }
}

http.Response _visitorResponse([String id = 'visitor-123']) {
  final visitor = [...List<Object?>.filled(13, null), id];
  final data = [
    [
      null,
      null,
      [
        [visitor],
      ],
    ],
  ];
  return http.Response(")]}'${jsonEncode(data)}", 200);
}

http.Response _playerResponse({String status = 'OK'}) {
  return http.Response(
    jsonEncode({
      'playabilityStatus': {'status': status},
      'videoDetails': {
        'title': 'Song',
        'author': 'Artist',
        'lengthSeconds': '213',
      },
      'streamingData': {
        'adaptiveFormats': [
          {
            'itag': 140,
            'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
            'url': 'https://media.test/direct',
            'contentLength': '4',
            'bitrate': 130000,
          },
        ],
      },
    }),
    200,
  );
}

void main() {
  final audioJson = <String, dynamic>{
    'videoId': {'value': 'video-id'},
    'tag': 140,
    'url': 'https://media.test/audio',
    'container': {'name': 'mp4'},
    'size': {'totalBytes': 4},
    'bitrate': {'bitsPerSecond': 128000},
    'audioCodec': 'mp4a.40.2',
    'qualityLabel': 'medium',
    'fragments': <Map<String, dynamic>>[],
    'codec': 'audio/mp4',
    'audioTrack': null,
  };
  final audio = AudioOnlyStreamInfo.fromJson(audioJson);
  final smallMuxed = _muxed(tag: 18, bytes: 20, bitrate: 500000);
  final largeMuxed = _muxed(tag: 22, bytes: 40, bitrate: 1000000);
  final manifest = StreamManifest([audio, smallMuxed, largeMuxed]);

  test('Apple playback prefers the lowest-bitrate muxed stream', () {
    final selected = pickYoutubePlaybackStream(manifest, preferMuxed: true);

    expect(selected, same(smallMuxed));
  });

  test('other platforms retain the audio-only stream', () {
    final selected = pickYoutubePlaybackStream(manifest, preferMuxed: false);

    expect(selected, same(audio));
  });

  test(
    'chooses audio within the cellular budget and keeps muxed compatibility',
    () {
      final smallAudio = AudioOnlyStreamInfo.fromJson({
        ...audioJson,
        'tag': 139,
        'bitrate': {'bitsPerSecond': 48000},
      });
      final available = StreamManifest([audio, smallAudio, smallMuxed]);
      expect(
        pickYoutubePlaybackStream(
          available,
          preferMuxed: false,
          bitrateBudget: 64000,
        ),
        same(smallAudio),
      );
      expect(
        pickYoutubePlaybackStream(
          available,
          preferMuxed: false,
          bitrateBudget: 128000,
        ),
        same(audio),
      );
      expect(
        pickYoutubePlaybackStream(
          available,
          preferMuxed: true,
          bitrateBudget: 64000,
        ),
        same(smallMuxed),
      );
    },
  );

  test('selects a lower compatible fallback audio stream on cellular', () {
    final formats = [
      {'url': 'https://media.test/high', 'format': 'M4A', 'bitrate': 128000},
      {'url': 'https://media.test/low', 'format': 'M4A', 'bitrate': 48},
      {
        'url': 'https://media.test/webm',
        'format': 'WEBMA_OPUS',
        'bitrate': 64000,
      },
    ];
    expect(
      pickPipedAudioStream(
        formats,
        preferM4a: true,
        bitrateBudget: 64000,
      )?['url'],
      'https://media.test/low',
    );
    expect(
      pickPipedAudioStream(formats, preferM4a: true)?['url'],
      'https://media.test/high',
    );
  });

  test('parseAudioFormats reads audio when the HLS list breaks the parser', () {
    final streams = parseAudioFormats('VN0z7Lci6xw', {
      'playabilityStatus': {'status': 'OK'},
      'streamingData': {
        'adaptiveFormats': [
          {
            'itag': 137,
            'mimeType': 'video/mp4; codecs="avc1.640020"',
            'url': 'https://media.test/video',
            'contentLength': '4805316',
          },
          {
            'itag': 140,
            'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
            'url': 'https://media.test/m4a',
            'contentLength': '1868331',
            'bitrate': 130000,
            'audioQuality': 'AUDIO_QUALITY_MEDIUM',
          },
          {
            'itag': 251,
            'mimeType': 'audio/webm; codecs="opus"',
            'signatureCipher': 's=abc',
            'contentLength': '1928461',
          },
        ],
      },
    });

    expect(streams, hasLength(1));
    final m4a = streams.single;
    expect(m4a.tag, 140);
    expect(m4a.container, StreamContainer.mp4);
    expect(m4a.codec.subtype, 'mp4');
    expect(m4a.audioCodec, 'mp4a.40.2');
    expect(m4a.size.totalBytes, 1868331);
    expect(
      pickYoutubePlaybackStream(StreamManifest(streams), preferMuxed: true),
      same(m4a),
    );
  });

  test('parseAudioFormats ignores unplayable videos', () {
    expect(
      parseAudioFormats('abc', {
        'playabilityStatus': {'status': 'LOGIN_REQUIRED'},
      }),
      isEmpty,
    );
  });

  test('parseAudioFormats skips dubbed tracks', () {
    Map<String, Object?> track(int itag, bool isDefault) => {
      'itag': itag,
      'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
      'url': 'https://media.test/$itag',
      'contentLength': '4',
      'bitrate': 130000,
      'audioTrack': {'audioIsDefault': isDefault},
    };
    final streams = parseAudioFormats('VN0z7Lci6xw', {
      'playabilityStatus': {'status': 'OK'},
      'streamingData': {
        'adaptiveFormats': [track(1, false), track(2, true)],
      },
    });
    expect(streams.map((stream) => stream.tag), [2]);
  });

  group('loadYoutubePlayback', () {
    late _FallbackStreams fallback;
    setUp(() {
      resetVisitorData();
      fallback = _FallbackStreams(manifest);
    });

    test('gets audio and details without the video page', () async {
      final paths = <String>[];
      final client = MockClient((request) async {
        paths.add(request.url.path);
        return request.url.path == '/sw.js_data'
            ? _visitorResponse()
            : _playerResponse();
      });

      final playback = await loadYoutubePlayback(
        fallback,
        'VN0z7Lci6xw',
        client: client,
      );

      expect(playback.manifest.audioOnly.single.url.path, '/direct');
      expect(playback.details?.title, 'Song');
      expect(playback.details?.author, 'Artist');
      expect(playback.details?.duration, const Duration(seconds: 213));
      expect(paths, ['/sw.js_data', '/youtubei/v1/player', '/direct']);
      expect(fallback.calls, 0);
    });

    test('falls back when the visitor is rejected and renews it', () async {
      var visitors = 0;
      var status = 'LOGIN_REQUIRED';
      final client = MockClient((request) async {
        if (request.url.path != '/sw.js_data') {
          return _playerResponse(status: status);
        }
        visitors++;
        return _visitorResponse();
      });

      final first = await loadYoutubePlayback(
        fallback,
        'VN0z7Lci6xw',
        client: client,
      );
      expect(first.manifest, same(manifest));
      expect(fallback.calls, 1);

      status = 'OK';
      await loadYoutubePlayback(fallback, 'VN0z7Lci6xw', client: client);
      expect(visitors, 4);
      expect(fallback.calls, 1);
    });

    /// YouTube falso: cada visitante es nuevo y [serves] decide cual sirve la
    /// cancion completa.
    MockClient youtube({
      required List<String> log,
      required bool Function(String visitor) serves,
    }) {
      var visitors = 0;
      var current = '';
      return MockClient((request) async {
        switch (request.url.path) {
          case '/sw.js_data':
            return _visitorResponse('visitor-${++visitors}');
          case '/youtubei/v1/player':
            current = request.headers['X-Goog-Visitor-Id']!;
            log.add('player $current');
            return _playerResponse();
          default:
            log.add('probe ${request.url.queryParameters['range']}');
            return http.Response('', serves(current) ? 200 : 403);
        }
      });
    }

    test('changes a visitor whose links reject the end of the song', () async {
      final log = <String>[];
      final client = youtube(log: log, serves: (id) => id == 'visitor-2');

      final first = await loadYoutubePlayback(
        fallback,
        'VN0z7Lci6xw',
        client: client,
      );
      expect(first.manifest.audioOnly.single.url.path, '/direct');
      expect(log, [
        'player visitor-1',
        'probe 2-3',
        'player visitor-2',
        'probe 2-3',
      ]);

      // El visitante que sirvio se reutiliza sin otra comprobacion.
      log.clear();
      await loadYoutubePlayback(fallback, 'dQw4w9WgXcQ', client: client);
      expect(log, ['player visitor-2']);
      expect(fallback.calls, 0);
    });

    test('a retry checks a visitor that worked before', () async {
      final log = <String>[];
      final blocked = <String>{};
      final client = youtube(log: log, serves: (id) => !blocked.contains(id));
      await loadYoutubePlayback(fallback, 'VN0z7Lci6xw', client: client);

      blocked.add('visitor-1');
      log.clear();
      await loadYoutubePlayback(
        fallback,
        'VN0z7Lci6xw',
        verify: true,
        client: client,
      );
      expect(log, [
        'player visitor-1',
        'probe 2-3',
        'player visitor-2',
        'probe 2-3',
      ]);
      expect(fallback.calls, 0);
    });

    test('uses the fallback when every visitor is rejected', () async {
      final log = <String>[];
      final client = youtube(log: log, serves: (_) => false);

      final playback = await loadYoutubePlayback(
        fallback,
        'VN0z7Lci6xw',
        client: client,
      );
      expect(playback.manifest, same(manifest));
      expect(log.where((entry) => entry.startsWith('player')), hasLength(3));
      expect(fallback.calls, 1);
    });

    for (final (failures, plays) in [(1, true), (2, false)]) {
      test('$failures network errors never load the heavy page', () async {
        var left = failures;
        final client = MockClient((request) async {
          if (left > 0) {
            left--;
            throw http.ClientException('no route');
          }
          return request.url.path == '/sw.js_data'
              ? _visitorResponse()
              : _playerResponse();
        });
        final request = loadYoutubePlayback(
          fallback,
          'VN0z7Lci6xw',
          client: client,
        );
        if (plays) {
          expect((await request).manifest.audioOnly, hasLength(1));
        } else {
          await expectLater(request, throwsA(isA<http.ClientException>()));
        }
        expect(fallback.calls, 0);
      });
    }

    test('a slow check keeps the link', () async {
      final client = MockClient((request) async {
        return switch (request.url.path) {
          '/sw.js_data' => _visitorResponse(),
          '/youtubei/v1/player' => _playerResponse(),
          _ => throw http.ClientException('slow network'),
        };
      });
      final playback = await loadYoutubePlayback(
        fallback,
        'VN0z7Lci6xw',
        client: client,
      );
      expect(playback.manifest.audioOnly, hasLength(1));
      expect(fallback.calls, 0);
    });

    test('songs requested together share one visitor download', () async {
      var visitors = 0;
      final client = MockClient((request) async {
        if (request.url.path != '/sw.js_data') return _playerResponse();
        visitors++;
        return _visitorResponse();
      });
      await Future.wait([
        for (final id in ['VN0z7Lci6xw', 'dQw4w9WgXcQ', '9bZkp7q19f0'])
          loadYoutubePlayback(fallback, id, client: client),
      ]);
      expect(visitors, 1);
    });
  });

  group('visionOS HLS', () {
    setUp(resetVisitorData);

    test('parseHlsManifestUrl needs a playable video', () {
      expect(
        parseHlsManifestUrl({
          'playabilityStatus': {'status': 'OK'},
          'streamingData': {'hlsManifestUrl': 'https://hls.test/master.m3u8'},
        }),
        'https://hls.test/master.m3u8',
      );
      expect(
        parseHlsManifestUrl({
          'playabilityStatus': {'status': 'LOGIN_REQUIRED'},
          'streamingData': {'hlsManifestUrl': 'https://hls.test/master.m3u8'},
        }),
        isNull,
      );
      expect(
        parseHlsManifestUrl({
          'playabilityStatus': {'status': 'OK'},
        }),
        isNull,
      );
    });

    test('fetchVisionOsHlsUrl sends the visitor id with visionOS', () async {
      late Map<String, dynamic> playerBody;
      late Map<String, String> playerHeaders;
      final client = MockClient((request) async {
        if (request.url.path == '/sw.js_data') {
          final data = [
            [
              null,
              null,
              [
                [
                  [
                    null,
                    null,
                    null,
                    null,
                    null,
                    null,
                    null,
                    null,
                    null,
                    null,
                    null,
                    null,
                    null,
                    'visitor-123',
                  ],
                ],
              ],
            ],
          ];
          return http.Response(")]}'${jsonEncode(data)}", 200);
        }
        playerBody = jsonDecode(request.body) as Map<String, dynamic>;
        playerHeaders = request.headers;
        return http.Response(
          jsonEncode({
            'playabilityStatus': {'status': 'OK'},
            'streamingData': {'hlsManifestUrl': 'https://hls.test/m.m3u8'},
          }),
          200,
        );
      });

      final url = await fetchVisionOsHlsUrl('abc', client: client);

      expect(url, 'https://hls.test/m.m3u8');
      expect(playerBody['videoId'], 'abc');
      expect(playerBody['context']['client']['clientName'], 'VISIONOS');
      expect(playerBody['context']['client']['visitorData'], 'visitor-123');
      expect(playerHeaders['X-Goog-Visitor-Id'], 'visitor-123');
    });

    test('fetchVisionOsHlsUrl returns null on errors', () async {
      final client = MockClient((_) async => http.Response('nope', 500));
      expect(await fetchVisionOsHlsUrl('abc', client: client), isNull);
    });
  });
}

MuxedStreamInfo _muxed({
  required int tag,
  required int bytes,
  required int bitrate,
}) {
  return MuxedStreamInfo.fromJson({
    'videoId': {'value': 'video-id'},
    'tag': tag,
    'url': 'https://media.test/muxed-$tag',
    'container': {'name': 'mp4'},
    'size': {'totalBytes': bytes},
    'bitrate': {'bitsPerSecond': bitrate},
    'audioCodec': 'mp4a.40.2',
    'videoCodec': 'avc1.42001E',
    'qualityLabel': '360p',
    'videoQuality': 'medium360',
    'videoResolution': {'width': 640, 'height': 360},
    'framerate': {'framesPerSecond': 30},
    'codec': 'video/mp4',
  });
}
