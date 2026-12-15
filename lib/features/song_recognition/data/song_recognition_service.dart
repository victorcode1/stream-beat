import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Cancion que reconocio Shazam o que anuncio la emisora.
@immutable
class RecognizedSong {
  const RecognizedSong({
    required this.title,
    required this.artist,
    this.artworkUrl = '',
    this.appleMusicUrl = '',
    this.fromStation = false,
  });

  final String title;
  final String artist;
  final String artworkUrl;
  final String appleMusicUrl;

  /// El dato lo mando la emisora, no lo reconocio Shazam.
  final bool fromStation;

  /// Texto para buscar la cancion en YouTube.
  String get searchQuery =>
      [title, artist].where((s) => s.isNotEmpty).join(' ');

  factory RecognizedSong.fromMap(Map<Object?, Object?> map) {
    String read(String key) => (map[key] as String? ?? '').trim();
    return RecognizedSong(
      title: read('title'),
      artist: read('artist'),
      artworkUrl: read('artworkUrl'),
      appleMusicUrl: read('appleMusicUrl'),
    );
  }
}

enum SongRecognitionFailure {
  /// Escucho pero no encontro la cancion.
  noMatch,

  /// La emisora usa un formato que no se puede analizar (HLS, Ogg…).
  unsupportedStream,
  permissionDenied,

  /// Sin red, o el servicio de reconocimiento fallo.
  error,
  cancelled,
}

class SongRecognitionException implements Exception {
  const SongRecognitionException(this.failure, [this.message]);

  final SongRecognitionFailure failure;
  final String? message;

  @override
  String toString() => 'SongRecognitionException($failure, $message)';
}

/// Puente con el reconocimiento nativo (ShazamKit en iOS y macOS).
class SongRecognitionService {
  const SongRecognitionService([this._channel = _defaultChannel]);

  static const _defaultChannel = MethodChannel('streambeat/song_recognition');

  final MethodChannel _channel;

  /// ShazamKit esta en iOS y macOS.
  static bool get _hasShazam =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  /// Reconocer lo que suena por el microfono.
  static bool get supportsMicrophone => _hasShazam;

  /// Identificar lo que suena en una emisora. En Android solo se usa el
  /// titulo que manda la emisora.
  static bool get supportsRadio =>
      !kIsWeb &&
      (_hasShazam || defaultTargetPlatform == TargetPlatform.android);

  static const Duration listenTime = Duration(seconds: 12);

  Future<RecognizedSong> recognizeMicrophone() {
    return _recognize('recognizeMicrophone', {'seconds': listenTime.inSeconds});
  }

  /// Primero el titulo que manda la emisora; si no sirve, Shazam escucha un
  /// trozo de la señal (no el microfono, asi funciona con audifonos).
  Future<RecognizedSong> identifyRadio({
    required String streamUrl,
    String stationName = '',
  }) async {
    final announced = parseStationTitle(
      await _readStationTitle(streamUrl),
      stationName: stationName,
    );
    if (announced != null) return announced;
    if (!_hasShazam) {
      throw const SongRecognitionException(SongRecognitionFailure.noMatch);
    }
    return _recognize('recognizeStream', {
      'url': streamUrl,
      'seconds': listenTime.inSeconds,
    });
  }

  Future<void> cancel() async {
    try {
      await _channel.invokeMethod<void>('cancel');
    } on MissingPluginException {
      // Plataforma sin reconocimiento: no hay nada que cancelar.
    } on PlatformException {
      // Igual que arriba.
    }
  }

  Future<String?> _readStationTitle(String url) async {
    try {
      return await _channel.invokeMethod<String>('readStationTitle', {
        'url': url,
      });
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      if (error.code == 'cancelled') {
        throw const SongRecognitionException(SongRecognitionFailure.cancelled);
      }
      return null;
    }
  }

  Future<RecognizedSong> _recognize(
    String method,
    Map<String, Object> arguments,
  ) async {
    try {
      final result = await _channel.invokeMethod<Map<Object?, Object?>>(
        method,
        arguments,
      );
      final song = result == null ? null : RecognizedSong.fromMap(result);
      if (song == null || song.title.isEmpty) {
        throw const SongRecognitionException(SongRecognitionFailure.noMatch);
      }
      return song;
    } on MissingPluginException {
      throw const SongRecognitionException(SongRecognitionFailure.error);
    } on PlatformException catch (error) {
      throw SongRecognitionException(_failureFor(error.code), error.message);
    }
  }

  static SongRecognitionFailure _failureFor(String code) => switch (code) {
    'no_match' => SongRecognitionFailure.noMatch,
    'unsupported_stream' => SongRecognitionFailure.unsupportedStream,
    'permission_denied' => SongRecognitionFailure.permissionDenied,
    'cancelled' => SongRecognitionFailure.cancelled,
    _ => SongRecognitionFailure.error,
  };
}

/// Convierte el `StreamTitle` de la emisora ("Artista - Cancion") en una
/// cancion. Devuelve `null` si parece el nombre de la emisora, un anuncio o
/// no tiene el formato esperado.
RecognizedSong? parseStationTitle(String? raw, {String stationName = ''}) {
  final text = raw?.replaceAll(RegExp(r'\s+'), ' ').trim() ?? '';
  if (text.isEmpty) return null;
  final lower = text.toLowerCase();
  final station = stationName.trim().toLowerCase();
  if (station.isNotEmpty && (lower == station || lower.startsWith(station))) {
    return null;
  }
  if (lower.contains('http') || lower.contains('www.')) return null;

  final match = RegExp(r'^(.+?)\s+[-–—]\s+(.+)$').firstMatch(text);
  if (match == null) return null;
  final artist = match.group(1)!.trim();
  final title = match.group(2)!.trim();
  if (artist.isEmpty || title.isEmpty) return null;
  if (_isFiller(artist) || _isFiller(title)) return null;
  return RecognizedSong(title: title, artist: artist, fromStation: true);
}

const _fillerWords = {
  'unknown',
  'desconocido',
  'advertisement',
  'publicidad',
  'comercial',
  'commercial',
  'jingle',
  'station id',
  'en vivo',
  'live',
};

bool _isFiller(String part) {
  final value = part.toLowerCase();
  return _fillerWords.contains(value) ||
      RegExp(r'^[\d\s:.\-]+$').hasMatch(value);
}
