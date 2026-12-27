import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flow_music/core/audio/recent_audio_stub.dart' show RecentAudio;
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

export 'package:flow_music/core/audio/recent_audio_stub.dart' show RecentAudio;

final RecentAudioStore recentAudioStore = RecentAudioStore();

Future<RecentAudio?> recentAudioFor(String videoId) =>
    recentAudioStore.find(videoId);

/// La cancion [videoId] se escucho de verdad: ya se puede guardar.
Future<void> keepListenedAudio(
  String videoId, {
  required Future<bool> Function() canDownload,
}) => recentAudioStore.keepListened(videoId, canDownload: canDownload);

/// Enlace que el reproductor abre sin pasar por el proxy.
void offerRecentAudio({
  required String videoId,
  required String url,
  Map<String, String> requestHeaders = const {},
  String? mimeType,
  int? contentLength,
}) => recentAudioStore.offer(
  videoId: videoId,
  url: url,
  requestHeaders: requestHeaders,
  mimeType: mimeType,
  contentLength: contentLength,
);

/// [isInUse] protege la cancion que suena y la siguiente al hacer sitio.
void watchRecentAudio({
  required bool Function(String videoId) isInUse,
  required void Function() onCleared,
}) {
  recentAudioStore
    ..isInUse = isInUse
    ..onCleared = onCleared;
}

Future<void> discardRecentAudio(String videoId) =>
    recentAudioStore.discard(videoId);

Future<void> clearRecentAudio() => recentAudioStore.clear();

Future<({int count, int bytes})> recentAudioUsage() => recentAudioStore.usage();

/// Guarda en el telefono el audio de las ultimas canciones escuchadas.
///
/// Es una cache: vive en la carpeta que el sistema puede vaciar y tiene limite
/// de canciones y de espacio. Las descargas del usuario van aparte.
///
/// Todo lo que hace falta saber de una copia esta en su nombre
/// (`id~duracion~calidad.ext`) y en su fecha, que es la ultima vez que se uso.
/// Asi no hay un indice que se pueda danar.
class RecentAudioStore {
  RecentAudioStore({
    Future<Directory> Function()? baseDirectory,
    this.maxSongs = 50,
    this.maxBytes = 200 * 1024 * 1024,
    this.maxSongBytes = 40 * 1024 * 1024,
    this.downloadChunkBytes = 4 * 1024 * 1024,
  }) : _baseDirectory = baseDirectory ?? getApplicationCacheDirectory;

  final Future<Directory> Function() _baseDirectory;
  final int maxSongs;
  final int maxBytes;

  /// Un podcast de horas echaria a todas las canciones.
  final int maxSongBytes;

  /// YouTube entrega lentisimo los tramos grandes.
  final int downloadChunkBytes;

  static const _maxCaptures = 4;
  static const _maxRemembered = 100;
  static const _partialSuffix = '.partial';
  static const _folder = 'recent_audio';

  bool Function(String videoId)? isInUse;
  void Function()? onCleared;

  Future<Directory>? _directory;
  int _nextCapture = 0;

  /// Sube al vaciar: lo que estaba a medias ya no se guarda.
  int _epoch = 0;

  final Map<String, RecentAudioCapture> _captures = {};
  final Map<String, _OfferedAudio> _offers = {};
  final Set<String> _listened = {};

  /// Copia guardada de [videoId]; anota que se acaba de usar.
  Future<RecentAudio?> find(String videoId) async {
    if (!_isVideoId(videoId)) return null;
    try {
      final saved = await _savedFor(videoId);
      if (saved == null) return null;
      await saved.file.setLastModified(DateTime.now());
      return saved.audio;
    } catch (error) {
      debugPrint('Could not read the recent audio of $videoId: $error');
      return null;
    }
  }

  /// Copia que se va llenando con los bytes que recibe el reproductor. `null`
  /// si no es una cancion de YouTube o no conviene guardarla.
  RecentAudioCapture? openCapture({
    required String videoId,
    required Uri uri,
    required int? contentLength,
    required String extension,
  }) {
    if (!_canKeep(videoId, uri, contentLength)) return null;
    if (!_SavedAudio.extensions.contains(extension)) return null;
    // Tras un corte se pide otro enlace del mismo archivo: se sigue llenando
    // la misma copia.
    final version =
        '${uri.queryParameters['itag']}/${uri.queryParameters['lmt']}';
    final open = _captures.remove(videoId);
    if (open != null &&
        open.length == contentLength &&
        open._version == version &&
        !open._closed) {
      return _captures[videoId] = open;
    }
    unawaited(open?._abandon());
    while (_captures.length >= _maxCaptures) {
      unawaited(_captures.remove(_captures.keys.first)?._abandon());
    }
    return _captures[videoId] = RecentAudioCapture._(
      store: this,
      videoId: videoId,
      length: contentLength!,
      version: version,
      duration: _durationOf(uri),
      extension: extension,
    );
  }

