import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flow_music/features/history/data/playback_history_entry.dart';
import 'package:flow_music/features/home/data/home_suggestions_cache.dart';
import 'package:flow_music/features/home/data/home_suggestions_repository.dart';
import 'package:flow_music/features/home/presentation/providers/home_suggestions_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../../home_suggestions_fakes.dart';

const _stale = Duration(hours: 2);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeSuggestionsRepository repository;
  late FakeNetwork network;

  setUp(() {
    repository = FakeSuggestionsRepository();
    network = FakeNetwork();
  });
  tearDown(Hive.close);

  ProviderContainer open({List<PlaybackHistoryEntry> history = const []}) {
    final container = ProviderContainer(
      overrides: homeOverrides(
        repository: repository,
        network: network,
        history: history,
      ),
    );
    addTearDown(container.dispose);
    container.listen(homeSuggestionsProvider, (_, _) {});
    return container;
  }

  HomeSuggestionsResult? shown(ProviderContainer container) =>
      container.read(homeSuggestionsProvider).value;
  HomeSuggestionsResult saved() => const HomeSuggestionsCache().read()!.result;

  test('the saved batch is there on the first read, without loading', () async {
    await openMemoryCache(saved: batch(chart: ['a']));
    final container = open();

    final state = container.read(homeSuggestionsProvider);
    expect(state.isLoading, isFalse);
    expect(idsOf(state.requireValue.chart), ['a']);
    expect(repository.requests, isEmpty);
  });

  test('a failed renewal keeps the saved batch on screen and disk', () async {
    await openMemoryCache(
      saved: batch(chart: ['a']),
      age: _stale,
    );
    final container = open();
    expect(repository.requests, hasLength(1));

    repository.failLast();
    await pumpEventQueue();

    expect(container.read(homeSuggestionsProvider).hasError, isFalse);
    expect(idsOf(shown(container)!.chart), ['a']);
    expect(idsOf(saved().chart), ['a']);
  });

  test('refresh reports whether the batch could be renewed', () async {
    await openMemoryCache(saved: batch(chart: ['a']));
    final container = open();
    final notifier = container.read(homeSuggestionsProvider.notifier);

    final failed = notifier.refresh();
    repository.failLast();
    expect(await failed, isFalse);

    final renewed = notifier.refresh();
    repository.requests.last.complete(batch(chart: ['b']));
    expect(await renewed, isTrue);
    await pumpEventQueue();
    expect(idsOf(shown(container)!.chart), ['b']);
    expect(idsOf(saved().chart), ['b']);
  });

  test('without anything saved, a failure is an error', () async {
    await openMemoryCache();
    final container = open();

    repository.failLast();
    await pumpEventQueue();

    expect(container.read(homeSuggestionsProvider).hasError, isTrue);
  });

  for (final (name, bad) in [
    ('empty', batch()),
    ('generic', batch(suggestions: ['generic'])),
  ]) {
    test('an $name result does not replace a good batch', () async {
      await openMemoryCache(saved: batch(chart: ['a']));
      final container = open();
      final refresh = container
          .read(homeSuggestionsProvider.notifier)
          .refresh();
      repository.requests.last.complete(bad);

      expect(await refresh, isFalse);
      await pumpEventQueue();
      expect(idsOf(shown(container)!.suggestions), ['a']);
      expect(idsOf(saved().suggestions), ['a']);
    });
  }

  test('a partial result keeps the section it lacks and stays stale', () async {
    await openMemoryCache(
      saved: batch(chart: ['a', 'b'], forYou: ['x']),
      age: _stale,
    );
    final container = open(history: [played('seed')]);
    repository.requests.last.complete(batch(forYou: ['y']));
    await pumpEventQueue();

    final result = shown(container)!;
    expect(idsOf(result.chart), ['a', 'b']);
    expect(idsOf(result.forYou), ['y']);
    expect(idsOf(result.suggestions), ['y', 'x', 'a']);
    expect(const HomeSuggestionsCache().read()!.isStale, isTrue);
  });

  test('without history an empty «for you» is not a partial result', () async {
    await openMemoryCache(
      saved: batch(chart: ['a'], forYou: ['x']),
      age: _stale,
    );
    final container = open();
    repository.requests.last.complete(batch(chart: ['b']));
    await pumpEventQueue();

    expect(shown(container)!.forYou, isEmpty);
    expect(const HomeSuggestionsCache().read()!.isStale, isFalse);
  });

  test(
    'an old request that arrives late does not replace a newer one',
    () async {
      await openMemoryCache(
        saved: batch(chart: ['a']),
        age: _stale,
      );
      final container = open();
      final refresh = container
          .read(homeSuggestionsProvider.notifier)
          .refresh();
      repository.requests[1].complete(batch(chart: ['new']));
      await refresh;
      repository.requests[0].complete(batch(chart: ['old']));
      await pumpEventQueue();

      expect(idsOf(shown(container)!.chart), ['new']);
      expect(idsOf(saved().chart), ['new']);
    },
  );

  Future<void> reconnect() async {
    await pumpEventQueue();
    network.change(ConnectivityResult.wifi);
    await Future<void>.delayed(const Duration(milliseconds: 1100));
  }

  test('a stale batch is renewed when the network returns', () async {
    network.current = const [ConnectivityResult.none];
    await openMemoryCache(
      saved: batch(chart: ['a']),
      age: _stale,
    );
    final container = open();
    repository.failLast();
    await reconnect();

    expect(repository.requests, hasLength(2));
    repository.requests.last.complete(batch(chart: ['b']));
    await pumpEventQueue();
    expect(idsOf(shown(container)!.chart), ['b']);
  });

  test('a recent batch is left alone when the network returns', () async {
    network.current = const [ConnectivityResult.none];
    await openMemoryCache(saved: batch(chart: ['a']));
    open();
    await reconnect();

    expect(repository.requests, isEmpty);
  });
}
