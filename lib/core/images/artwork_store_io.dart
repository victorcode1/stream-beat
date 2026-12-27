import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flow_music/core/connectivity/request_timeouts.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const String _cacheSubdirectory = 'artwork_cache';
const String _partialExtension = '.partial';

/// El servidor contesto, pero sin la imagen (por ejemplo, un 404).
class ArtworkUnavailableException implements Exception {
  const ArtworkUnavailableException(this.url, this.statusCode);

  final String url;
  final int statusCode;

  @override
  String toString() => 'Artwork unavailable ($statusCode): $url';
}

/// Caratulas guardadas en el directorio de cache del sistema.
///
/// La fecha de modificacion de cada archivo es la de su descarga, y la de
/// acceso, la de su ultimo uso: la primera decide cuando renovarlo y la
/// segunda cual se borra primero.
class ArtworkStore {
  ArtworkStore({
    http.Client? client,
    Future<Directory> Function()? baseDirectory,
    this.maxBytes = 60 * 1024 * 1024,
    this.maxAge = const Duration(days: 30),
    this.idleTimeout = requestTimeout,
    this.downloadTimeout = const Duration(seconds: 60),
  }) : _client = client ?? http.Client(),
       _baseDirectory = baseDirectory ?? getTemporaryDirectory;

  static final ArtworkStore shared = ArtworkStore();

  final http.Client _client;
  final Future<Directory> Function() _baseDirectory;

  /// Tamaño maximo de la carpeta. Una sola imagen no puede ocupar mas de la
  /// decima parte.
  final int maxBytes;

  /// Tiempo tras el que una caratula se vuelve a pedir, o se borra si nadie la
  /// ha usado.
  final Duration maxAge;

  /// Espera maxima de la respuesta y entre un trozo y el siguiente.
  final Duration idleTimeout;

  /// Duracion maxima de la descarga completa.
  final Duration downloadTimeout;

  final Map<String, Future<Uint8List>> _loads = {};
  int _partialCounter = 0;

  /// Bytes en disco. `null` hasta que la primera limpieza los cuenta.
  int? _storedBytes;
  Future<void>? _trimming;

  /// Algo se guardo o borro durante la limpieza: su conteo ya no es exacto.
  bool _changedWhileTrimming = false;

  /// Bytes de la caratula [url], del disco si ya se descargo.
  ///
  /// [lightUrl] es la misma imagen con menos peso: se descarga en lugar de
  /// [url] cuando [preferLight] responde que si, y si ya esta en disco se
  /// aprovecha con cualquier red. Las peticiones simultaneas de una misma
  /// [url] comparten la descarga.
  Future<Uint8List> load(
    String url, {
    String? lightUrl,
    Future<bool> Function()? preferLight,
  }) => _loads[url] ??= _load(url, lightUrl, preferLight).whenComplete(() {
    // Sin devolver lo que da remove: es este mismo Future y se esperaria a si
    // mismo para siempre.
    _loads.remove(url);
  });

  Future<void> discard(String url) async {
    try {
      final file = await _fileFor(url);
      final size = await file.length();
      await file.delete();
      _addStoredBytes(-size);
    } catch (_) {
      // No estaba guardada.
    }
  }

  /// Bytes que ocupan ahora las caratulas guardadas.
  Future<int> sizeBytes() async {
    var total = 0;
    try {
      await for (final entity in (await _directory()).list()) {
        if (entity is File) total += await entity.length();
      }
    } catch (_) {
      // Aun no hay carpeta, o se borro un archivo mientras se contaba.
    }
    return total;
  }

  /// Borra todas las caratulas; se vuelven a pedir cuando hagan falta.
  Future<void> clear() async {
    try {
      await (await _directory()).delete(recursive: true);
    } catch (_) {
      // Aun no habia carpeta.
    }
    _storedBytes = null;
  }

  Future<Uint8List> _load(
    String url,
    String? lightUrl,
    Future<bool> Function()? preferLight,
  ) async {
    final saved = await _readFirst([url, ?lightUrl]);
    if (saved != null) return saved;
    try {
      if (lightUrl != null && await (preferLight?.call() ?? false)) {
        try {
          return await _download(lightUrl);
        } on ArtworkUnavailableException {
          // Ese video no tiene version ligera; se usa la normal.
        }
      }
      return await _download(url);
    } catch (_) {
      // Sin conexion es mejor una caratula antigua que ninguna.
      final expired = await _readFirst([url, ?lightUrl], allowExpired: true);
      if (expired != null) return expired;
      rethrow;
    }
  }

