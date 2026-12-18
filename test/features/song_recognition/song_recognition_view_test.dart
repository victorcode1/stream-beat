import 'dart:async';

import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/artist_info/data/wikidata_artist_repository.dart';
import 'package:flow_music/features/artist_info/presentation/artist_info_card.dart';
import 'package:flow_music/features/song_recognition/data/recognized_songs_repository.dart';
import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flow_music/features/song_recognition/presentation/controllers/recognized_songs_controller.dart';
import 'package:flow_music/features/song_recognition/presentation/widgets/song_recognition_view.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Guarda en memoria: Hive no termina sus escrituras con el reloj simulado.
class _MemoryRecognizedSongs extends RecognizedSongsController {
  @override
  List<RecognizedSongEntry> build() => const [];

  @override
  Future<void> record(RecognizedSongEntry entry) async {
    state = [entry, ...state];
  }
}

void main() {
  testWidgets('shows the song, saves it and returns its search text', (
    tester,
  ) async {
    final result = Completer<RecognizedSong>();
    String? popped;
    final container = ProviderContainer(
      overrides: [
        youtubeMusicAccountRepositoryProvider.overrideWithValue(null),
        artistInfoProvider.overrideWith((ref, query) async {
          expect(query.artist, 'Karol G');
          return const ArtistInfo(
            id: 'Q1',
            name: 'Karol G',
            origin: 'Colombia',
          );
        }),
        recognizedSongsControllerProvider.overrideWith(
          _MemoryRecognizedSongs.new,
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: SizedBox()),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator
          .push<String>(
            MaterialPageRoute(
              builder: (_) => SongRecognitionView(
                listeningText: 'Escuchando',
                recognize: () => result.future,
                stationName: 'Los 40',
                canSearch: true,
              ),
            ),
          )
          .then((value) => popped = value),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.textContaining('ESCUCHANDO'), findsOneWidget);

    result.complete(const RecognizedSong(title: 'Tusa', artist: 'Karol G'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Tusa'), findsOneWidget);
    expect(find.text('Karol G'), findsWidgets);
    expect(find.textContaining('Colombia'), findsOneWidget);
    expect(find.text(LocaleKeys.recognized_youtube_connect), findsOneWidget);

    final saved = container.read(recognizedSongsControllerProvider);
    expect(saved.single.song.title, 'Tusa');
    expect(saved.single.stationName, 'Los 40');

    await tester.tap(find.byType(FilledButton));
    await tester.pump(const Duration(milliseconds: 500));
    expect(popped, 'Tusa Karol G');
  });
}
