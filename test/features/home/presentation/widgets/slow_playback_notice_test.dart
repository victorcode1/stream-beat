import 'dart:async';

import 'package:flow_music/core/connectivity/internet_status_provider.dart';
import 'package:flow_music/features/home/presentation/providers/slow_playback_provider.dart';
import 'package:flow_music/features/home/presentation/widgets/slow_playback_notice.dart';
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
}

final _notice = find.byIcon(Icons.hourglass_bottom_rounded);

class _Playback {
  _Playback(this.tester);

  final WidgetTester tester;
  final internet = StreamController<InternetStatus>.broadcast();
  final waiting = StreamController<bool>.broadcast();
  final item = StreamController<String?>.broadcast();

  static Future<_Playback> mount(WidgetTester tester) async {
    final playback = _Playback(tester);
    addTearDown(playback.internet.close);
    addTearDown(playback.waiting.close);
    addTearDown(playback.item.close);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          internetStatusProvider.overrideWith((_) => playback.internet.stream),
          networkAudioIdProvider.overrideWith((_) => playback.item.stream),
          audioWaitingProvider.overrideWith((_) => playback.waiting.stream),
        ],
        child: const MaterialApp(home: Scaffold(body: SlowPlaybackNotice())),
      ),
    );
    await playback.update(connection: InternetStatus.online);
    return playback;
  }

  Future<void> update({
    InternetStatus? connection,
    String? id,
    bool? waiting,
    bool local = false,
  }) async {
    if (connection != null) internet.add(connection);
    if (id != null || local) item.add(id);
    if (waiting != null) this.waiting.add(waiting);
    await tester.pump();
    await tester.pump();
  }
}
