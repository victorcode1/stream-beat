import 'package:flow_music/features/history/data/playback_history_entry.dart';
import 'package:flow_music/features/home/presentation/widgets/home_suggestions.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_catalog_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../home_suggestions_fakes.dart';

// Sin EasyLocalization, `tr()` devuelve la clave.
final _notice = find.text('yt_load_error');
final _retry = find.text('retry');
final _spinner = find.byType(CircularProgressIndicator);

void main() {
  late FakeSuggestionsRepository repository;

  setUp(() => repository = FakeSuggestionsRepository());
  tearDown(Hive.close);

  Future<void> show(
    WidgetTester tester, {
    List<PlaybackHistoryEntry> history = const [],
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...homeOverrides(
            repository: repository,
            network: FakeNetwork(),
            history: history,
          ),
          youtubeMusicHomeProvider.overrideWith((ref) async => const []),
          youtubeMusicMoodsProvider.overrideWith((ref) async => const []),
          youtubeMusicNewReleasesProvider.overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(home: Scaffold(body: HomeSuggestions())),
      ),
    );
  }

  final history = [for (var i = 0; i < 9; i++) played('$i')];

  testWidgets('saved songs are painted on the first frame', (tester) async {
    await openMemoryCache(saved: batch(chart: ['a']));
    await show(tester);

    expect(find.text('Song a'), findsOneWidget);
    expect(_spinner, findsNothing);
  });

  testWidgets('history shows while loading and after an offline failure', (
    tester,
  ) async {
    await openMemoryCache();
    await show(tester, history: history);
    expect(find.text('Played 0'), findsOneWidget);
    expect(_spinner, findsOneWidget);

    repository.failLast();
    await tester.pump();
    await tester.pump();
    expect(find.text('Played 0'), findsOneWidget);
    expect(_notice, findsOneWidget);

    await tester.tap(_retry);
    await tester.pump();
    repository.requests.last.complete(batch(chart: ['a']));
    await tester.pump();
    await tester.pump();
    expect(_notice, findsNothing);
    expect(find.text('Song a'), findsOneWidget);
  });

  testWidgets('without history a failure uses the whole screen', (
    tester,
  ) async {
    await openMemoryCache();
    await show(tester);
    repository.failLast();
    await tester.pump();
    await tester.pump();

    expect(find.text('error'), findsOneWidget);
    expect(_retry, findsOneWidget);
    expect(find.byType(CustomScrollView), findsNothing);
  });

  testWidgets('a manual refresh that fails warns and keeps the songs', (
    tester,
  ) async {
    await openMemoryCache(saved: batch(forYou: ['a']));
    await show(tester);
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    repository.failLast();
    await tester.pump();
    await tester.pump();

    expect(find.widgetWithText(SnackBar, 'yt_load_error'), findsOneWidget);
    expect(find.text('Song a'), findsOneWidget);
  });

  testWidgets('new songs do not move the scroll positions', (tester) async {
    tester.view.physicalSize = const Size(400, 400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await openMemoryCache();
    await show(tester, history: history);

    final page = find.byType(CustomScrollView);
    await tester.drag(page, const Offset(0, -120));
    await tester.pump();
    await tester.drag(find.text('Played 2'), const Offset(-150, 0));
    await tester.pump();
    final before = _offsets(tester);
    expect(before.where((offset) => offset > 0), hasLength(2));

    repository.requests.last.complete(batch(chart: ['a', 'b'], forYou: ['c']));
    await tester.pump();
    await tester.pump();

    expect(_offsets(tester).take(2), before.take(2));
    expect(_spinner, findsNothing);
  });

  testWidgets('desktop also shows the history without suggestions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await openMemoryCache();
    await show(tester, history: [played('0')]);
    repository.failLast();
    await tester.pump();
    await tester.pump();

    expect(find.text('Played 0'), findsOneWidget);
    expect(_notice, findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}

/// Posicion de la pagina y de cada fila, en orden.
List<double> _offsets(WidgetTester tester) => [
  for (final state in tester.stateList<ScrollableState>(
    find.byType(Scrollable),
  ))
    state.position.pixels,
];
