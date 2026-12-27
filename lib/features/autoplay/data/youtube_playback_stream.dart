import 'dart:async';
import 'dart:convert';

import 'package:flow_music/core/connectivity/request_timeouts.dart';
import 'package:flow_music/core/audio/mobile_audio_quality.dart';
import 'package:flow_music/features/autoplay/data/shared_youtube_client.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';

const _visionOsUserAgent =
    'Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 '
    '(KHTML, like Gecko) Version/26.0 Safari/605.1.15';

/// Cliente de YouTube para visionOS, el mismo que usa yt-dlp por defecto
/// desde diciembre de 2026.
///
/// Entrega el audio (m4a/webm) con enlaces directos, sin reto de JavaScript
/// ni PO token. Los clientes que trae youtube_explode 3.1.0 empezaron a
/// recibir 403 o enlaces cifrados sin host, y la app dejo de sonar.
final youtubeVisionOsClient = YoutubeApiClient(
  {
    'context': {
      'client': {
        'clientName': 'VISIONOS',
        'clientVersion': '1.02',
        'deviceMake': 'Apple',
        'deviceModel': 'RealityDevice17,1',
        'userAgent': _visionOsUserAgent,
        'osName': 'visionOS',
        'osVersion': '26.5.23O471',
        'hl': 'en',
        'gl': 'US',
        'timeZone': 'UTC',
        'utcOffsetMinutes': 0,
      },
    },
  },
  'https://www.youtube.com/youtubei/v1/player?prettyPrint=false',
  headers: const {
    'User-Agent': _visionOsUserAgent,
    'X-YouTube-Client-Name': '101',
    'X-YouTube-Client-Version': '1.02',
  },
);

/// Lista HLS (`.m3u8`) con video y audio de [videoId] para el modo video.
///
/// Los archivos con video y audio juntos dejaron de servirse a los clientes
/// de youtube_explode; el cliente de visionOS si entrega esta lista, que
/// AVPlayer y ExoPlayer reproducen de forma nativa y adaptan a la conexion.
/// Devuelve null si YouTube no la ofrece.
Future<String?> fetchVisionOsHlsUrl(
  String videoId, {
  http.Client? client,
}) async {
  final httpClient = client ?? http.Client();
  try {
    final visitor = await _visitorFor(httpClient);
    final player = await _visionOsPlayer(httpClient, videoId, visitor.id);
    return player == null ? null : parseHlsManifestUrl(player);
  } catch (error) {
    debugPrint('visionOS HLS failed for $videoId: $error');
    return null;
  } finally {
    if (client == null) httpClient.close();
  }
}

/// Respuesta de `/player` del cliente de visionOS, o null si no es 200.
Future<Map<String, dynamic>?> _visionOsPlayer(
  http.Client client,
  String videoId,
  String visitorData,
) async {
  final context = Map<String, dynamic>.of(
    youtubeVisionOsClient.payload['context']['client'] as Map<String, dynamic>,
  )..['visitorData'] = visitorData;
  final response = await client
      .post(
        Uri.parse(youtubeVisionOsClient.apiUrl),
        headers: {
          ...youtubeVisionOsClient.headers.cast<String, String>(),
          'Content-Type': 'application/json',
          'Origin': 'https://www.youtube.com',
          'X-Goog-Visitor-Id': visitorData,
        },
        body: jsonEncode({
          'context': {'client': context},
          'videoId': videoId,
          'contentCheckOk': true,
          'racyCheckOk': true,
        }),
      )
      .timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) return null;
  return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
}

/// Pistas de solo audio de una respuesta de `/player`.
///
/// youtube_explode 3.1.0 falla ("Null check operator") al leer la lista HLS
/// de los videos generados al vuelo (`otf`), cuyas pistas de video no traen
/// tamano, y descarta tambien el audio, que si viene completo. Aqui se lee
/// directo de `adaptiveFormats`.
@visibleForTesting
List<AudioOnlyStreamInfo> parseAudioFormats(
  String videoId,
  Map<String, dynamic> playerResponse,
) {
  final status = playerResponse['playabilityStatus'];
  if (status is! Map || status['status'] != 'OK') return const [];
  final streaming = playerResponse['streamingData'];
  final formats = streaming is Map ? streaming['adaptiveFormats'] : null;
  if (formats is! List) return const [];

  final streams = <AudioOnlyStreamInfo>[];
  for (final format in formats.whereType<Map>()) {
    // Los videos doblados traen una pista por idioma; solo sirve la original.
    final track = format['audioTrack'];
    if (track is Map && track['audioIsDefault'] == false) continue;
    final mime = format['mimeType'];
    final url = format['url'];
    final length = int.tryParse('${format['contentLength']}');
    if (mime is! String || !mime.startsWith('audio/')) continue;
    if (url is! String || url.isEmpty || length == null) continue;
    final MediaType codec;
    try {
      codec = MediaType.parse(mime);
    } on FormatException {
      continue;
    }
    streams.add(
      AudioOnlyStreamInfo(
        VideoId(videoId),
        format['itag'] as int? ?? 0,
        Uri.parse(url),
        StreamContainer.parse(codec.subtype),
        FileSize(length),
        Bitrate(format['bitrate'] as int? ?? 0),
        codec.parameters['codecs'] ?? '',
        format['audioQuality'] as String? ?? '',
        const [],
        codec,
        null,
      ),
    );
  }
  return streams;
}

