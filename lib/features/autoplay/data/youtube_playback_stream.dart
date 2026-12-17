import 'dart:convert';

import 'package:flow_music/core/audio/mobile_audio_quality.dart';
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
    final player = await _visionOsPlayer(httpClient, videoId);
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
) async {
  final visitorData = await _visitorData(client);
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

/// Audio de visionOS leido sin youtube_explode, para cuando su parser falla.
Future<StreamManifest?> _visionOsAudioManifest(String videoId) async {
  final client = http.Client();
  try {
    final player = await _visionOsPlayer(client, videoId);
    if (player == null) return null;
    final audio = parseAudioFormats(videoId, player);
    return audio.isEmpty ? null : StreamManifest(audio);
  } catch (error) {
    debugPrint('visionOS audio fallback failed for $videoId: $error');
    return null;
  } finally {
    client.close();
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

String? _cachedVisitorData;

/// Identificador de visitante anonimo; sin el, YouTube responde
/// LOGIN_REQUIRED. Es el mismo que usa youtube_explode.
Future<String> _visitorData(http.Client client) async {
  final cached = _cachedVisitorData;
  if (cached != null) return cached;
  final response = await client
      .get(
        Uri.parse('https://www.youtube.com/sw.js_data'),
        headers: const {'User-Agent': _visionOsUserAgent},
      )
      .timeout(const Duration(seconds: 10));
  var body = response.body;
  if (body.startsWith(")]}'")) body = body.substring(4);
  final data = jsonDecode(body) as List<dynamic>;
  return _cachedVisitorData = data[0][2][0][0][13] as String;
}

/// Manifiesto para reproducir o descargar el audio de [videoId].
///
/// Prueba primero el cliente de visionOS y, si no trae audio, vuelve a los
/// clientes por defecto de youtube_explode.
Future<StreamManifest> getPlaybackManifest(
  StreamClient streams,
  String videoId,
) async {
  try {
    final manifest = await streams.getManifest(
      videoId,
      ytClients: [youtubeVisionOsClient],
    );
    if (manifest.audioOnly.isNotEmpty) return manifest;
  } catch (error) {
    debugPrint('visionOS manifest failed for $videoId: $error');
    final fallback = await _visionOsAudioManifest(videoId);
    if (fallback != null) return fallback;
  }
  return streams.getManifest(videoId);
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