  Future<Uint8List?> _readFirst(
    List<String> urls, {
    bool allowExpired = false,
  }) async {
    for (final url in urls) {
      final bytes = await _read(url, allowExpired: allowExpired);
      if (bytes != null) return bytes;
    }
    return null;
  }

  Future<Uint8List?> _read(String url, {required bool allowExpired}) async {
    try {
      final file = await _fileFor(url);
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) return null;
      final age = DateTime.now().difference(stat.modified);
      if (age > maxAge && !allowExpired) return null;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return null;
      file.setLastAccessed(DateTime.now()).ignore();
      return bytes;
    } catch (_) {
      // Sin disco disponible la imagen se pide a la red, como antes.
      return null;
    }
  }

  Future<Uint8List> _download(String url) async {
    final elapsed = Stopwatch()..start();
    final request = http.Request('GET', Uri.parse(url));
    final response = await _client.send(request).timeout(idleTimeout);
    if (response.statusCode != HttpStatus.ok) {
      response.stream.drain<void>().ignore();
      throw ArtworkUnavailableException(url, response.statusCode);
    }

    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(idleTimeout)) {
      builder.add(chunk);
      if (elapsed.elapsed > downloadTimeout) {
        throw TimeoutException('Artwork took too long: $url', downloadTimeout);
      }
    }
    final bytes = builder.takeBytes();
    if (bytes.isEmpty) {
      throw ArtworkUnavailableException(url, response.statusCode);
    }

    // Un portal wifi puede responder 200 con una pagina en vez de la imagen.
    final type = response.headers[HttpHeaders.contentTypeHeader] ?? '';
    final isImage = type.toLowerCase().startsWith('image/');
    if (isImage && bytes.length <= maxBytes ~/ 10) await _save(url, bytes);
    return bytes;
  }

  Future<void> _save(String url, Uint8List bytes) async {
    File? partial;
    try {
      final file = await _fileFor(url);
      await file.parent.create(recursive: true);
      final previous = await file.exists() ? await file.length() : 0;
      partial = File('${file.path}.${_partialCounter++}$_partialExtension');
      await partial.writeAsBytes(bytes);
      await partial.rename(file.path);
      _addStoredBytes(bytes.length - previous);
      final stored = _storedBytes;
      if (stored == null || stored > maxBytes) await trim();
    } catch (error) {
      debugPrint('Could not save artwork: $error');
      partial?.delete().ignore();
    }
  }

  /// Borra lo que lleva [maxAge] sin usarse y, si la carpeta supera
  /// [maxBytes], lo menos usado hasta dejar algo de margen.
  Future<void> trim() =>
      _trimming ??= _trim().whenComplete(() => _trimming = null);

  Future<void> _trim() async {
    _changedWhileTrimming = false;
    final now = DateTime.now();
    final entries = <({File file, FileStat stat})>[];
    await for (final entity in (await _directory()).list()) {
      if (entity is! File) continue;
      final stat = await entity.stat();
      if (!entity.path.endsWith(_partialExtension)) {
        entries.add((file: entity, stat: stat));
      } else if (now.difference(stat.modified) > const Duration(hours: 1)) {
        // Resto de una descarga que la app no llego a terminar.
        await _delete(entity);
      }
    }
    entries.sort((a, b) => a.stat.accessed.compareTo(b.stat.accessed));

    var total = entries.fold(0, (sum, entry) => sum + entry.stat.size);
    final target = total > maxBytes ? maxBytes * 4 ~/ 5 : maxBytes;
    for (final (:file, :stat) in entries) {
      final unused = now.difference(stat.accessed) > maxAge;
      if (!unused && total <= target) break;
      if (await _delete(file)) total -= stat.size;
    }
    _storedBytes = _changedWhileTrimming ? null : total;
  }

  Future<bool> _delete(File file) async {
    try {
      await file.delete();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _addStoredBytes(int delta) {
    if (_trimming != null) _changedWhileTrimming = true;
    if (_storedBytes case final stored?) _storedBytes = stored + delta;
  }

  Future<Directory> _directory() async {
    final base = await _baseDirectory();
    return Directory(
      '${base.path}${Platform.pathSeparator}$_cacheSubdirectory',
    );
  }

  Future<File> _fileFor(String url) async {
    final directory = await _directory();
    final name = sha256.convert(utf8.encode(url));
    return File('${directory.path}${Platform.pathSeparator}$name');
  }
}