/// Titulo, autor y duracion que YouTube manda junto con los enlaces.
class YoutubeSongDetails {
  const YoutubeSongDetails({
    required this.title,
    required this.author,
    this.duration,
  });

  final String title;
  final String author;
  final Duration? duration;
}

/// Enlaces de audio de un video y, si vinieron en la respuesta, sus datos.
class YoutubePlayback {
  const YoutubePlayback({required this.manifest, this.details});

  final StreamManifest manifest;
  final YoutubeSongDetails? details;
}

@visibleForTesting
YoutubeSongDetails? parseSongDetails(Map<String, dynamic> playerResponse) {
  final details = playerResponse['videoDetails'];
  if (details is! Map) return null;
  final title = details['title'];
  if (title is! String || title.trim().isEmpty) return null;
  final author = details['author'];
  final seconds = int.tryParse('${details['lengthSeconds']}') ?? 0;
  return YoutubeSongDetails(
    title: title.trim(),
    author: author is String ? author.trim() : '',
    duration: seconds > 0 ? Duration(seconds: seconds) : null,
  );
}

/// Visitantes distintos que se prueban antes de pasar al respaldo.
const _maxVisitors = 3;

/// Audio de visionOS pedido directo a `/player`, sin youtube_explode.
///
/// YouTube limita a algunos visitantes anonimos: les da enlaces que solo
/// sirven el principio de la cancion y rechazan el resto con 403. Por eso el
/// primer enlace de cada visitante se comprueba, y si falla se pide otro
/// visitante. Con [verify] se comprueba aunque el visitante ya sirviera antes.
/// Devuelve null si no hay audio que se pueda usar, y lanza el error si la red
/// falla dos veces.
Future<YoutubePlayback?> _directPlayback(
  http.Client client,
  String videoId, {
  required bool verify,
}) async {
  try {
    for (var attempt = 1; attempt <= _maxVisitors; attempt++) {
      final visitor = await _visitorFor(client);
      final player = await _visionOsPlayer(client, videoId, visitor.id);
      if (player == null) return null;
      final audio = parseAudioFormats(videoId, player);
      if (audio.isEmpty) {
        final status = player['playabilityStatus'];
        final code = status is Map ? status['status'] : null;
        final reason = status is Map ? status['reason'] : null;
        debugPrint('visionOS gave no audio for $videoId: $code $reason');
        // Con un visitante que ya sirvio, el problema es la cancion.
        if (visitor.works && code != 'LOGIN_REQUIRED') return null;
        visitor.rejected = true;
        continue;
      }
      if (verify || !visitor.works) {
        final accepted = await _servesWholeStream(client, audio.first);
        if (accepted == false) {
          debugPrint('YouTube visitor rejected for $videoId, try $attempt');
          visitor.rejected = true;
          continue;
        }
        if (accepted == true) visitor.works = true;
      }
      return YoutubePlayback(
        manifest: StreamManifest(audio),
        details: parseSongDetails(player),
      );
    }
  } on TimeoutException {
    rethrow;
  } on http.ClientException {
    rethrow;
  } catch (error) {
    debugPrint('visionOS direct audio failed for $videoId: $error');
  }
  return null;
}

/// [_directPlayback], repetido una vez si falla la red. El respaldo baja unas
/// 20 veces mas: con la red asi tardaria minutos y tampoco llegaria.
Future<YoutubePlayback?> _directPlaybackWithRetry(
  http.Client client,
  String videoId, {
  required bool verify,
}) async {
  try {
    return await _directPlayback(client, videoId, verify: verify);
  } on Exception catch (error) {
    debugPrint('visionOS audio for $videoId hit a network error: $error');
    return _directPlayback(client, videoId, verify: verify);
  }
}

/// Pide los dos ultimos bytes de [stream]: los enlaces limitados aceptan el
/// principio (y un `HEAD`), pero no el final.
///
/// Devuelve null si la red no respondio a tiempo: no prueba nada contra el
/// enlace, y el respaldo (que baja mucho mas) empeoraria una red lenta.
Future<bool?> _servesWholeStream(
  http.Client client,
  AudioOnlyStreamInfo stream,
) async {
  final last = stream.size.totalBytes - 1;
  final separator = stream.url.hasQuery ? '&' : '?';
  final range = 'range=${last > 0 ? last - 1 : 0}-$last';
  final url = Uri.parse('${stream.url}$separator$range');
  try {
    final response = await client.get(url).timeout(const Duration(seconds: 4));
    return response.statusCode < 400;
  } on Exception {
    return null;
  }
}

