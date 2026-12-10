import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_queue_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  test('next and previous follow the selected source list in order', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final queue = container.read(radioQueueControllerProvider.notifier);
    final first = _station('primera');
    final selected = _station('seleccionada');
    final last = _station('ultima');
    final unavailable = RadioStation.fromJson({'stationuuid': 'sin-audio'});

    queue.enqueue([first, selected, unavailable, last], 1);

    expect(
      container.read(radioQueueControllerProvider).current,
      same(selected),
    );
    expect(queue.next(), same(last));
    expect(queue.next(), isNull);
    expect(queue.previous(), same(selected));
    expect(queue.previous(), same(first));
    expect(queue.previous(), isNull);
  });

  test('a newer radio request supersedes the previous one', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final queue = container.read(radioQueueControllerProvider.notifier);

    final first = queue.beginPlaybackRequest();
    final second = queue.beginPlaybackRequest();

    expect(queue.isCurrentPlaybackRequest(first), isFalse);
    expect(queue.isCurrentPlaybackRequest(second), isTrue);
    queue.clear();
    expect(queue.isCurrentPlaybackRequest(second), isFalse);
  });
}

RadioStation _station(String id) => RadioStation.fromJson({
  'stationuuid': id,
  'url_resolved': 'https://example.test/$id',
});
