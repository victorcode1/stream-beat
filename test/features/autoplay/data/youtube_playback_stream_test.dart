import 'dart:convert';

import 'package:flow_music/features/autoplay/data/autoplay_resolver.dart';
import 'package:flow_music/features/autoplay/data/youtube_playback_stream.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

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

  group('visionOS HLS', () {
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
