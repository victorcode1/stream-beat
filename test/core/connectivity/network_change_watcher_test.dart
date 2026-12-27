import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flow_music/core/connectivity/network_change_watcher.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const wifi = [ConnectivityResult.wifi];
  const mobile = [ConnectivityResult.mobile];
  const none = [ConnectivityResult.none];

  /// Cambios avisados tras ver [seen], uno detras de otro.
  Future<int> changesAfter(
    List<ConnectionTypes> seen, {
    ConnectionTypes? onResume,
  }) async {
    final events = StreamController<ConnectionTypes>(sync: true);
    var changes = 0;
    final watcher = NetworkChangeWatcher(
      changes: events.stream,
      check: () async => onResume ?? const [],
      onChanged: () => changes++,
      settleTime: const Duration(milliseconds: 5),
    );
    for (final types in seen) {
      events.add(types);
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    if (onResume != null) {
      await watcher.check();
      await Future<void>.delayed(const Duration(milliseconds: 15));
    }
    watcher.dispose();
    await events.close();
    return changes;
  }

  test('the first reading is not a change', () async {
    expect(await changesAfter([wifi, wifi]), 0);
  });

  test('passing from wifi to mobile data is a change', () async {
    expect(await changesAfter([wifi, mobile]), 1);
  });

  test('losing the network waits until it returns', () async {
    expect(await changesAfter([mobile, none]), 0);
    expect(await changesAfter([mobile, none, mobile]), 1);
  });

  test('finds on resume a change made in the background', () async {
    expect(await changesAfter([wifi], onResume: mobile), 1);
    expect(await changesAfter([wifi], onResume: wifi), 0);
  });

  test('tells mobile data apart from wifi', () async {
    expect(await isOnlyMobileData(() async => mobile), isTrue);
    expect(await isOnlyMobileData(() async => [...wifi, ...mobile]), isFalse);
    expect(await isOnlyMobileData(() => throw StateError('no plugin')), false);
  });

  test('only a phone without any network counts as offline', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(await hasNoNetwork(() async => none), isTrue);
    expect(await hasNoNetwork(() async => mobile), isFalse);
    expect(await hasNoNetwork(() => throw StateError('no plugin')), isFalse);
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    expect(await hasNoNetwork(() async => none), isFalse);
    debugDefaultTargetPlatformOverride = null;
  });
}
