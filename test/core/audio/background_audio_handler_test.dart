import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart' as ja;

class TestPlayer extends ja.AudioPlayer {
  double testVolume = 1;
  Completer<void>? volumeGate;
  final loaded = <String>[];
  final loadedUrls = <String>[];
  final positions = StreamController<Duration>.broadcast();

  @override
  Duration? get duration => const Duration(seconds: 10);
  @override
  Stream<Duration> createPositionStream({
    int steps = 800,
    Duration minPeriod = const Duration(milliseconds: 200),
    Duration maxPeriod = const Duration(milliseconds: 200),
  }) => positions.stream;
  @override
  Future<Duration?> setAudioSources(
    List<ja.AudioSource> sources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ja.ShuffleOrder? shuffleOrder,
  }) async {
    final source = sources.single as ja.IndexedAudioSource;
    loaded.add(source.tag.id as String);
    if (source is ja.UriAudioSource) loadedUrls.add(source.uri.toString());
    return duration;
  }

  @override
  Future<void> addAudioSource(ja.AudioSource source) async {}
  @override
  Future<void> play() async {}

  @override
  Future<void> setVolume(double volume) async {
    final gate = volumeGate;
    volumeGate = null;
    if (gate != null) await gate.future;
    testVolume = volume;
  }

  @override
  double get volume => testVolume;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'an old load cannot replace the last selection after delayed volume setup',
    () async {
      final player = TestPlayer();
      final handler = FlowAudioHandler(audioPlayer: player);
      handler.setSmoothTransitions(false);
      await Future<void>.delayed(Duration.zero);
      final gate = Completer<void>();
      player.volumeGate = gate;
      final old = handler.playUrl(
        url: 'https://example.com/a.mp3',
        id: 'old',
        title: 'Old',
        artist: 'Artist',
      );
      await Future<void>.delayed(Duration.zero);
      await handler.playUrl(
        url: 'https://example.com/b.mp3',
        id: 'latest',
        title: 'Latest',
        artist: 'Artist',
      );
      gate.complete();
      await old;
      expect(player.loaded, ['latest']);
      expect(handler.mediaItem.value?.id, 'latest');
      await handler.dispose();
      await player.positions.close();
    },
  );

  test(
    'late native preparation cancels an active fade in another section',
    () async {
      final player = TestPlayer();
      final handler = FlowAudioHandler(audioPlayer: player);
      final next = Completer<QueuedTrack?>();
      handler.prepareNextTrack = (_) => next.future;
      await handler.playUrl(
        url: 'https://example.com/a.mp3',
        id: 'a',
        title: 'A',
        artist: 'Artist',
        canonicalDuration: const Duration(seconds: 10),
      );
      await Future<void>.delayed(const Duration(milliseconds: 800));
      player.positions.add(const Duration(seconds: 9));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(player.volume, lessThan(1));
      next.complete(
        const QueuedTrack(
          id: 'b',
          title: 'B',
          artist: 'Artist',
          url: 'https://example.com/b.mp3',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      expect(player.volume, 1);
      await handler.dispose();
      await player.positions.close();
    },
  );

  test('leaving the fade-out window restores audible volume', () async {
    final player = TestPlayer();
    final handler = FlowAudioHandler(audioPlayer: player);
    handler.prepareNextTrack = (_) async => null;
    await handler.playUrl(
      url: 'https://example.com/a.mp3',
      id: 'a',
      title: 'A',
      artist: 'Artist',
      canonicalDuration: const Duration(seconds: 10),
    );
    await Future<void>.delayed(const Duration(milliseconds: 800));
    player.positions.add(const Duration(seconds: 9));
    await Future<void>.delayed(const Duration(milliseconds: 1200));
    expect(player.volume, 0);
    // El audio sigue mas alla de la duracion nativa estimada.
    player.positions.add(const Duration(seconds: 11));
    await Future<void>.delayed(Duration.zero);
    expect(player.volume, 1);
    await handler.dispose();
    await player.positions.close();
  });

  test('background entry cancels a fade and restores audible volume', () async {
    final player = TestPlayer();
    final handler = FlowAudioHandler(audioPlayer: player);
    await player.setVolume(0);
    await handler.setAppInBackground(true);
    expect(player.volume, 1);
    handler.setSmoothTransitions(true);
    await Future<void>.delayed(Duration.zero);
    expect(player.volume, 1);
    await handler.setAppInBackground(false);
    expect(player.volume, 1);
    await handler.dispose();
    await player.positions.close();
  });

  test('fades and track changes keep the volume the user chose', () async {
    final player = TestPlayer();
    final handler = FlowAudioHandler(audioPlayer: player);
    handler.setSmoothTransitions(false);
    await handler.player.setVolume(0.5);
    expect(player.volume, 0.5);
    await handler.playUrl(
      url: 'https://example.com/a.mp3',
      id: 'a',
      title: 'A',
      artist: 'Artist',
    );
    expect(player.volume, 0.5);
    await handler.setAppInBackground(true);
    expect(player.volume, 0.5);
    await handler.player.setVolume(0);
    expect(player.volume, 0);
    await handler.dispose();
    await player.positions.close();
  });

  group('stalled network audio', () {
    QueuedTrack fresh(String id, int attempt) => QueuedTrack(
      id: id,
      title: 'A',
      artist: 'Artist',
      url: 'https://example.com/a-$attempt.mp3',
    );

    test('reloads with a fresh link while the audio never loads', () async {
      final player = TestPlayer();
      final handler = FlowAudioHandler(
        audioPlayer: player,
        stallTimeout: const Duration(milliseconds: 120),
        stallCheckInterval: const Duration(milliseconds: 20),
      );
      handler.setSmoothTransitions(false);
      var attempts = 0;
      handler.refreshStalledTrack = (id) async => fresh(id, ++attempts);
      await handler.playUrl(
        url: 'https://example.com/a.mp3',
        id: 'a',
        title: 'A',
        artist: 'Artist',
      );
      await Future<void>.delayed(const Duration(milliseconds: 220));
      expect(attempts, 1);
      expect(player.loadedUrls, [
        'https://example.com/a.mp3',
        'https://example.com/a-1.mp3',
      ]);
      await handler.dispose();
      await player.positions.close();
    });

    test('reports an error after the last retry instead of hanging', () async {
      final player = TestPlayer();
      final handler = FlowAudioHandler(
        audioPlayer: player,
        stallTimeout: const Duration(milliseconds: 60),
        stallCheckInterval: const Duration(milliseconds: 10),
      );
      handler.setSmoothTransitions(false);
      var attempts = 0;
      handler.refreshStalledTrack = (id) async => fresh(id, ++attempts);
      await handler.playUrl(
        url: 'https://example.com/a.mp3',
        id: 'a',
        title: 'A',
        artist: 'Artist',
      );
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(attempts, FlowAudioHandler.maxStallRetries);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.error,
      );
      await handler.dispose();
      await player.positions.close();
    });

    test('a paused track is not treated as stalled', () async {
      final player = TestPlayer();
      final handler = FlowAudioHandler(
        audioPlayer: player,
        stallTimeout: const Duration(milliseconds: 60),
        stallCheckInterval: const Duration(milliseconds: 10),
      );
      handler.setSmoothTransitions(false);
      var attempts = 0;
      handler.refreshStalledTrack = (id) async => fresh(id, ++attempts);
      await handler.playUrl(
        url: 'https://example.com/a.mp3',
        id: 'a',
        title: 'A',
        artist: 'Artist',
      );
      await handler.pause();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(attempts, 0);
      await handler.dispose();
      await player.positions.close();
    });
  });
}
