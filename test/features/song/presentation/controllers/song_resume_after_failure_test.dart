import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/connectivity/network_change_watcher.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/autoplay_queue_controller.dart';
import 'package:flow_music/features/favorites/presentation/controllers/favorite_playback_controller.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/song/presentation/controllers/artist_playback_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Reproductor que conserva la emisora anterior: `play()` la haria sonar.
class _StaleHandler implements FlowAudioHandler {
  int resumed = 0;
  int stops = 0;
  Future<void> Function() onStop = () async {};

  @override
  final mediaItem = BaseAudioHandler().mediaItem;

  @override
  Future<void> play() async => resumed++;

  @override
  Future<void> stop() {
    stops++;
    return onStop();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Anota las canciones que pasan a video, sin abrirlas.
class _VideoSpy extends SongController {
  _VideoSpy({required super.ref});

  final videos = <String>[];

  @override
  Future<void> playVideo({required String id}) async => videos.add(id);
}

class _FakeQueue extends AutoplayQueueController {
  @override
  void enqueue(
    List<YouTubeSearchSuggestion> items,
    int index, {
    bool collection = false,
  }) {}
}

const _song = YouTubeSearchSuggestion(
  videoId: 'song',
  displayText: 'Song',
  channelTitle: 'Artist',
  thumbnailUrl: '',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final handler = _StaleHandler();
  setUpAll(() => flowAudioHandler = handler);

  late ProviderContainer container;
  late SongController controller;

  setUp(() {
    handler
      ..resumed = 0
      ..stops = 0
      ..onStop = () async => throw StateError('no audio');
    container = ProviderContainer(
      overrides: [autoplayQueueControllerProvider.overrideWith(_FakeQueue.new)],
    );
    addTearDown(container.dispose);
    controller = container.read(songController);
  });

  test('a failed song is requested again from an album', () async {
    await controller.playAudio(id: 'song');
    expect(controller.playbackFailed, isTrue);

    await container
        .read(artistPlaybackControllerProvider)
        .play(const [_song], 0, isPlaying: false);

    expect(handler.stops, 2);
    expect(handler.resumed, 0);
  });

  test('a failed song is requested again from favorites', () async {
    await controller.playAudio(id: 'song');

    await container
        .read(favoritePlaybackControllerProvider)
        .togglePlayback(isPlaying: false);

    expect(handler.stops, 2);
    expect(handler.resumed, 0);
  });

  test('a paused song resumes without being requested again', () async {
    controller.preloadMetadata(videoId: 'song');

    await controller.resumePlayback();

    expect(handler.stops, 0);
    expect(handler.resumed, 1);
  });

  test('a song still loading does not resume the previous audio', () async {
    final stopped = Completer<void>();
    handler.onStop = () => stopped.future;
    final loading = controller.playAudio(id: 'song');
    await pumpEventQueue();

    await controller.resumePlayback();

    expect(handler.resumed, 0);
    stopped.completeError(StateError('no audio'));
    await loading;
  });

  for (final (network, usesVideo) in [
    (ConnectivityResult.mobile, false),
    (ConnectivityResult.wifi, true),
  ]) {
    test('failed audio on ${network.name}: video $usesVideo', () async {
      const id = 'dQw4w9WgXcQ';
      final container = ProviderContainer(
        overrides: [
          autoplayQueueControllerProvider.overrideWith(_FakeQueue.new),
          connectionTypesProvider.overrideWithValue(() async => [network]),
          songController.overrideWith((ref) => _VideoSpy(ref: ref)),
        ],
      );
      addTearDown(container.dispose);
      final spy = container.read(songController) as _VideoSpy;
      spy.preloadMetadata(videoId: id, title: 'Song');
      handler.mediaItem.add(const MediaItem(id: id, title: 'Song'));

      await spy.playAsVideoAfterAudioFailure(StateError('stalled'));

      expect(spy.videos, usesVideo ? [id] : isEmpty);
      expect(spy.playbackFailed, !usesVideo);
    });
  }

  test('choosing another song clears the previous failure', () async {
    await controller.playAudio(id: 'song');

    controller.preloadMetadata(videoId: 'other');

    expect(controller.playbackFailed, isFalse);
  });
}
