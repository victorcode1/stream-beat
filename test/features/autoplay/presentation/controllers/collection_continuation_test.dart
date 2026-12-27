import 'dart:async';

import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/autoplay_queue_controller.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/song/presentation/controllers/artist_playback_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _SilentHandler implements FlowAudioHandler {
  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<YouTubeSearchSuggestion> _songs(String prefix, int count) => [
  for (var i = 0; i < count; i++)
    YouTubeSearchSuggestion(
      videoId: '$prefix$i',
      displayText: '$prefix $i',
      channelTitle: '',
      thumbnailUrl: '',
    ),
];

List<String> _ids(Iterable<YouTubeSearchSuggestion> songs) => [
  for (final song in songs) song.videoId,
];

void main() {
  late ProviderContainer container;
  late AutoplayQueueController queue;
  late StreamController<List<YouTubeSearchSuggestion>> later;
  late CollectionContinuation continuation;
  var started = 0;

  setUp(() {
    container = ProviderContainer(
      overrides: [
        autoplayAudioResolverProvider.overrideWithValue((_) async => null),
      ],
    );
    addTearDown(container.dispose);
    queue = container.read(autoplayQueueControllerProvider.notifier);
    later = StreamController(sync: true);
    started = 0;
    continuation = CollectionContinuation(
      id: 'artist',
      songs: () {
        started++;
        return later.stream;
      },
    );
  });

  AutoplayQueueState state() => container.read(autoplayQueueControllerProvider);

  test('late songs follow the visible ones in order', () async {
    queue
      ..enqueue(_songs('top', 3), 1, collection: true)
      ..continueCollection(continuation);
    later.add([..._songs('top', 1), ..._songs('album', 2)]);

    expect(_ids(state().played), ['top0']);
    expect(_ids(state().upcoming), ['top2', 'album0', 'album1']);

    await queue.playNext();
    await queue.playNext();
    expect(state().current?.videoId, 'album0');
    await queue.playNext();
    await queue.playNext();
    expect(state().current?.videoId, 'top0', reason: 'da la vuelta');
  });

  test('the rest is requested once the chosen song has loaded', () {
    var loaded = false;
    queue
      ..canPrefetch = ((_) => loaded)
      ..enqueue(_songs('top', 3), 0, collection: true)
      ..continueCollection(continuation);
    expect(started, 0);

    loaded = true;
    queue
      ..resumePrefetch()
      ..resumePrefetch();
    expect(started, 1);
  });

  test('a list cut by the network continues when it returns', () {
    queue
      ..enqueue(_songs('top', 2), 0, collection: true)
      ..continueCollection(continuation);
    later.add(_songs('album', 1));
    queue.forgetNetworkLinks();
    expect(started, 1, reason: 'sigue cargando: no se repite');

    later
      ..addError(StateError('no network'))
      ..close();
    later = StreamController(sync: true);
    queue.resumePrefetch();
    expect(started, 1);

    queue
      ..forgetNetworkLinks()
      ..resumePrefetch();
    expect(started, 2);
    later.add(_songs('album', 2));
    expect(_ids(state().upcoming), ['top1', 'album0', 'album1']);
  });

  test('late songs are mixed among the pending ones when shuffled', () {
    queue
      ..shuffleNextQueue()
      ..enqueue(_songs('top', 5), 0, collection: true)
      ..continueCollection(continuation);
    final next = state().next?.videoId;
    later
      ..add(_songs('albumA', 60))
      ..add(_songs('albumB', 60));

    final upcoming = _ids(state().upcoming);
    expect(state().isShuffled, isTrue);
    expect(upcoming, hasLength(124));
    expect(upcoming.toSet(), hasLength(124));
    expect(upcoming.first, next, reason: 'la siguiente ya esta preparada');
    expect(
      upcoming.take(62).where((id) => id.startsWith('albumB')),
      isNotEmpty,
    );
    expect(
      upcoming.skip(62).where((id) => id.startsWith('albumA')),
      isNotEmpty,
    );

    queue.toggleShuffle();
    expect(_ids(state().upcoming), [
      ..._ids(_songs('top', 5).skip(1)),
      ..._ids(_songs('albumA', 60)),
      ..._ids(_songs('albumB', 60)),
    ]);
  });

  test('the player shuffle button mixes songs that had already arrived', () {
    queue
      ..enqueue(_songs('top', 5), 0, collection: true)
      ..continueCollection(continuation);
    later.add(_songs('album', 60));
    queue.toggleShuffle();

    final upcoming = _ids(state().upcoming);
    expect(upcoming, hasLength(64));
    expect(
      upcoming,
      isNot(_ids([..._songs('top', 5).skip(1), ..._songs('album', 60)])),
    );
  });

  test('late songs do not enter another queue', () {
    queue
      ..enqueue(_songs('top', 3), 0, collection: true)
      ..continueCollection(continuation)
      ..enqueue(_songs('other', 2), 0, collection: true);
    later.add(_songs('album', 2));

    expect(later.hasListener, isFalse);
    expect(_ids(state().upcoming), ['other1']);
  });

  test('clearing the queue stops the late songs', () {
    queue
      ..enqueue(_songs('top', 3), 0, collection: true)
      ..continueCollection(continuation)
      ..clearUpcoming();
    later.add(_songs('album', 2));
    expect(state().upcoming, isEmpty);
  });

  test('pausing and resuming keeps the grown queue', () async {
    flowAudioHandler = _SilentHandler();
    final playback = container.read(artistPlaybackControllerProvider);
    final top = _songs('top', 3);
    playback.queue(top, 0, continuation: continuation);
    later.add(_songs('album', 2));
    expect(container.read(songController).currentVideoId, 'top0');

    for (final isPlaying in [true, false]) {
      await playback.play(
        top,
        0,
        isPlaying: isPlaying,
        continuation: continuation,
      );
    }
    expect(started, 1);
    expect(_ids(state().upcoming), ['top1', 'top2', 'album0', 'album1']);
  });
}
