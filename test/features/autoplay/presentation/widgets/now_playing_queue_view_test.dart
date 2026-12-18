import 'package:audio_service/audio_service.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/autoplay_queue_controller.dart';
import 'package:flow_music/features/autoplay/presentation/widgets/now_playing_queue_view.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  setUpAll(() => flowAudioHandler = _QueueAudioHandler());

  testWidgets('desktop keeps the current track visible and folds history', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        autoplayAudioResolverProvider.overrideWithValue((_) async => null),
      ],
    );
    addTearDown(container.dispose);
    final tracks = List.generate(
      15,
      (index) => YouTubeSearchSuggestion(
        videoId: 'track-$index',
        displayText: 'Track $index',
        channelTitle: 'Artist',
        thumbnailUrl: '',
      ),
    );
    container
        .read(autoplayQueueControllerProvider.notifier)
        .enqueue(tracks, 2, collection: true);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                height: 480,
                child: NowPlayingQueueView(
                  pinCurrent: true,
                  reorderable: false,
                  onPlay: (_) async {},
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final current = find.text('Track 2');
    final upcoming = find.text('Track 3');
    final history = find.widgetWithText(TextButton, 'previously_played (2)');
    expect(current.hitTestable(), findsOneWidget);
    expect(upcoming.hitTestable(), findsOneWidget);
    expect(find.text('Track 1'), findsNothing);
    expect(history.hitTestable(), findsOneWidget);

    final currentLocation = tester.getTopLeft(current);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(upcoming.hitTestable(), findsNothing);
    expect(tester.getTopLeft(current), currentLocation);

    await tester.tap(history);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('Track 1')).dy,
      lessThan(tester.getTopLeft(find.text('Track 0')).dy),
    );

    await tester.tap(history);
    await tester.pumpAndSettle();
    expect(find.text('Track 1'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

class _QueueAudioHandler extends BaseAudioHandler implements FlowAudioHandler {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
