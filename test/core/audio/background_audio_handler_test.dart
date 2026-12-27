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
  Map<String, String>? loadedHeaders;
  final positions = StreamController<Duration>.broadcast();
  Duration buffered = Duration.zero;
  final errors = StreamController<ja.PlayerException>.broadcast();

  @override
  Stream<ja.PlayerException> get errorStream => errors.stream;

  @override
  Duration get bufferedPosition => buffered;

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
    if (source is ja.UriAudioSource) {
      loadedUrls.add(source.uri.toString());
      loadedHeaders = source.headers;
    }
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

/// Simula la playlist nativa: guarda lo encolado y deja pasar de pista.
class QueueTestPlayer extends TestPlayer {
  final indexes = StreamController<int?>.broadcast();
  final sources = <ja.IndexedAudioSource>[];
  Completer<void>? trimGate;
  int? index;

  @override
  Stream<int?> get currentIndexStream => indexes.stream;
  @override
  int? get currentIndex => index;
  @override
  List<ja.IndexedAudioSource> get sequence => List.unmodifiable(sources);

  @override
  Future<Duration?> setAudioSources(
    List<ja.AudioSource> sources, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
    ja.ShuffleOrder? shuffleOrder,
  }) async {
    this.sources
      ..clear()
      ..add(sources.single as ja.IndexedAudioSource);
    index = 0;
    return super.setAudioSources(sources, initialPosition: initialPosition);
  }

  @override
  Future<void> addAudioSource(ja.AudioSource source) async {
    sources.add(source as ja.IndexedAudioSource);
  }

  @override
  Future<void> removeAudioSourceRange(int start, int end) async {
    await trimGate?.future;
    sources.removeRange(start, end);
    index = index! - (end - start);
  }

  final seeks = <(Duration?, int?)>[];
  bool testPlaying = true;
  ja.ProcessingState? testState;

  @override
  bool get playing => testPlaying;
  @override
  ja.ProcessingState get processingState => testState ?? super.processingState;
  @override
  Future<void> seek(Duration? position, {int? index}) async {
    seeks.add((position, index));
  }

  @override
  Future<void> pause() async => testPlaying = false;

  /// El reproductor nativo termina la pista actual y pasa a la siguiente.
  void advance() {
    index = index! + 1;
    indexes.add(index);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('asks YouTube for a range so it does not throttle the song', () async {
    final player = TestPlayer();
    final handler = FlowAudioHandler(audioPlayer: player);
    addTearDown(handler.dispose);

    Future<Map<String, String>?> headersFor(String url) async {
      await handler.playUrl(
        url: url,
        id: url,
        title: 'Song',
        artist: 'Artist',
        requestHeaders: const {'accept': '*/*'},
      );
      return player.loadedHeaders;
    }

    expect(await headersFor('https://rr1.googlevideo.com/videoplayback'), {
      'accept': '*/*',
      'Range': 'bytes=0-',
    });
    expect(await headersFor('https://radio.test/live'), {'accept': '*/*'});
  });

  test('a song counts as listened only for what really sounded', () async {
    final player = QueueTestPlayer();
    final handler = FlowAudioHandler(audioPlayer: player);
    addTearDown(handler.dispose);
    final listened = <String>[];
    handler.onListened = listened.add;

    Future<void> hear(int from, int to) async {
      for (var second = from; second <= to; second++) {
        player.positions.add(Duration(seconds: second));
        await Future<void>.delayed(Duration.zero);
      }
    }

    Future<void> play(String id, Duration duration) => handler.playUrl(
      url: 'https://audio.test/$id',
      id: id,
      title: 'Song',
      artist: 'Artist',
      canonicalDuration: duration,
    );

    await play('long', const Duration(minutes: 3));
    await hear(0, 10);
    await hear(120, 139);
    expect(listened, isEmpty);
    await hear(140, 160);
    expect(listened, ['long']);

    await play('short', const Duration(seconds: 20));
    await hear(0, 9);
    expect(listened, ['long']);
    await hear(10, 12);
    expect(listened, ['long', 'short']);
  });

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

    test(
      'reloads the original HLS master if the cellular variant stalls',
      () async {
        final player = TestPlayer();
        final handler = FlowAudioHandler(
          audioPlayer: player,
          stallTimeout: const Duration(milliseconds: 100),
          stallCheckInterval: const Duration(milliseconds: 10),
        );
        addTearDown(player.positions.close);
        addTearDown(handler.dispose);
        handler.setSmoothTransitions(false);
        await handler.playUrl(
          url: 'https://station.test/low',
          retryUrl: 'https://station.test/master',
          mimeType: 'application/vnd.apple.mpegurl',
          id: 'station',
          title: 'Station',
          artist: '',
        );
        await Future<void>.delayed(const Duration(milliseconds: 170));
        expect(player.loadedUrls.take(2), [
          'https://station.test/low',
          'https://station.test/master',
        ]);
      },
    );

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

    test('shows loading while a failed load waits for its retry', () async {
      final player = TestPlayer();
      final handler = FlowAudioHandler(
        audioPlayer: player,
        stallTimeout: const Duration(milliseconds: 20),
        stallCheckInterval: const Duration(milliseconds: 5),
      );
      addTearDown(player.positions.close);
      addTearDown(handler.dispose);
      handler.setSmoothTransitions(false);
      final link = Completer<QueuedTrack?>();
      handler.refreshStalledTrack = (_) => link.future;
      await handler.playUrl(
        url: 'https://example.com/a.mp3',
        id: 'a',
        title: 'A',
        artist: '',
      );
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final states = handler.playbackState;
      expect(states.value.processingState, AudioProcessingState.loading);

      await handler.stop();
      expect(states.value.processingState, AudioProcessingState.idle);
      link.complete(null);
    });

    group('on a weak network', () {
      late TestPlayer player;
      late FlowAudioHandler handler;
      late int attempts;

      Future<void> start() async {
        player = TestPlayer();
        handler = FlowAudioHandler(
          audioPlayer: player,
          stallTimeout: const Duration(milliseconds: 100),
          stallCheckInterval: const Duration(milliseconds: 10),
        );
        addTearDown(player.positions.close);
        addTearDown(handler.dispose);
        handler.setSmoothTransitions(false);
        attempts = 0;
        handler.refreshStalledTrack = (id) async => fresh(id, ++attempts);
      }

      Future<void> play() => handler.playUrl(
        url: 'https://example.com/a.mp3',
        id: 'a',
        title: 'A',
        artist: '',
      );
      Future<void> wait(int ms) =>
          Future<void>.delayed(Duration(milliseconds: ms));

      test('a slow download that advances is not restarted', () async {
        await start();
        await play();
        for (var i = 0; i < 8; i++) {
          player.buffered += const Duration(milliseconds: 100);
          await wait(40);
        }
        expect(attempts, 0);

        // Deja de avanzar: ahora si se reemplaza.
        await wait(160);
        expect(attempts, 1);
      });

      test('a download that crawls forever is eventually replaced', () async {
        await start();
        await play();
        for (var i = 0; i < 20; i++) {
          player.buffered += const Duration(milliseconds: 1);
          await wait(40);
        }
        expect(attempts, 1);
      });

      test('a quick failure does not burn every retry at once', () async {
        await start();
        await play();
        // La pista ya sonaba y la conexion rechaza todo.
        handler.markCurrentStarted();
        for (var i = 0; i < 5; i++) {
          player.errors.add(ja.PlayerException(-1, 'refused', 0));
          await wait(8);
        }
        expect(attempts, 1);
        await wait(130);
        expect(attempts, 2);
      });

      test('unplugging the headphones stops a pending song', () async {
        await start();
        await play();
        handler.systemPaused();
        await handler.handleNetworkChange();
        await wait(250);
        expect(attempts, 0);
      });

      test('a call holds a pending song until it ends', () async {
        await start();
        await play();
        handler.systemInterrupted(true);
        await handler.handleNetworkChange();
        await wait(250);
        expect(attempts, 0);

        handler.systemInterrupted(false);
        await wait(160);
        expect(attempts, 1);
      });

      test('pausing while it waits stops the loading sign', () async {
        await start();
        handler.isOffline = () async => true;
        await play();
        await wait(150);
        final state = handler.playbackState;
        expect(state.value.processingState, AudioProcessingState.loading);

        await handler.pause();
        expect(state.value.processingState, AudioProcessingState.ready);

        // Al reanudar se pide enseguida.
        handler.isOffline = () async => false;
        await handler.play();
        await wait(20);
        expect(attempts, 1);
      });

      test('waits for the network without spending retries', () async {
        await start();
        var offline = true;
        final errors = <Object>[];
        handler.isOffline = () async => offline;
        handler.onPlaybackError = (error) async => errors.add(error);
        await play();
        await wait(600);
        expect(attempts, 0);
        expect(errors, isEmpty);
        expect(
          handler.playbackState.value.processingState,
          AudioProcessingState.loading,
        );

        // Al volver la red no espera al siguiente intento.
        offline = false;
        await handler.handleNetworkChange();
        expect(attempts, 1);
        expect(player.loadedUrls.last, 'https://example.com/a-1.mp3');
      });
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

  group('native auto-advance', () {
    QueuedTrack track(String id, [int attempt = 0]) => QueuedTrack(
      id: id,
      title: id.toUpperCase(),
      artist: 'Artist',
      url: 'https://example.com/$id-$attempt.mp3',
    );

    Future<(QueueTestPlayer, FlowAudioHandler)> playWithNext({
      Duration stallTimeout = const Duration(seconds: 10),
    }) async {
      final player = QueueTestPlayer();
      final handler = FlowAudioHandler(
        audioPlayer: player,
        stallTimeout: stallTimeout,
        stallCheckInterval: const Duration(milliseconds: 10),
      );
      handler.setSmoothTransitions(false);
      handler.prepareNextTrack = (id) async => id == 'a' ? track('b') : null;
      await handler.playUrl(
        url: 'https://example.com/a-0.mp3',
        id: 'a',
        title: 'A',
        artist: 'Artist',
      );
      await pumpEventQueue();
      expect(handler.queuedNextId, 'b');
      return (player, handler);
    }

    test(
      'the app adopts the next track before the playlist is trimmed',
      () async {
        final (player, handler) = await playWithNext();
        player.trimGate = Completer<void>();
        final adopted = <String>[];
        handler.onAutoAdvanced = (id) async => adopted.add(id);

        player.advance();
        await pumpEventQueue();

        expect(handler.mediaItem.value?.id, 'b');
        expect(adopted, ['b']);
        player.trimGate!.complete();
        await handler.dispose();
        await player.positions.close();
      },
    );

    test('a stalled next track reloads itself, not the finished one', () async {
      final (player, handler) = await playWithNext(
        stallTimeout: const Duration(milliseconds: 60),
      );
      final refreshed = <String>[];
      handler.refreshStalledTrack = (id) async {
        refreshed.add(id);
        return track(id, refreshed.length);
      };

      player.advance();
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(refreshed, isNotEmpty);
      expect(refreshed.toSet(), {'b'});
      expect(player.loaded.last, 'b');
      await handler.dispose();
      await player.positions.close();
    });
    test('a track that ends without notice syncs to the queued one', () async {
      final player = QueueTestPlayer()..testState = ja.ProcessingState.ready;
      final handler = FlowAudioHandler(
        audioPlayer: player,
        silentEndGrace: const Duration(milliseconds: 40),
      );
      handler.setSmoothTransitions(false);
      handler.prepareNextTrack = (id) async => id == 'a' ? track('b') : null;
      await handler.playUrl(
        url: 'https://example.com/a-0.mp3',
        id: 'a',
        title: 'A',
        artist: 'Artist',
      );
      await pumpEventQueue();

      // iOS ya suena la siguiente, pero la pista vieja sigue en su final.
      player.positions.add(const Duration(seconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      player.positions.add(const Duration(seconds: 10));
      await pumpEventQueue();

      expect(player.seeks, hasLength(1));
      expect(player.seeks.single.$2, 1);
      await handler.dispose();
      await player.positions.close();
    });

    test('a last track that ends without notice completes', () async {
      final player = QueueTestPlayer()..testState = ja.ProcessingState.ready;
      final handler = FlowAudioHandler(
        audioPlayer: player,
        silentEndGrace: const Duration(milliseconds: 40),
      );
      handler.setSmoothTransitions(false);
      var completed = 0;
      handler.onTrackComplete = () async => completed++;
      await handler.playUrl(
        url: 'https://example.com/a-0.mp3',
        id: 'a',
        title: 'A',
        artist: 'Artist',
      );
      await pumpEventQueue();

      player.positions.add(const Duration(seconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      player.positions.add(const Duration(seconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(player.seeks, isEmpty);
      expect(completed, 1);
      await handler.dispose();
      await player.positions.close();
    });

    test('a paused track at its end is left alone', () async {
      final player = QueueTestPlayer()
        ..testPlaying = false
        ..testState = ja.ProcessingState.ready;
      final handler = FlowAudioHandler(
        audioPlayer: player,
        silentEndGrace: const Duration(milliseconds: 40),
      );
      var completed = 0;
      handler.onTrackComplete = () async => completed++;
      await handler.playUrl(
        url: 'https://example.com/a-0.mp3',
        id: 'a',
        title: 'A',
        artist: 'Artist',
      );
      await pumpEventQueue();

      player.positions.add(const Duration(seconds: 10));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      player.positions.add(const Duration(seconds: 10));
      await pumpEventQueue();

      expect(player.seeks, isEmpty);
      expect(completed, 0);
      await handler.dispose();
      await player.positions.close();
    });
  });
}
