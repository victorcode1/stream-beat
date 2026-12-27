import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:flow_music/core/audio/recent_audio_io.dart';
import 'package:flutter/foundation.dart';

/// Tamaño de cada pedazo que el proxy pide a YouTube. Los tramos grandes se
/// entregan lentisimo; los de pocos MB, a toda velocidad.
const upstreamChunkBytes = 4 * 1024 * 1024;

final RemoteAudioProxy remoteAudioProxy = RemoteAudioProxy();

/// Renueva las conexiones salientes tras volver de segundo plano.
void refreshRemoteAudioConnections() => remoteAudioProxy.refreshConnections();

/// Bytes de YouTube que ya llegaron para la URL local [url]; 0 si no es del
/// proxy. Dice si una cancion que aun no suena sigue bajando.
int remoteAudioBytesReceived(String? url) =>
    url == null ? 0 : remoteAudioProxy.bytesReceived(url);

Future<String> prepareRemoteAudioUrl({
  required String url,
  Map<String, String> requestHeaders = const {},
  String? mimeType,
  int? contentLength,
  String? videoId,
}) {
  return remoteAudioProxy.register(
    url: url,
    requestHeaders: requestHeaders,
    mimeType: mimeType,
    contentLength: contentLength,
    videoId: videoId,
  );
}

/// Expone un stream remoto como una URL local compatible con AVPlayer.
///
/// YouTube entrega URLs firmadas sin extension que requieren cabeceras HTTP.
/// `audioplayers` no permite adjuntar esas cabeceras y AVPlayer suele rechazar
/// URLs sin extension. Este proxy solo reenvia los bytes que el reproductor
/// solicita (incluidos rangos), por lo que no descarga la cancion completa
/// antes de empezar a reproducirla.
class RemoteAudioProxy {
  RemoteAudioProxy({
    int? chunkBytes,
    this.responseTimeout = const Duration(seconds: 12),
    this.idleTimeout = const Duration(seconds: 8),
    RecentAudioStore? recentAudio,
  }) : _chunkBytesOverride = chunkBytes,
       _recentAudio = recentAudio;

  /// Solo para pruebas; null usa la copia compartida de la app.
  final RecentAudioStore? _recentAudio;

  /// Espera maxima hasta que YouTube empieza a responder.
  final Duration responseTimeout;

  /// Tiempo sin recibir bytes antes de dar la conexion por muerta. No corre
  /// mientras AVPlayer tiene la descarga en pausa.
  final Duration idleTimeout;

  /// Cortes seguidos, sin recibir nada entre ellos, antes de rendirse.
  static const _maxResumes = 2;

  /// Solo para pruebas; null usa [upstreamChunkBytes]. Es anulable para que
  /// un proxy creado antes de una recarga en caliente no quede con null.
  final int? _chunkBytesOverride;

  /// Bytes por pedazo pedido a YouTube; ver [upstreamChunkBytes].
  int get chunkBytes => _chunkBytesOverride ?? upstreamChunkBytes;

  HttpServer? _server;

  /// Un solo cliente para todas las peticiones de AVPlayer: conserva las
  /// conexiones con googlevideo abiertas entre rangos. Abrir una por rango
  /// costaba un apreton de manos TLS (cientos de ms en datos moviles) en cada
  /// peticion y en cada salto dentro de la cancion.
  HttpClient? _client;

  HttpClient get _upstreamClient => _client ??= HttpClient()
    ..autoUncompress = false
    ..connectionTimeout = responseTimeout
    ..idleTimeout = const Duration(seconds: 30)
    ..maxConnectionsPerHost = 6;
  int _nextSourceId = 0;
  static const _maxSources = 8;
  final Map<String, _RemoteAudioSource> _sources = {};

  Future<String> register({
    required String url,
    Map<String, String> requestHeaders = const {},
    String? mimeType,
    int? contentLength,
    String? videoId,
  }) async {
    final remoteUri = Uri.tryParse(url);
    if (remoteUri == null || !remoteUri.hasScheme) return url;

    final server = await _ensureServer();
    final token = '${DateTime.now().microsecondsSinceEpoch}-${_nextSourceId++}';
    // La cancion actual y la siguiente de la cola nativa conviven: registrar
    // la siguiente no debe invalidar la que esta sonando.
    while (_sources.length >= _maxSources) {
      _sources.remove(_sources.keys.first);
    }
    final extension = _extensionForMimeType(mimeType);
    final length =
        contentLength ?? int.tryParse(remoteUri.queryParameters['clen'] ?? '');
    _sources[token] = _RemoteAudioSource(
      uri: remoteUri,
      requestHeaders: Map.unmodifiable(requestHeaders),
      contentLength: length,
      capture: videoId == null
          ? null
          : (_recentAudio ?? recentAudioStore).openCapture(
              videoId: videoId,
              uri: remoteUri,
              contentLength: length,
              extension: extension,
            ),
    );

    return Uri(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
      path: '/$token.$extension',
    ).toString();
  }

