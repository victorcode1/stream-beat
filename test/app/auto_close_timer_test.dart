import 'package:flow_music/app/auto_close_timer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const minute = Duration(minutes: 1);
  late AutoCloseTimer timer;
  late DateTime now;
  late int timeouts;

  setUp(() {
    now = DateTime(2026);
    timeouts = 0;
    timer = AutoCloseTimer(onTimeout: () => timeouts++, now: () => now);
  });

  tearDown(() => timer.dispose());

  testWidgets('disabled preference never schedules a close', (tester) async {
    timer.updatePlayback(AutoClosePlayback.idle);
    timer.recordInteraction();
    await tester.pump(AutoCloseTimer.timeout);
    expect(timeouts, 0);
  });

  testWidgets('interaction gives idle playback a fresh five minutes', (
    tester,
  ) async {
    timer.setEnabled(true);
    timer.updatePlayback(AutoClosePlayback.idle);
    await tester.pump(minute * 4);
    timer.recordInteraction();

    await tester.pump(minute * 4);
    expect(timeouts, 0);
    await tester.pump(minute);
    expect(timeouts, 1);
  });

  testWidgets('continuous pause expires even with app interaction', (
    tester,
  ) async {
    timer.setEnabled(true);
    timer.updatePlayback(AutoClosePlayback.paused);
    await tester.pump(minute * 4);
    timer.recordInteraction();
    expect(timeouts, 0);

    await tester.pump(minute);
    expect(timeouts, 1);

    timer.updatePlayback(AutoClosePlayback.idle);
    await tester.pump(AutoCloseTimer.timeout);
    expect(timeouts, 1);
  });

  testWidgets('playing or disabling the feature cancels the countdown', (
    tester,
  ) async {
    timer.updatePlayback(AutoClosePlayback.paused);
    timer.setEnabled(true);
    await tester.pump(minute * 4);
    timer.updatePlayback(AutoClosePlayback.active);
    await tester.pump(AutoCloseTimer.timeout);
    expect(timeouts, 0);

    timer.updatePlayback(AutoClosePlayback.paused);
    await tester.pump(minute * 4);
    timer.setEnabled(false);
    await tester.pump(AutoCloseTimer.timeout);
    expect(timeouts, 0);
  });

  testWidgets('checks elapsed time after the OS suspends the timer', (
    tester,
  ) async {
    timer.setEnabled(true);
    timer.updatePlayback(AutoClosePlayback.paused);
    now = now.add(AutoCloseTimer.timeout);
    timer.checkDeadline();
    expect(timeouts, 1);

    await tester.pump(AutoCloseTimer.timeout);
    expect(timeouts, 1);
  });
}
