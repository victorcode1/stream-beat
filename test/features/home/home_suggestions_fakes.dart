import 'dart:async';
import 'dart:typed_data';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flow_music/core/connectivity/network_change_watcher.dart';
import 'package:flow_music/features/history/data/playback_history_entry.dart';
import 'package:flow_music/features/history/presentation/controllers/playback_history_controller.dart';
import 'package:flow_music/features/home/data/home_suggestions_cache.dart';
import 'package:flow_music/features/home/data/home_suggestions_repository.dart';
import 'package:flow_music/features/home/presentation/providers/home_suggestions_provider.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:hive_ce/hive.dart';
import 'package:hooks_riverpod/misc.dart';

YouTubeSearchSuggestion song(String id) => YouTubeSearchSuggestion(
  videoId: id,
  displayText: 'Song $id',
  channelTitle: 'Artist',
  thumbnailUrl: '',
);

HomeSuggestionsResult batch({
  List<String> chart = const [],
  List<String> forYou = const [],
  List<String>? suggestions,
}) => HomeSuggestionsResult(
  suggestions: (suggestions ?? [...forYou, ...chart]).map(song).toList(),
  countryName: 'Panama',
  chart: chart.map(song).toList(),
  forYou: forYou.map(song).toList(),
);

List<String> idsOf(List<YouTubeSearchSuggestion> songs) => [
  for (final song in songs) song.videoId,
];

PlaybackHistoryEntry played(String id) => PlaybackHistoryEntry(
  id: id,
  title: 'Played $id',
  subtitle: 'Artist',
  thumbnailUrl: '',
  playedAt: DateTime(2026),
  playCount: 1,
  kind: PlaybackHistoryKind.song,
);

/// Caja en memoria: no toca el disco ni depende del reloj real.
Future<void> openMemoryCache({
  HomeSuggestionsResult? saved,
  Duration age = Duration.zero,
}) async {
  await Hive.openBox(homeSuggestionsCacheBoxName, bytes: Uint8List(0));
  if (saved == null) return;
  await const HomeSuggestionsCache().write(
    saved,
    savedAt: DateTime.now().subtract(age),
  );
}

/// Cada pedido queda pendiente hasta que la prueba lo resuelve.
class FakeSuggestionsRepository implements HomeSuggestionsRepository {
  final requests = <Completer<HomeSuggestionsResult>>[];

  @override
  Future<HomeSuggestionsResult> load({
    int rotation = 0,
    List<YouTubeSearchSuggestion> recentlyPlayed = const [],
  }) {
    final request = Completer<HomeSuggestionsResult>();
    requests.add(request);
    return request.future;
  }

  void failLast() => requests.last.completeError(Exception('no network'));
}

class FakeHistory extends PlaybackHistoryController {
  FakeHistory(this.entries);

  final List<PlaybackHistoryEntry> entries;

  @override
  List<PlaybackHistoryEntry> build() => entries;
}

/// Red simulada: [changes] son los avisos del sistema.
class FakeNetwork {
  final changes = StreamController<ConnectionTypes>.broadcast(sync: true);
  ConnectionTypes current = const [ConnectivityResult.wifi];

  void change(ConnectivityResult type) {
    current = [type];
    changes.add(current);
  }
}

List<Override> homeOverrides({
  required FakeSuggestionsRepository repository,
  required FakeNetwork network,
  List<PlaybackHistoryEntry> history = const [],
}) => [
  homeSuggestionsRepositoryProvider.overrideWithValue(repository),
  homeConnectionChangesProvider.overrideWithValue(network.changes.stream),
  connectionTypesProvider.overrideWithValue(() async => network.current),
  playbackHistoryControllerProvider.overrideWith(() => FakeHistory(history)),
];