  /// Recuerda el enlace de una cancion que el reproductor abre por su cuenta.
  void offer({
    required String videoId,
    required String url,
    Map<String, String> requestHeaders = const {},
    String? mimeType,
    int? contentLength,
  }) {
    final uri = Uri.tryParse(url);
    if (uri == null || !_canKeep(videoId, uri, contentLength)) return;
    _offers.remove(videoId);
    while (_offers.length >= _maxCaptures) {
      _offers.remove(_offers.keys.first);
    }
    _offers[videoId] = _OfferedAudio(
      uri: uri,
      requestHeaders: requestHeaders,
      contentLength: contentLength!,
      extension: (mimeType ?? '').contains('mp4') ? 'm4a' : 'webm',
    );
  }

  /// [videoId] ya sono lo suficiente. Lo que paso por el proxy se guarda en
  /// cuanto este entero; si el reproductor lo abrio solo, se baja aparte, pero
  /// unicamente cuando [canDownload] dice que no gasta datos.
  Future<void> keepListened(
    String videoId, {
    required Future<bool> Function() canDownload,
  }) async {
    if (!_isVideoId(videoId)) return;
    _listened
      ..remove(videoId)
      ..add(videoId);
    while (_listened.length > _maxRemembered) {
      _listened.remove(_listened.first);
    }
    final capture = _captures[videoId];
    if (capture != null) return capture._saveIfReady();

    final offered = _offers.remove(videoId);
    if (offered == null) return;
    final epoch = _epoch;
    if (!await canDownload() || epoch != _epoch) return;
    await _download(videoId, offered);
  }

  Future<void> discard(String videoId) async {
    try {
      for (final saved in await _saved()) {
        if (saved.videoId == videoId) await _delete(saved.file);
      }
    } catch (error) {
      debugPrint('Could not discard the recent audio of $videoId: $error');
    }
  }

  /// Borra todas las copias y descarta las que estan a medias.
  Future<void> clear() async {
    _epoch++;
    _listened.clear();
    _offers.clear();
    final captures = [..._captures.values];
    _captures.clear();
    await Future.wait(captures.map((capture) => capture._abandon()));
    try {
      await for (final entity in (await _open()).list()) {
        if (entity is File) await _delete(entity);
      }
    } catch (error) {
      debugPrint('Could not clear the recent audio: $error');
    }
    onCleared?.call();
  }

  Future<({int count, int bytes})> usage() async {
    try {
      final saved = await _saved();
      final bytes = saved.fold(0, (total, song) => total + song.bytes);
      return (count: saved.length, bytes: bytes);
    } catch (_) {
      return (count: 0, bytes: 0);
    }
  }

  bool _canKeep(String videoId, Uri uri, int? contentLength) {
    return _isVideoId(videoId) &&
        uri.queryParameters.containsKey('itag') &&
        contentLength != null &&
        contentLength > 0 &&
        contentLength <= maxSongBytes;
  }

