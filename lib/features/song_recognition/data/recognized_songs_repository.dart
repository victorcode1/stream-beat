import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';

const String recognizedSongsBoxName = 'recognized_songs';
const String _entriesKey = 'entries';
const int recognizedSongsLimit = 200;

/// Cancion reconocida, con cuando y donde se escucho.
@immutable
class RecognizedSongEntry {
  const RecognizedSongEntry({
    required this.song,
    required this.recognizedAt,
    this.stationName = '',
  });

  final RecognizedSong song;
  final DateTime recognizedAt;

  /// Emisora donde sonaba; vacio si se reconocio con el microfono.
  final String stationName;

  /// Misma cancion aunque cambien mayusculas o espacios.
  String get key => '${_normalize(song.title)}|${_normalize(song.artist)}';

  Map<String, Object> toMap() => {
    'title': song.title,
    'artist': song.artist,
    'artworkUrl': song.artworkUrl,
    'appleMusicUrl': song.appleMusicUrl,
    'fromStation': song.fromStation,
    'stationName': stationName,
    'recognizedAt': recognizedAt.toIso8601String(),
  };

  static RecognizedSongEntry? fromMap(Object? raw) {
    if (raw is! Map) return null;
    String read(String key) => raw[key] is String ? raw[key] as String : '';
    final title = read('title').trim();
    final recognizedAt = DateTime.tryParse(read('recognizedAt'));
    if (title.isEmpty || recognizedAt == null) return null;
    return RecognizedSongEntry(
      song: RecognizedSong(
        title: title,
        artist: read('artist').trim(),
        artworkUrl: read('artworkUrl'),
        appleMusicUrl: read('appleMusicUrl'),
        fromStation: raw['fromStation'] == true,
      ),
      recognizedAt: recognizedAt,
      stationName: read('stationName'),
    );
  }

  static String _normalize(String value) =>
      value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
}

/// Canciones reconocidas, guardadas solo en este dispositivo y con la mas
/// reciente primero. Reconocer otra vez la misma la sube al principio.
class RecognizedSongsRepository {
  const RecognizedSongsRepository();

  Box get _box => Hive.box(recognizedSongsBoxName);

  List<RecognizedSongEntry> readAll() {
    final raw = _box.get(_entriesKey);
    if (raw is! List) return const [];
    return List.unmodifiable(raw.map(RecognizedSongEntry.fromMap).nonNulls);
  }

  Future<List<RecognizedSongEntry>> record(RecognizedSongEntry entry) {
    final next = [
      entry,
      ...readAll().where((existing) => existing.key != entry.key),
    ].take(recognizedSongsLimit).toList(growable: false);
    return _save(next);
  }

  Future<List<RecognizedSongEntry>> remove(RecognizedSongEntry entry) {
    final next = readAll()
        .where((existing) => existing.key != entry.key)
        .toList(growable: false);
    return _save(next);
  }

  Future<void> clear() => _box.delete(_entriesKey);

  Future<List<RecognizedSongEntry>> _save(
    List<RecognizedSongEntry> entries,
  ) async {
    await _box.put(_entriesKey, [for (final entry in entries) entry.toMap()]);
    return List.unmodifiable(entries);
  }
}
