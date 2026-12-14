import 'dart:io';

import 'package:flow_music/features/song_recognition/data/recognized_songs_repository.dart';
import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

void main() {
  late Directory directory;
  const repository = RecognizedSongsRepository();

  RecognizedSongEntry entry(String title, String artist, {int minute = 0}) =>
      RecognizedSongEntry(
        song: RecognizedSong(title: title, artist: artist),
        recognizedAt: DateTime(2026, 12, 14, 10, minute),
      );

  setUpAll(() async {
    directory = await Directory.systemTemp.createTemp('streambeat_recognized_');
    Hive.init(directory.path);
    await Hive.openBox(recognizedSongsBoxName);
  });

  setUp(() => Hive.box(recognizedSongsBoxName).clear());

  tearDownAll(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test('keeps the newest first and survives a reload', () async {
    await repository.record(entry('Tusa', 'Karol G'));
    await repository.record(
      RecognizedSongEntry(
        song: const RecognizedSong(
          title: 'You Get What You Give',
          artist: 'New Radicals',
          artworkUrl: 'https://img.example/a.jpg',
          fromStation: true,
        ),
        recognizedAt: DateTime(2026, 12, 14, 10, 54),
        stationName: 'Los 40',
      ),
    );

    final saved = repository.readAll();
    expect(saved.map((e) => e.song.title), ['You Get What You Give', 'Tusa']);
    expect(saved.first.stationName, 'Los 40');
    expect(saved.first.song.fromStation, isTrue);
    expect(saved.first.song.artworkUrl, 'https://img.example/a.jpg');
    expect(saved.first.recognizedAt, DateTime(2026, 12, 14, 10, 54));
  });

  test('the same song moves to the top instead of repeating', () async {
    await repository.record(entry('Tusa', 'Karol G'));
    await repository.record(entry('DtMF', 'Bad Bunny'));
    await repository.record(entry('tusa ', 'karol g', minute: 5));

    final saved = repository.readAll();
    expect(saved, hasLength(2));
    expect(saved.first.recognizedAt.minute, 5);
  });

  test('removes one, keeps a limit and clears', () async {
    for (var i = 0; i < recognizedSongsLimit + 3; i++) {
      await repository.record(entry('Song $i', 'Artist'));
    }
    expect(repository.readAll(), hasLength(recognizedSongsLimit));

    final first = repository.readAll().first;
    await repository.remove(first);
    expect(repository.readAll().any((e) => e.key == first.key), isFalse);

    await repository.clear();
    expect(repository.readAll(), isEmpty);
  });
}