  int bytesReceived(String localUrl) {
    final segments = Uri.tryParse(localUrl)?.pathSegments ?? const [];
    return _sources[_tokenFromPath(segments)]?.received ?? 0;
  }

  /// Deja que las conexiones con googlevideo en curso terminen, pero las
  /// peticiones nuevas abren conexiones frescas. Mientras la app estuvo
  /// suspendida, las conexiones guardadas pudieron cerrarse por el otro lado y
  /// reutilizarlas hacia fallar la siguiente cancion.
  void refreshConnections() {
    _client?.close();
    _client = null;
  }

  Future<HttpServer> _ensureServer() async {
    final existing = _server;
    if (existing != null && await _isListening(existing)) return existing;
    if (existing != null) {
      debugPrint('Remote audio proxy socket was reclaimed; rebinding');
      _server = null;
      unawaited(existing.close(force: true).catchError((Object _) {}));
    }

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.autoCompress = false;
    _server = server;
    unawaited(
      server
          .forEach(_handleRequest)
          .catchError((Object error, StackTrace _) {
            debugPrint('Remote audio proxy stopped: $error');
          })
          .whenComplete(() {
            if (identical(_server, server)) _server = null;
          }),
    );
    return server;
  }

  /// iOS cierra los sockets que escuchan cuando suspende la app (TN2277), sin
  /// avisar al `HttpServer`. Una conexion local de prueba detecta ese caso
  /// antes de entregar a AVPlayer una URL que nunca responderia.
  Future<bool> _isListening(HttpServer server) async {
    try {
      final socket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        server.port,
        timeout: const Duration(milliseconds: 500),
      );
      socket.destroy();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _handleRequest(HttpRequest localRequest) async {
    final localResponse = localRequest.response;
    final method = localRequest.method.toUpperCase();
    final requestedRange = localRequest.headers.value(HttpHeaders.rangeHeader);
    debugPrint('Remote audio proxy request: $method range=$requestedRange');
    if (method != 'GET' && method != 'HEAD') {
      localResponse.statusCode = HttpStatus.methodNotAllowed;
      await localResponse.close();
      return;
    }

    final token = _tokenFromPath(localRequest.uri.pathSegments);
    final source = token == null ? null : _sources[token];
    if (source == null) {
      localResponse.statusCode = HttpStatus.notFound;
      await localResponse.close();
      return;
    }

    // La que se usa pasa al final: se descartan antes las que nadie pide.
    _sources
      ..remove(token)
      ..[token!] = source;

    final byteRange = _ByteRange.parse(requestedRange);
    final useQueryRange =
        method == 'GET' &&
        byteRange != null &&
        _usesYoutubeQueryRange(source.uri);
    // El tramo pedido, con su fin real si se conoce el tamaño.
    final wanted = useQueryRange
        ? byteRange.resolve(contentLength: source.contentLength)
        : null;
    final firstChunk = wanted?.firstChunk(chunkBytes);

    try {
      final upstreamResponse = await _openUpstream(
        method: method,
        uri: firstChunk == null
            ? source.uri
            : _uriWithRange(source.uri, firstChunk),
        localRequest: localRequest,
        source: source,
        dropRangeHeaders: useQueryRange,
      );
      debugPrint(
        'Remote audio proxy upstream: ${upstreamResponse.statusCode} '
        'mode=${useQueryRange ? 'query' : 'header'} '
        'range=${upstreamResponse.headers.value(HttpHeaders.contentRangeHeader)} '
        'length=${upstreamResponse.contentLength} '
        'type=${upstreamResponse.headers.value(HttpHeaders.contentTypeHeader)}',
      );
      localResponse.headers.clear();
      upstreamResponse.headers.forEach((name, values) {
        final safeValues = values
            .map((value) => value.replaceAll(RegExp(r'[^\x09\x20-\x7F]'), '?'))
            .toList(growable: false);
        localResponse.headers.set(name, safeValues);
      });
      final successfulQueryRange =
          useQueryRange &&
          upstreamResponse.statusCode >= 200 &&
          upstreamResponse.statusCode < 300;
      // Sin el tamaño total se sirve lo que entregue la primera respuesta.
      final responseRange = successfulQueryRange
          ? (wanted!.end != null
                ? wanted
                : byteRange.resolve(
                    responseLength: upstreamResponse.contentLength,
                  ))
          : null;
      if (responseRange != null) {
        localResponse.statusCode = HttpStatus.partialContent;
        localResponse.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
        localResponse.headers.set(
          HttpHeaders.contentRangeHeader,
          responseRange.contentRangeHeader(source.contentLength),
        );
        if (responseRange.length != null) {
          localResponse.contentLength = responseRange.length!;
        }
      } else {
        localResponse.statusCode = upstreamResponse.statusCode;
      }
      localResponse.bufferOutput = false;

      if (method == 'HEAD') {
        await upstreamResponse.drain<void>();
      } else {
        // `addStream` respeta la contrapresion: si AVPlayer deja de leer,
        // pausa la descarga en vez de acumular la cancion en memoria. Si el
        // reproductor cierra la peticion, se cancela y se libera la conexion.
        await localResponse.addStream(
          responseRange == null || wanted!.end == null
              ? _countedBody(upstreamResponse, source)
              : _chunkedBody(
                  first: upstreamResponse,
                  firstChunk: firstChunk!,
                  wanted: wanted,
                  localRequest: localRequest,
                  source: source,
                ),
        );
      }
      await localResponse.close();
    } catch (error) {
      debugPrint('Remote audio proxy request failed: $error');
      try {
        localResponse.statusCode = HttpStatus.badGateway;
        await localResponse.close();
      } catch (_) {
        // El reproductor cerro la solicitud al cambiar de cancion.
      }
    }
  }

  /// YouTube entrega a ~30 KB/s los tramos grandes pedidos de una vez (un
  /// podcast de 2 h nunca terminaba de cargar), pero rapido los de pocos MB.
  /// Por eso el tramo que pide AVPlayer se baja en pedazos seguidos y se le
  /// entrega como una sola respuesta.
  Stream<List<int>> _chunkedBody({
    required HttpClientResponse first,
    required _ByteRange firstChunk,
    required _ByteRange wanted,
    required HttpRequest localRequest,
    required _RemoteAudioSource source,
  }) async* {
    HttpClientResponse? pending = first;
    _ByteRange? chunk = firstChunk;
    var cuts = 0;
    while (chunk != null) {
      var next = chunk.start;
      try {
        final response =
            pending ??
            await _openChunk(chunk, localRequest: localRequest, source: source);
        pending = null;
        await for (final bytes in _countedBody(response, source)) {
          // Lo que se oye queda guardado sin bajarlo otra vez.
          unawaited(source.capture?.write(next, bytes));
          next += bytes.length;
          cuts = 0;
          yield bytes;
        }
        // Una respuesta vacia no avanza: cuenta como corte.
        if (next == chunk.start) throw const HttpException('Empty chunk');
      } on _RejectedChunk {
        rethrow;
      } on Exception catch (error) {
        // Con datos moviles la conexion se corta a menudo: se sigue desde el
        // ultimo byte entregado, sin que AVPlayer se entere.
        if (++cuts > _maxResumes) rethrow;
        debugPrint('Remote audio proxy resuming at $next: $error');
        pending = null;
      }
      chunk = wanted.chunkAfter(_ByteRange(chunk.start, next - 1), chunkBytes);
    }
  }

  Future<HttpClientResponse> _openChunk(
    _ByteRange chunk, {
    required HttpRequest localRequest,
    required _RemoteAudioSource source,
  }) async {
    final response = await _openUpstream(
      method: 'GET',
      uri: _uriWithRange(source.uri, chunk),
      localRequest: localRequest,
      source: source,
      dropRangeHeaders: true,
    );
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    await response.drain<void>().timeout(idleTimeout);
    throw _RejectedChunk(
      'Upstream chunk ${chunk.start}-${chunk.end} failed: '
      '${response.statusCode}',
    );
  }

  Future<HttpClientResponse> _openUpstream({
    required String method,
    required Uri uri,
    required HttpRequest localRequest,
    required _RemoteAudioSource source,
    required bool dropRangeHeaders,
  }) async {
    final upstreamRequest = await _upstreamClient.openUrl(method, uri);
    final upstreamHost = upstreamRequest.headers.value(HttpHeaders.hostHeader);
    upstreamRequest.headers.clear();
    upstreamRequest.headers.set(HttpHeaders.contentLengthHeader, '0');
    localRequest.headers.forEach((name, values) {
      final normalizedName = name.toLowerCase();
      if (normalizedName != HttpHeaders.hostHeader &&
          (!dropRangeHeaders ||
              (normalizedName != HttpHeaders.rangeHeader &&
                  normalizedName != 'if-range'))) {
        upstreamRequest.headers.set(name, values.join(', '));
      }
    });
    // Las cabeceras de la fuente tienen prioridad sobre las que AVPlayer
    // envia al servidor local (User-Agent, Cookie, etc.).
    for (final header in source.requestHeaders.entries) {
      upstreamRequest.headers.set(header.key, header.value);
    }
    if (upstreamHost != null) {
      upstreamRequest.headers.set(HttpHeaders.hostHeader, upstreamHost);
    }
    upstreamRequest.maxRedirects = 20;
    return upstreamRequest.close().timeout(
      responseTimeout,
      onTimeout: () {
        upstreamRequest.abort();
        throw TimeoutException('YouTube did not respond', responseTimeout);
      },
    );
  }

  Stream<List<int>> _countedBody(
    HttpClientResponse response,
    _RemoteAudioSource source,
  ) {
    final isAudio = response.statusCode >= 200 && response.statusCode < 300;
    return response.timeout(idleTimeout).map((bytes) {
      if (isAudio) source.received += bytes.length;
      return bytes;
    });
  }

  Future<void> close() async {
    _sources.clear();
    _client?.close(force: true);
    _client = null;
    final server = _server;
    _server = null;
    await server?.close(force: true);
  }
}

/// YouTube rechazo el enlace; repetir el mismo pedido no sirve.
class _RejectedChunk extends HttpException {
  const _RejectedChunk(super.message);
}

class _RemoteAudioSource {
  _RemoteAudioSource({
    required this.uri,
    required this.requestHeaders,
    required this.contentLength,
    this.capture,
  });

