import 'package:flow_music/features/song/presentation/widgets/modern_player_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<int Function()> show(
    WidgetTester tester, {
    bool isLoading = false,
    bool playbackFailed = false,
  }) async {
    var presses = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ModernPlayerControls(
            theme: ThemeData(),
            isDark: false,
            effectiveDuration: const Duration(minutes: 3),
            position: Duration.zero,
            isPlaying: false,
            isLoading: isLoading,
            playbackFailed: playbackFailed,
            isMuted: false,
            volume: 1,
            onTogglePlayPause: () => presses++,
            onSeek: (_) {},
            onSkipBackward: () {},
            onSkipForward: () {},
            onToggleMute: () {},
            onVolumeChanged: (_) {},
          ),
        ),
      ),
    );
    return () => presses;
  }

  testWidgets('the main button shows that the song is loading', (tester) async {
    await show(tester, isLoading: true);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
  });

  testWidgets('a failed song says so and offers to retry', (tester) async {
    final presses = await show(tester, playbackFailed: true);
    expect(find.text('song_playback_failed'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.refresh_rounded));
    expect(presses(), 1);
  });

  testWidgets('retrying hides the error while it loads', (tester) async {
    await show(tester, isLoading: true, playbackFailed: true);
    expect(find.text('song_playback_failed'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
