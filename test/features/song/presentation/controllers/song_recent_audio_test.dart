import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/audio/recent_audio_io.dart';
import 'package:flow_music/core/connectivity/network_change_watcher.dart';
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
import 'package:http/testing.dart';

/// Anota los archivos que se abrieron.
class _FileHandler implements FlowAudioHandler {
  final files = <Map<Symbol, dynamic>>[];
  bool broken = false;

  @override
  Future<void> stop() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName != #playFile) {
      return super.noSuchMethod(invocation);
    }
    files.add(invocation.namedArguments);
    return broken
        ? Future<void>.error(StateError('damaged'))
        : Future<void>.value();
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
  final handler = _FileHandler();
  // La carpeta se decide una sola vez por ejecucion de la app.
  final directory = Directory.systemTemp.createTempSync('song_recent');
  final requested = <String>[];
  late ConnectionTypes network;
  late ProviderContainer container;
  late SongController controller;

  setUpAll(() => flowAudioHandler = handler);
  tearDownAll(() => directory.deleteSync(recursive: true));

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(paths, (_) async => directory.path);
    handler
      ..files.clear()
      ..broken = false;
    requested.clear();
    resetVisitorData();
    sharedYoutubeHttpClient = MockClient((request) async {
      requested.add(request.url.path);
      throw const SocketException('offline');
    });
    container = ProviderContainer(
      overrides: [
        connectionTypesProvider.overrideWithValue(() async => network),
        autoplayQueueControllerProvider.overrideWith(_FakeQueue.new),
        autoplayEnabledControllerProvider.overrideWith(_AutoplayOff.new),
        playbackHistoryControllerProvider.overrideWith(_FakeHistory.new),
      ],
    );
    addTearDown(container.dispose);
    controller = container.read(songController);
  });
  tearDown(clearRecentAudio);

  Future<void> save({required int length}) async {
    final capture = recentAudioStore.openCapture(
      videoId: videoId,
      uri: Uri.parse('https://x.googlevideo.com/v?itag=140&dur=0.005'),
      contentLength: length,
      extension: 'm4a',
    );
    await capture!.write(0, List.filled(length, 1));
    await keepListenedAudio(videoId, canDownload: () async => false);
  }

  test('plays a recent song without asking YouTube for anything', () async {
    network = const [ConnectivityResult.none];
    await save(length: 100);
    controller.preloadMetadata(videoId: videoId, title: 'Known title');

    await controller.playAudio(id: videoId);

    expect(handler.files.single[#title], 'Known title');
    expect(
      handler.files.single[#canonicalDuration],
      const Duration(milliseconds: 5),
    );
    expect(controller.isLoading, isFalse);
    expect(controller.playbackFailed, isFalse);
    expect(requested, isEmpty);
  });

  test('a low quality copy is enough with mobile data', () async {
    network = const [ConnectivityResult.mobile];
    await save(length: 40);

    controller.preloadMetadata(videoId: videoId, title: 'Known title');
    await controller.playAudio(id: videoId);

    expect(handler.files, hasLength(1));
    expect(requested, isEmpty);
  });

  test('over wifi asks for the good one and falls back to the low', () async {
    network = const [ConnectivityResult.wifi];
    await save(length: 40);

    controller.preloadMetadata(videoId: videoId, title: 'Known title');
    await controller.playAudio(id: videoId);

    expect(requested, isNotEmpty);
    expect(handler.files, hasLength(1));
    expect(controller.playbackFailed, isFalse);
  });

  test('a copy that does not open is deleted', () async {
    network = const [ConnectivityResult.none];
    await save(length: 100);
    handler.broken = true;

    controller.preloadMetadata(videoId: videoId, title: 'Known title');
    await controller.playAudio(id: videoId);

    expect(handler.files, hasLength(1));
    expect(await recentAudioFor(videoId), isNull);
    expect(requested, isNotEmpty);
  });

  test('the queue needs no link for a recent song', () async {
    network = const [ConnectivityResult.none];
    await save(length: 100);
    const song = YouTubeSearchSuggestion(
      videoId: videoId,
      displayText: 'Song',
      channelTitle: 'Artist',
      thumbnailUrl: '',
    );
    final resolved = await container.read(autoplayAudioResolverProvider)(song);
    final next = NextTrack(suggestion: song, resolved: resolved);

    expect(requested, isEmpty);
    expect((await controller.queuedTrackFor(next))!.filePath, isNotNull);

    // Si se borra antes de su turno, se pide de nuevo por el camino normal.
    await clearRecentAudio();
    expect(await controller.queuedTrackFor(next), isNull);
  });
}
