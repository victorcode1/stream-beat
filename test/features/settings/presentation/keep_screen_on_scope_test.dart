import 'dart:async';

import 'package:flow_music/features/settings/presentation/controllers/keep_screen_on_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/screen_wake_lock.dart';
import 'package:flow_music/features/settings/presentation/widgets/keep_screen_on_scope.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _TestPreference extends KeepScreenOnController {
  @override
  bool build() => false;

  @override
  Future<void> setEnabled(bool enabled) async {
    state = enabled;
  }
}

void main() {
  testWidgets('respects preference, route visibility and app lifecycle', (
    tester,
  ) async {
    final calls = <bool>[];
    final navigator = GlobalKey<NavigatorState>();
    final container = ProviderContainer(
      overrides: [
        keepScreenOnProvider.overrideWith(_TestPreference.new),
        screenWakeLockProvider.overrideWithValue(
          ScreenWakeLock((enabled) async => calls.add(enabled)),
        ),
      ],
    );
    addTearDown(container.dispose);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorKey: navigator,
          home: const KeepScreenOnScope(child: Scaffold()),
        ),
      ),
    );
    expect(calls, isEmpty);

    await container.read(keepScreenOnProvider.notifier).setEnabled(true);
    await tester.pump();
    expect(calls, [true]);

    unawaited(
      navigator.currentState!.push<void>(
        MaterialPageRoute(builder: (_) => const Scaffold()),
      ),
    );
    await tester.pumpAndSettle();
    expect(calls, [true, false]);

    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    expect(calls, [true, false, true]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(calls, [true, false, true, false]);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(calls, [true, false, true, false, true]);

    await tester.pumpWidget(const SizedBox.shrink());
    expect(calls, [true, false, true, false, true, false]);
  });

  test('releases the lock when the route closes during activation', () async {
    final activation = Completer<void>();
    final calls = <bool>[];
    final wakeLock = ScreenWakeLock((enabled) {
      calls.add(enabled);
      return enabled ? activation.future : Future.value();
    });
    final owner = Object();

    wakeLock.request(owner, enabled: true);
    await Future<void>.delayed(Duration.zero);
    expect(calls, [true]);

    wakeLock.request(owner, enabled: false);
    activation.complete();
    await Future<void>.delayed(Duration.zero);
    expect(calls, [true, false]);
  });
}