  Future<void> _download(String videoId, _OfferedAudio offered) async {
    final capture = openCapture(
      videoId: videoId,
      uri: offered.uri,
      contentLength: offered.contentLength,
      extension: offered.extension,
    );
    if (capture == null) return;
    final client = HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 12);
    try {
      var next = 0;
      while (next < capture.length && !capture._closed) {
        final last = min(next + downloadChunkBytes, capture.length) - 1;
        final request = await client.getUrl(
          offered.uri.replace(
            queryParameters: {
              ...offered.uri.queryParameters,
              'range': '$next-$last',
            },
          ),
        );
        offered.requestHeaders.forEach(request.headers.set);
        final response = await request.close().timeout(
          const Duration(seconds: 12),
        );
        if (response.statusCode < 200 || response.statusCode >= 300) {
          throw HttpException('YouTube answered ${response.statusCode}');
        }
        final start = next;
        await for (final bytes in response.timeout(
          const Duration(seconds: 25),
        )) {
          await capture.write(next, bytes);
          next += bytes.length;
        }
        if (next == start) throw const HttpException('Empty chunk');
      }
    } catch (error) {
      debugPrint('Could not keep the audio of $videoId: $error');
      if (identical(_captures[videoId], capture)) _captures.remove(videoId);
      await capture._abandon();
    } finally {
      client.close(force: true);
    }
  }

  /// Convierte la copia terminada [partial] en la guardada de su cancion.
  Future<void> _store(RecentAudioCapture capture, File partial) async {
    final previous = await _savedFor(capture.videoId);
    final duration = capture.duration;
    final seconds = (duration?.inMilliseconds ?? 0) / 1000;
    final bitrate = seconds > 0 ? capture.length * 8 / seconds : 0;
    // La pista normal ronda los 128 kbps y la reducida no pasa de 70. Si con
    // wifi vuelve a llegar el mismo archivo, es que no hay uno mejor.
    final fullQuality = bitrate >= 100000 || previous?.bytes == capture.length;
    if (previous != null && previous.audio.fullQuality && !fullQuality) {
      await _delete(partial);
      return;
    }
    final name = [
      capture.videoId,
      duration?.inMilliseconds ?? 0,
      fullQuality ? 'full' : 'low',
    ].join('~');
    final directory = await _open();
    final file = File('${directory.path}/$name.${capture.extension}');
    await partial.rename(file.path);
    await file.setLastModified(DateTime.now());
    if (previous != null && previous.file.path != file.path) {
      await _delete(previous.file);
    }
    debugPrint('Recent audio kept for ${capture.videoId}');
    await _trim(keep: capture.videoId);
  }

  Future<void> _trim({required String keep}) async {
    bool isNeeded(_SavedAudio song) =>
        song.videoId == keep || (isInUse?.call(song.videoId) ?? false);

    final saved = await _saved()
      ..sort((a, b) => b.lastUsed.compareTo(a.lastUsed));
    // Las que no se pueden borrar ocupan su sitio antes que las demas.
    final needed = saved.where(isNeeded).toList();
    var count = needed.length;
    var bytes = needed.fold(0, (total, song) => total + song.bytes);
    for (final song in saved) {
      if (needed.contains(song)) continue;
      if (count + 1 > maxSongs || bytes + song.bytes > maxBytes) {
        await _delete(song.file);
      } else {
        count++;
        bytes += song.bytes;
      }
    }
  }

  Future<_SavedAudio?> _savedFor(String videoId) async {
    for (final saved in await _saved()) {
      if (saved.videoId == videoId) return saved;
    }
    return null;
  }

  Future<List<_SavedAudio>> _saved() async {
    final saved = <_SavedAudio>[];
    await for (final entity in (await _open()).list()) {
      if (entity is! File) continue;
      final stat = await entity.stat();
      final song = _SavedAudio.parse(entity, stat);
      if (song != null) saved.add(song);
    }
    return saved;
  }

  Future<Directory> _open() async {
    final directory = await (_directory ??= _prepare());
    // El sistema puede vaciar la carpeta con la app abierta.
    if (!await directory.exists()) await directory.create(recursive: true);
    return directory;
  }

  Future<Directory> _prepare() async {
    try {
      final base = await _baseDirectory();
      final directory = Directory('${base.path}/$_folder');
      await directory.create(recursive: true);
      // Lo que quedo a medias al cerrarse la app ya no se va a completar.
      await for (final entity in directory.list()) {
        if (entity is File && entity.path.endsWith(_partialSuffix)) {
          await _delete(entity);
        }
      }
      return directory;
    } catch (_) {
      _directory = null;
      rethrow;
    }
  }

  static bool _isVideoId(String id) => RegExp(r'^[\w-]{11}$').hasMatch(id);

  static Duration? _durationOf(Uri uri) {
    final seconds = double.tryParse(uri.queryParameters['dur'] ?? '');
    if (seconds == null || !seconds.isFinite || seconds <= 0) return null;
    return Duration(milliseconds: (seconds * 1000).round());
  }

  static Future<void> _delete(File file) async {
    try {
      await file.delete();
    } on FileSystemException {
      // Ya no estaba.
    }
  }
}

/// Copia a medias. Acepta los tramos en cualquier orden, porque el
/// reproductor puede cortar una peticion y seguir en otra.
class RecentAudioCapture {
  RecentAudioCapture._({
    required RecentAudioStore store,
    required this.videoId,
    required this.length,
    required String version,
    required this.duration,
    required this.extension,
  }) : _store = store,
       _version = version;