/// Enlace HLS de una respuesta de `/player`, solo si el video se puede ver.
@visibleForTesting
String? parseHlsManifestUrl(Map<String, dynamic> playerResponse) {
  final status = playerResponse['playabilityStatus'];
  if (status is! Map || status['status'] != 'OK') return null;
  final streaming = playerResponse['streamingData'];
  if (streaming is! Map) return null;
  final url = streaming['hlsManifestUrl'];
  return url is String && url.isNotEmpty ? url : null;
}

/// Identificador de visitante anonimo; sin el, YouTube responde
/// LOGIN_REQUIRED. Es el mismo que usa youtube_explode.
class _Visitor {
  _Visitor(this.id);

  final String id;

  /// Un enlace suyo sirvio la cancion completa.
  bool works = false;

  /// YouTube lo limita: el siguiente pedido busca otro.
  bool rejected = false;
}

Future<_Visitor>? _visitorRequest;

/// Visitante de la sesion. Las peticiones simultaneas comparten una sola
/// descarga; un fallo o un visitante rechazado no quedan guardados.
Future<_Visitor> _visitorFor(http.Client client) async {
  while (true) {
    final request = _visitorRequest ??= _fetchVisitorData(
      client,
    ).then(_Visitor.new);
    try {
      final visitor = await request;
      if (!visitor.rejected) return visitor;
    } catch (_) {
      if (identical(_visitorRequest, request)) _visitorRequest = null;
      rethrow;
    }
    if (identical(_visitorRequest, request)) _visitorRequest = null;
  }
}

@visibleForTesting
void resetVisitorData() => _visitorRequest = null;

Future<String> _fetchVisitorData(http.Client client) async {
  final response = await client
      .get(
        Uri.parse('https://www.youtube.com/sw.js_data'),
        headers: const {'User-Agent': _visionOsUserAgent},
      )
      .timeout(requestTimeout);
  var body = response.body;
  if (body.startsWith(")]}'")) body = body.substring(4);
  final data = jsonDecode(body) as List<dynamic>;
  return data[0][2][0][0][13] as String;
}

/// Enlaces y datos para reproducir o descargar el audio de [videoId].
///
/// Primero pregunta directo a `/player` (~17 KB). `youtube_explode` baja antes
/// la pagina completa del video (~345 KB, y procesarla traba la interfaz), asi
/// que solo queda de respaldo: con el cliente de visionOS y luego con los suyos.
/// El respaldo es para cuando YouTube rechaza el pedido, no para una red caida.
///
/// [verify] comprueba siempre que el enlace sirva la cancion completa; cuesta
/// un viaje de red mas, asi que se usa al reintentar y no al tocar una cancion.
Future<YoutubePlayback> loadYoutubePlayback(
  StreamClient streams,
  String videoId, {
  bool verify = false,
  http.Client? client,
}) async {
  final direct = await _directPlaybackWithRetry(
    client ?? sharedYoutubeHttpClient,
    videoId,
    verify: verify,
  );
  if (direct != null) return direct;
  try {
    final manifest = await streams
        .getManifest(videoId, ytClients: [youtubeVisionOsClient])
        .timeout(youtubePageTimeout);
    if (manifest.audioOnly.isNotEmpty) {
      return YoutubePlayback(manifest: manifest);
    }
  } catch (error) {
    debugPrint('visionOS manifest failed for $videoId: $error');
  }
  return YoutubePlayback(
    manifest: await streams.getManifest(videoId).timeout(youtubePageTimeout),
  );
}

/// Selects a YouTube stream that the current platform can actually consume.
///
/// YouTube currently rejects the adaptive `audioOnly` URLs returned to the
/// package's clients with HTTP 403 unless a GVS PO token is supplied. Muxed
/// MP4 streams are still playable and AVPlayer can use their audio track, so
/// Apple platforms prefer the lowest-bitrate muxed stream to avoid downloading
/// unnecessary video data.
StreamInfo? pickYoutubePlaybackStream(
  StreamManifest manifest, {
  required bool preferMuxed,
  int? bitrateBudget,
}) {
  if (preferMuxed && manifest.muxed.isNotEmpty) {
    return manifest.muxed.sortByBitrate().last;
  }

  if (manifest.audioOnly.isNotEmpty) {
    final appleCompatible = manifest.audioOnly.where(
      (stream) =>
          stream.container == StreamContainer.mp4 ||
          stream.codec.subtype == 'mp4a.40.2',
    );
    final candidates = appleCompatible.isEmpty
        ? manifest.audioOnly
        : appleCompatible;
    if (bitrateBudget != null) {
      final selected = pickBitrateWithinBudget(
        candidates,
        bitrateBudget,
        (stream) => stream.bitrate.bitsPerSecond,
      );
      if (selected != null) return selected;
    }
    return candidates.withHighestBitrate();
  }

  if (manifest.muxed.isNotEmpty) {
    return manifest.muxed.sortByBitrate().last;
  }
  return null;
}
