import 'dart:async';

import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/audio/now_playing_provider.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/autoplay_queue_controller.dart';
import 'package:flow_music/features/favorites/presentation/controllers/favorites_controller.dart';
import 'package:flow_music/features/home/presentation/providers/slow_playback_provider.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/song/presentation/controllers/artist_playback_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_song_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Handler implements FlowAudioHandler {
  final calls = <String>[];

  @override
  Future<void> play() async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Controller extends SongController {
  _Controller({required super.ref});

  final requested = <String>[];
  int preloads = 0;

  @override
  void preloadMetadata({
    required String videoId,
    String? title,
    String? author,
    String? thumbnailUrl,
  }) {
    preloads++;
    super.preloadMetadata(
      videoId: videoId,
      title: title,
      author: author,
      thumbnailUrl: thumbnailUrl,
    );
  }

  @override
  Future<void> autoPlay({required String id, Duration? knownDuration}) async =>
      requested.add(id);
}

/// Cuenta las vistas abiertas; las pruebas no llegan a construirlas.
class _Routes extends NavigatorObserver {
  int opened = 0;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) opened++;
  }
}

List<YouTubeSearchSuggestion> _songs(String prefix, int count) => [
  for (var i = 0; i < count; i++)
    YouTubeSearchSuggestion(
      videoId: '$prefix$i',
      displayText: '$prefix $i',
      channelTitle: 'Artist',
      thumbnailUrl: '',
    ),
];

void main() {
  final songs = _songs('top', 3);
  final handler = _Handler();
  late _Controller controller;
  late _Routes routes;
  late ProviderContainer container;
  late StreamController<List<YouTubeSearchSuggestion>> later;
  late CollectionContinuation continuation;
  late int closed;

  setUpAll(() => flowAudioHandler = handler);

  /// Muestra [songs] con la primera activa y su cola ya crecida y barajada.
  Future<List<String>> show(
    WidgetTester tester, {
    required bool isPlaying,
    bool playInPlace = false,
    bool isWaiting = false,
  }) async {
    handler.calls.clear();
    routes = _Routes();
    closed = 0;
    continuation = CollectionContinuation(
      id: 'artist',
      songs: () => (later = StreamController(sync: true)).stream,
    );
    container = ProviderContainer(
      overrides: [
        songController.overrideWith(
          (ref) => controller = _Controller(ref: ref),
        ),
        nowPlayingIsPlayingProvider.overrideWith(
          (ref) => Stream.value(isPlaying),
        ),
        audioWaitingProvider.overrideWith((ref) => Stream.value(isWaiting)),
        autoplayAudioResolverProvider.overrideWithValue((_) async => null),
        favoriteVideoIdsProvider.overrideWithValue(const {}),
      ],
    );
    addTearDown(container.dispose);
    container
        .read(artistPlaybackControllerProvider)
        .queue(songs, 0, continuation: continuation);
    later.add(_songs('album', 20));
    container.read(autoplayQueueControllerProvider.notifier).toggleShuffle();
    controller.preloads = 0;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          navigatorObservers: [routes],
          home: Scaffold(
            body: ListView(
              children: [
                for (var i = 0; i < songs.length; i++)
                  YouTubeMusicSongTile(
                    songs: songs,
                    index: i,
                    playInPlace: playInPlace,
                    onOpened: () => closed++,
                    continuation: continuation,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return _queued(container);
  }

  for (final isPlaying in [true, false]) {
    final status = isPlaying ? 'playing' : 'paused';

    testWidgets('tapping the active $status song only opens it', (
      tester,
    ) async {
      final queue = await show(tester, isPlaying: isPlaying);
      await tester.tap(find.text('top 0'));

      expect(routes.opened, 1);
      expect(handler.calls, isEmpty);
      expect(controller.requested, isEmpty);
      expect(controller.preloads, 0);
      expect(_queued(container), queue);
    });

    testWidgets('the button of the active $status song stays in the list', (
      tester,
    ) async {
      final queue = await show(tester, isPlaying: isPlaying);
      await tester.tap(find.byType(IconButton).first);

      expect(routes.opened, 0);
      expect(handler.calls, [isPlaying ? 'pause' : 'play']);
      expect(_queued(container), queue);
    });
  }

  for (final (part, finder) in [
    ('row', find.text('top 1')),
    ('button', find.byType(IconButton).at(1)),
  ]) {
    testWidgets('another song opens from its $part', (tester) async {
      await show(tester, isPlaying: true);
      await tester.tap(finder);

      expect(routes.opened, 1);
      expect(controller.currentVideoId, 'top1');
      expect(handler.calls, isEmpty);
    });
  }

  testWidgets('only the active song shows that it is loading', (tester) async {
    await show(tester, isPlaying: true, isWaiting: true);
    final spinner = find.byType(CircularProgressIndicator);
    expect(spinner, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(YouTubeMusicSongTile).first,
        matching: spinner,
      ),
      findsOneWidget,
    );
  });

  testWidgets('play in place never opens another view', (tester) async {
    await show(tester, isPlaying: true, playInPlace: true);
    await tester.tap(find.text('top 0'));
    expect(handler.calls, ['pause']);
    expect(closed, 0);

    await tester.tap(find.text('top 1'));
    expect(controller.requested, ['top1']);
    expect(closed, 1);
    expect(routes.opened, 0);
  });

  testWidgets('the active song from another queue takes this list', (
    tester,
  ) async {
    await show(tester, isPlaying: true);
    container
        .read(autoplayQueueControllerProvider.notifier)
        .enqueue([songs.first, ..._songs('other', 2)], 0, collection: true);
    await tester.tap(find.text('top 0'));

    expect(routes.opened, 1);
    expect(_queued(container).toSet(), {'top0', 'top1', 'top2'});
    expect(handler.calls, isEmpty);
  });
}

List<String> _queued(ProviderContainer container) {
  final queue = container.read(autoplayQueueControllerProvider);
  return [
    for (final song in [...queue.played, ?queue.current, ...queue.upcoming])
      song.videoId,
  ];
}