  final RecentAudioStore _store;
  final String videoId;
  final int length;
  final String _version;
  final Duration? duration;
  final String extension;

  /// Tramos ya escritos, ordenados y sin solaparse: (inicio, fin sin incluir).
  List<(int, int)> _written = const [];

  /// Las escrituras van en fila: el archivo solo admite una a la vez.
  Future<void> _pending = Future.value();
  RandomAccessFile? _output;
  File? _file;
  bool _closed = false;

  bool get isComplete => _written.length == 1 && _written.single == (0, length);

  /// Guarda [bytes] a partir de [offset]. Un fallo del disco abandona la copia
  /// sin que el reproductor se entere.
  Future<void> write(int offset, List<int> bytes) {
    final end = offset + bytes.length;
    if (_closed || bytes.isEmpty || end > length || _has(offset, end)) {
      return _pending;
    }
    return _enqueue(() async {
      if (_closed) return;
      final output = _output ??= await _create();
      await output.setPosition(offset);
      await output.writeFrom(bytes);
      _add(offset, end);
      if (isComplete) await _save();
    });
  }

  Future<void> _saveIfReady() => _enqueue(() async {
    if (!_closed && isComplete) await _save();
  });

  Future<void> _abandon() => _enqueue(_drop);

  Future<void> _enqueue(Future<void> Function() step) {
    return _pending = _pending.then((_) async {
      try {
        await step();
      } catch (error) {
        debugPrint('Could not keep the audio of $videoId: $error');
        await _drop();
      }
    });
  }

  Future<void> _save() async {
    if (!_store._listened.contains(videoId)) return;
    _closed = true;
    await _output?.close();
    _output = null;
    await _store._store(this, _file!);
    _forget();
  }

  Future<void> _drop() async {
    _closed = true;
    _forget();
    final output = _output;
    _output = null;
    try {
      await output?.close();
    } catch (_) {
      // El disco ya habia fallado.
    }
    final file = _file;
    if (file != null) await RecentAudioStore._delete(file);
  }

  void _forget() {
    if (identical(_store._captures[videoId], this)) {
      _store._captures.remove(videoId);
    }
  }

  Future<RandomAccessFile> _create() async {
    final directory = await _store._open();
    final name = '$videoId.${_store._nextCapture++}';
    final file = File(
      '${directory.path}/$name${RecentAudioStore._partialSuffix}',
    );
    _file = file;
    return file.open(mode: FileMode.write);
  }

  bool _has(int start, int end) =>
      _written.any((part) => part.$1 <= start && end <= part.$2);

  void _add(int start, int end) {
    var first = start;
    var last = end;
    final apart = <(int, int)>[];
    for (final part in _written) {
      if (part.$2 < first || part.$1 > last) {
        apart.add(part);
      } else {
        first = min(first, part.$1);
        last = max(last, part.$2);
      }
    }
    _written = [...apart, (first, last)]..sort((a, b) => a.$1.compareTo(b.$1));
  }
}

class _OfferedAudio {
  const _OfferedAudio({
    required this.uri,
    required this.requestHeaders,
    required this.contentLength,
    required this.extension,
  });

  final Uri uri;
  final Map<String, String> requestHeaders;
  final int contentLength;
  final String extension;
}

class _SavedAudio {
  const _SavedAudio({
    required this.file,
    required this.videoId,
    required this.bytes,
    required this.lastUsed,
    required this.audio,
  });

  final File file;
  final String videoId;
  final int bytes;
  final DateTime lastUsed;
  final RecentAudio audio;

  static const extensions = {'m4a', 'mp4', 'webm'};

  static _SavedAudio? parse(File file, FileStat stat) {
    final name = file.uri.pathSegments.last;
    final match = RegExp(
      r'^([\w-]{11})~(\d+)~(full|low)\.(\w+)$',
    ).firstMatch(name);
    if (match == null ||
        stat.size <= 0 ||
        !extensions.contains(match.group(4))) {
      return null;
    }
    final duration = Duration(milliseconds: int.parse(match.group(2)!));
    return _SavedAudio(
      file: file,
      videoId: match.group(1)!,
      bytes: stat.size,
      lastUsed: stat.modified,
      audio: RecentAudio(
        filePath: file.path,
        fullQuality: match.group(3) == 'full',
        duration: duration > Duration.zero ? duration : null,
      ),
    );
  }
}
