import 'dart:async';

import 'package:flow_music/core/connectivity/internet_status_provider.dart';
import 'package:flow_music/features/home/presentation/providers/slow_playback_provider.dart';
import 'package:flow_music/features/home/presentation/widgets/slow_playback_notice.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:internet_connection_monitor/internet_connection_monitor.dart';

void main() {
  testWidgets('warns after five seconds and hides when audio starts', (
    tester,
  ) async {
    final playback = await _Playback.mount(tester);
    await playback.update(id: 'radio', waiting: true);
    await tester.pump(const Duration(milliseconds: 4999));
    expect(_notice, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(_notice, findsOneWidget);

    await playback.update(waiting: false);
    expect(_notice, findsNothing);
  });

  testWidgets('starts a fresh delay when the selected source changes', (
    tester,
  ) async {
    final playback = await _Playback.mount(tester);
    await playback.update(id: 'first', waiting: true);
    await tester.pump(const Duration(seconds: 4));
    await playback.update(id: 'second');
    await tester.pump(const Duration(seconds: 1));
    expect(_notice, findsNothing);
    await tester.pump(const Duration(seconds: 4));
    expect(_notice, findsOneWidget);
  });

  testWidgets('hides when offline and stays hidden for local files', (
    tester,
  ) async {
    final playback = await _Playback.mount(tester);
    await playback.update(id: 'radio', waiting: true);
    await tester.pump(const Duration(seconds: 5));
    expect(_notice, findsOneWidget);

    await playback.update(connection: InternetStatus.offline);
    expect(_notice, findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(_notice, findsNothing);

    await playback.update(connection: InternetStatus.online);
    await playback.update(id: 'radio', waiting: true);
    await tester.pump(const Duration(seconds: 5));
    expect(_notice, findsOneWidget);

    await playback.update(local: true);
    expect(_notice, findsNothing);
    await tester.pump(const Duration(seconds: 5));
    expect(_notice, findsNothing);
  });

  testWidgets('counts from the tap, through the link search and the load', (
    tester,
  ) async {
    final playback = await _Playback.mount(tester);
    // El reproductor aun tiene la cancion anterior.
    await playback.update(id: 'old', sourceId: 'old', waiting: false);
    await playback.request('new');
    await playback.stopPlayer();
    await tester.pump(const Duration(seconds: 3));
    await playback.update(id: 'new', sourceId: 'new', waiting: true);
    await tester.pump(const Duration(milliseconds: 1999));
    expect(_notice, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(_notice, findsOneWidget);

    await playback.finishRequest();
    expect(_notice, findsOneWidget);
    await playback.update(waiting: false);
    expect(_notice, findsNothing);
  });

  testWidgets('restarts when another song is chosen during the search', (
    tester,
  ) async {
    final playback = await _Playback.mount(tester);
    await playback.request('first');
    await tester.pump(const Duration(seconds: 4));
    await playback.request('second');
    await tester.pump(const Duration(milliseconds: 4999));
    expect(_notice, findsNothing);
    await tester.pump(const Duration(milliseconds: 1));
    expect(_notice, findsOneWidget);
  });

  testWidgets('counts again when the same song is retried after a failure', (
    tester,
  ) async {
    final playback = await _Playback.mount(tester);
    await playback.update(id: 'song', waiting: false);
    await playback.request('song');
    await tester.pump(const Duration(seconds: 5));
    expect(_notice, findsOneWidget);
  });

  testWidgets('does not warn when paused before the request finishes', (
    tester,
  ) async {
    final playback = await _Playback.mount(tester);
    await playback.request('song');
    await playback.update(id: 'song', sourceId: 'song', waiting: true);
    await tester.pump(const Duration(seconds: 4));
    await playback.update(waiting: false);
    await tester.pump(const Duration(seconds: 6));
    expect(_notice, findsNothing);
  });

  testWidgets('does not warn about a link search while offline', (
    tester,
  ) async {
    final playback = await _Playback.mount(tester);
    await playback.update(connection: InternetStatus.offline);
    await playback.request('song');
    await tester.pump(const Duration(seconds: 6));
    expect(_notice, findsNothing);
  });

  testWidgets('does not warn while a local copy or a video opens', (
    tester,
  ) async {
    final playback = await _Playback.mount(tester);
    await playback.request('saved', offlineCopy: true);
    await tester.pump(const Duration(seconds: 6));
    expect(_notice, findsNothing);

    await playback.request('clip', mode: PlaybackMode.video);
    await tester.pump(const Duration(seconds: 6));
    expect(_notice, findsNothing);

    // Copia en cache: solo se sabe que es local al llegar al reproductor.
    await playback.request('cached');
    await playback.update(local: true, sourceId: 'cached', waiting: true);
    await tester.pump(const Duration(seconds: 6));
    expect(_notice, findsNothing);
  });
}

final _notice = find.byIcon(Icons.hourglass_bottom_rounded);

class _FakeSong extends SongController {
  _FakeSong({required super.ref});

  bool loading = false;
  String? videoId;
  PlaybackMode mode = PlaybackMode.audio;
  bool offlineCopy = false;

  @override
  bool get isLoading => loading;

  @override
  String? get currentVideoId => videoId;

  @override
  PlaybackMode get currentMode => mode;

  @override
  bool get hasOfflineCurrentAudio => offlineCopy;

  void changed() => notifyListeners();
}

class _Playback {
  _Playback(this.tester);

  final WidgetTester tester;
  final internet = StreamController<InternetStatus>.broadcast();
  final item = StreamController<String?>.broadcast();
  final source = StreamController<PlayerSource>.broadcast();
  PlayerSource _source = (id: null, waiting: false);
  late final _FakeSong song;

  static Future<_Playback> mount(WidgetTester tester) async {
    final playback = _Playback(tester);
    addTearDown(playback.internet.close);
    addTearDown(playback.item.close);
    addTearDown(playback.source.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          internetStatusProvider.overrideWith((_) => playback.internet.stream),
          networkAudioIdProvider.overrideWith((_) => playback.item.stream),
          playerSourceProvider.overrideWith((_) => playback.source.stream),
          songController.overrideWith(
            (ref) => playback.song = _FakeSong(ref: ref),
          ),
        ],
        child: const MaterialApp(home: Scaffold(body: SlowPlaybackNotice())),
      ),
    );
    await playback.update(connection: InternetStatus.online);
    return playback;
  }

  /// El usuario toca una cancion y la app empieza a buscar su enlace.
  Future<void> request(
    String videoId, {
    PlaybackMode mode = PlaybackMode.audio,
    bool offlineCopy = false,
  }) async {
    song
      ..loading = true
      ..videoId = videoId
      ..mode = mode
      ..offlineCopy = offlineCopy
      ..changed();
    await tester.pump();
  }

  Future<void> finishRequest() async {
    song
      ..loading = false
      ..changed();
    await tester.pump();
  }

  Future<void> stopPlayer() async {
    source.add(_source = (id: null, waiting: false));
    await tester.pump();
    await tester.pump();
  }

  Future<void> update({
    InternetStatus? connection,
    String? id,
    String? sourceId,
    bool? waiting,
    bool local = false,
  }) async {
    if (connection != null) internet.add(connection);
    if (id != null || local) item.add(id);
    if (sourceId != null || waiting != null) {
      _source = (
        id: sourceId ?? _source.id,
        waiting: waiting ?? _source.waiting,
      );
      source.add(_source);
    }
    await tester.pump();
    await tester.pump();
  }
}
