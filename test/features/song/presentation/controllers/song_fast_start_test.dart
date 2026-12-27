import 'dart:convert';
import 'dart:io';

import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/features/autoplay/data/shared_youtube_client.dart';
import 'package:flow_music/features/autoplay/data/youtube_playback_stream.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/autoplay_queue_controller.dart';
import 'package:flow_music/features/history/data/playback_history_entry.dart';
import 'package:flow_music/features/history/presentation/controllers/playback_history_controller.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/settings/presentation/controllers/autoplay_enabled_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// Anota con que datos se pidio reproducir la cancion.
class _RecordingHandler implements FlowAudioHandler {
  final played = <Map<Symbol, dynamic>>[];

  @override
  Future<void> stop() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #playUrl) {
      return super.noSuchMethod(invocation);
    }
    played.add(invocation.namedArguments);
    return Future<void>.value();
  }
}

class _FakeQueue extends AutoplayQueueController {
  @override
  void enqueue(
    List<YouTubeSearchSuggestion> items,
    int index, {
    bool collection = false,
  }) {}
}

class _AutoplayOff extends AutoplayEnabledController {
  @override
  bool build() => false;
}

class _FakeHistory extends PlaybackHistoryController {
  @override
  List<PlaybackHistoryEntry> build() => const [];

  @override
  Future<void> recordSong({
    required String videoId,
    required String title,
    required String author,
    required String thumbnailUrl,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  const videoId = 'dQw4w9WgXcQ';
  final handler = _RecordingHandler();
  final requested = <String>[];
  late Directory directory;
  late SongController controller;

  setUpAll(() => flowAudioHandler = handler);

  setUp(() {
    directory = Directory.systemTemp.createTempSync('fast_start');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, (_) async => directory.path);
    handler.played.clear();
    requested.clear();
    resetVisitorData();
    sharedYoutubeHttpClient = MockClient((request) async {
      requested.add(request.url.path);
      return request.url.path == '/sw.js_data' ? _visitor() : _player();
    });
    final container = ProviderContainer(
      overrides: [
        autoplayQueueControllerProvider.overrideWith(_FakeQueue.new),
        autoplayEnabledControllerProvider.overrideWith(_AutoplayOff.new),
        playbackHistoryControllerProvider.overrideWith(_FakeHistory.new),
      ],
    );
    addTearDown(container.dispose);
    addTearDown(() => directory.deleteSync(recursive: true));
    controller = container.read(songController);
  });

  test('plays with the known title and never asks for the page', () async {
    controller.preloadMetadata(
      videoId: videoId,
      title: 'Known title',
      author: 'Known artist',
    );

    await controller.playAudio(id: videoId);

    expect(controller.playbackFailed, isFalse);
    expect(handler.played.single[#title], 'Known title');
    expect(handler.played.single[#artist], 'Known artist');
    expect(requested.take(2), ['/sw.js_data', '/youtubei/v1/player']);
    expect(requested, isNot(contains('/watch')));
  });

  test('uses the title YouTube sends instead of the video id', () async {
    controller.preloadMetadata(videoId: 'previous', title: 'Previous song');

    await controller.playAudio(id: videoId);

    final played = handler.played.single;
    expect(played[#title], 'YouTube title');
    expect(played[#artist], 'YouTube artist');
    expect(played[#canonicalDuration], const Duration(seconds: 213));
    expect(controller.displayTitle, 'YouTube title');
  });
}

http.Response _visitor() {
  final visitor = [...List<Object?>.filled(13, null), 'visitor-123'];
  final data = [
    [
      null,
      null,
      [
        [visitor],
      ],
    ],
  ];
  return http.Response(jsonEncode(data), 200);
}

http.Response _player() {
  return http.Response(
    jsonEncode({
      'playabilityStatus': {'status': 'OK'},
      'videoDetails': {
        'title': 'YouTube title',
        'author': 'YouTube artist',
        'lengthSeconds': '213',
      },
      'streamingData': {
        'adaptiveFormats': [
          {
            'itag': 140,
            'mimeType': 'audio/mp4; codecs="mp4a.40.2"',
            'url': 'https://rr1.googlevideo.com/videoplayback',
            'contentLength': '4',
            'bitrate': 130000,
          },
        ],
      },
    }),
    200,
  );
}