  final Uri uri;
  final Map<String, String> requestHeaders;
  final int? contentLength;
  final RecentAudioCapture? capture;

  /// Bytes de audio recibidos de YouTube hasta ahora.
  int received = 0;
}

class _ByteRange {
  const _ByteRange(this.start, this.end);

  final int start;
  final int? end;

  int? get length => end == null ? null : end! - start + 1;

  static _ByteRange? parse(String? value) {
    if (value == null || value.isEmpty) return null;
    final match = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(value);
    if (match == null) return null;
    final start = int.tryParse(match.group(1)!);
    final rawEnd = match.group(2)!;
    final end = rawEnd.isEmpty ? null : int.tryParse(rawEnd);
    if (start == null || (end != null && end < start)) return null;
    return _ByteRange(start, end);
  }

  _ByteRange resolve({int? contentLength, int? responseLength}) {
    if (end != null) return this;
    if (contentLength != null && contentLength > start) {
      return _ByteRange(start, contentLength - 1);
    }
    if (responseLength != null && responseLength > 0) {
      return _ByteRange(start, start + responseLength - 1);
    }
    return this;
  }

  /// Primer pedazo de como mucho [size] bytes; el mismo tramo si no se
  /// conoce su fin.
  _ByteRange firstChunk(int size) {
    final last = end;
    if (last == null) return this;
    return _ByteRange(start, min(last, start + size - 1));
  }

