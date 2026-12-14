import 'package:flow_music/features/history/data/playback_history_entry.dart';
import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/presentation/utils/play_radio_station.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PlaybackHistoryEntry entry(String id) => PlaybackHistoryEntry(
    id: id,
    title: 'Los 40 Panama',
    subtitle: 'Panama',
    thumbnailUrl: '',
    playedAt: DateTime(2026, 12, 14),
    playCount: 1,
    kind: PlaybackHistoryKind.radio,
  );

  RadioStation station(String uuid, String url) => RadioStation.fromJson({
    'stationuuid': uuid,
    'name': 'Station $uuid',
    'url': url,
  });

  Future<RadioStation?> noLookup(String _) async =>
      fail('should not hit the network');

  test('prefers a favorite with the same id', () async {
    final favorite = station('abc', 'https://radio.example/abc');
    final found = await findHistoryStation(
      [favorite],
      entry('abc'),
      lookup: noLookup,
    );
    expect(found, same(favorite));
  });

  test('looks the UUID up in Radio Browser', () async {
    final remote = station('xyz', 'https://radio.example/xyz');
    final asked = <String>[];
    final found = await findHistoryStation(
      const [],
      entry('xyz'),
      lookup: (uuid) async {
        asked.add(uuid);
        return remote;
      },
    );
    expect(found, same(remote));
    expect(asked, ['xyz']);
  });

  test('builds the station from a stream URL id', () async {
    final found = await findHistoryStation(
      const [],
      entry('https://radio.example/live.mp3'),
      lookup: noLookup,
    );
    expect(found?.streamUrl, 'https://radio.example/live.mp3');
    expect(found?.name, 'Los 40 Panama');
  });

  test('returns null when the station is gone or the lookup fails', () async {
    expect(
      await findHistoryStation(
        const [],
        entry('gone'),
        lookup: (_) async => null,
      ),
      isNull,
    );
    expect(
      await findHistoryStation(
        const [],
        entry('gone'),
        lookup: (_) async => throw Exception('offline'),
      ),
      isNull,
    );
  });
}
