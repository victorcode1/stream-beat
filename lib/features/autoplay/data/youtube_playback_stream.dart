import 'package:flutter/foundation.dart';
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
    return (appleCompatible.isEmpty ? manifest.audioOnly : appleCompatible)
        .withHighestBitrate();
  }

  if (manifest.muxed.isNotEmpty) {
    return manifest.muxed.sortByBitrate().last;
  }
  return null;
}