  /// Pedazo que sigue a [previous] dentro de este tramo; null al terminar.
  _ByteRange? chunkAfter(_ByteRange previous, int size) {
    final last = end;
    final previousEnd = previous.end;
    if (last == null || previousEnd == null || previousEnd >= last) {
      return null;
    }
    final nextStart = previousEnd + 1;
    return _ByteRange(nextStart, min(last, nextStart + size - 1));
  }

  String contentRangeHeader(int? contentLength) {
    final resolvedEnd = end?.toString() ?? '*';
    final total = contentLength?.toString() ?? '*';
    return 'bytes $start-$resolvedEnd/$total';
  }
}

bool _usesYoutubeQueryRange(Uri uri) {
  final client = uri.queryParameters['c'];
  return client != null && client.toUpperCase() != 'ANDROID';
}

Uri _uriWithRange(Uri uri, _ByteRange range) {
  return uri.replace(
    queryParameters: {
      ...uri.queryParameters,
      'range': '${range.start}-${range.end?.toString() ?? ''}',
    },
  );
}

String? _tokenFromPath(List<String> pathSegments) {
  if (pathSegments.length != 1) return null;
  final fileName = pathSegments.single;
  final dot = fileName.lastIndexOf('.');
  if (dot <= 0) return null;
  return fileName.substring(0, dot);
}

String _extensionForMimeType(String? mimeType) {
  final normalized = mimeType?.toLowerCase() ?? '';
  if (normalized.startsWith('video/mp4')) return 'mp4';
  if (normalized.contains('mp4') ||
      normalized.contains('m4a') ||
      normalized.contains('aac')) {
    return 'm4a';
  }
  if (normalized.contains('webm') || normalized.contains('opus')) {
    return 'webm';
  }
  if (normalized.contains('mpeg') || normalized.contains('mp3')) return 'mp3';
  return 'audio';
}
