import 'dart:io';

import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/features/autoplay/data/autoplay_resolver.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:video_player/video_player.dart';

/// Comprueba en un Windows de verdad que el audio y el video suenan. No forma
/// parte de la app: la compila y ejecuta `.github/workflows/windows.yml`.
///
/// Escribe el resultado en el archivo de `PLAYBACK_REPORT` y sale con 0 si lo
/// obligatorio funciono. YouTube suele rechazar a los servidores de GitHub, asi
/// que la cancion solo se informa.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: SizedBox.shrink()));
  final report = File(Platform.environment['PLAYBACK_REPORT']!);
  var failed = false;

  Future<void> check(
    String name,
    Future<void> Function() body, {
    bool required = true,
  }) async {
    String result;
    try {
      await body().timeout(const Duration(seconds: 40));
      result = 'OK';
    } catch (error) {
      failed |= required;
      result = '${required ? 'FALLO' : 'AVISO'} $error';
    }
    await report.writeAsString('$name: $result\n', mode: FileMode.append);
  }

  await check('Motor de audio', initFlowAudioHandler);
  for (final MapEntry(:key, :value) in _streams.entries) {
    await check(key, () => _playsStream(value));
  }
  await check('Video de internet', () => _playsVideo(_openRemoteVideo));
  await check('Video descargado', () => _playsVideo(_openLocalVideo));
  await check('Cancion de YouTube', _playsSong, required: false);
  exit(failed ? 1 : 0);
}

const _streams = {
  'Emisora MP3': 'https://icecast.radiofrance.fr/fip-midfi.mp3',
  'Emisora AAC': 'https://icecast.radiofrance.fr/fip-hifi.aac',
  'Emisora HLS': 'https://stream.radiofrance.fr/fip/fip.m3u8',
};

Future<void> _playsStream(String url) async {
  await flowAudioHandler.playUrl(
    url: url,
    id: url,
    title: 'Prueba',
    artist: '',
    mimeType: url.endsWith('.m3u8') ? 'application/vnd.apple.mpegurl' : null,
  );
  await _advances();
}

Future<void> _playsSong() async {
  final song = await resolveAudioFor(
    const YouTubeSearchSuggestion(
      videoId: 'dQw4w9WgXcQ',
      displayText: 'Prueba',
      channelTitle: '',
      thumbnailUrl: '',
    ),
  );
  if (song == null) throw StateError('YouTube no entrego la cancion');
  await flowAudioHandler.playUrl(
    url: song.audioUrl,
    id: song.videoId,
    title: 'Prueba',
    artist: '',
    mimeType: song.mimeType,
    requestHeaders: song.requestHeaders,
    proxyRemoteSource: true,
  );
  await _advances();
  await flowAudioHandler.seek(const Duration(seconds: 90));
  await _advances(from: const Duration(seconds: 90));
}

/// La posicion solo avanza si el sistema recibe el sonido.
Future<void> _advances({Duration from = Duration.zero}) {
  final target = from + const Duration(seconds: 3);
  return flowAudioHandler.player.onPositionChanged.firstWhere(
    (position) => position >= target,
  );
}

final _videoUrl = Uri.parse(
  'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4',
);

Future<VideoPlayerController> _openRemoteVideo() async =>
    VideoPlayerController.networkUrl(_videoUrl);

Future<VideoPlayerController> _openLocalVideo() async {
  final client = HttpClient();
  final response = await (await client.getUrl(_videoUrl)).close();
  final file = File('${Directory.systemTemp.path}/streambeat_prueba.mp4');
  await response.pipe(file.openWrite());
  client.close();
  return VideoPlayerController.file(file);
}

/// Dice en que paso se quedo para distinguir abrir de reproducir.
Future<void> _playsVideo(Future<VideoPlayerController> Function() open) async {
  const stepTimeout = Duration(seconds: 15);
  final video = await open();
  await video.initialize().timeout(
    stepTimeout,
    onTimeout: () => throw StateError('El video no abre'),
  );
  if (!video.value.isInitialized) throw StateError('Windows no abre el video');
  runApp(
    Directionality(
      textDirection: TextDirection.ltr,
      child: ProviderScope(child: VideoPlayer(video)),
    ),
  );
  await video.play();
  final elapsed = Stopwatch()..start();
  while ((await video.position ?? Duration.zero) < const Duration(seconds: 1)) {
    if (elapsed.elapsed > stepTimeout) {
      throw StateError('El video abre pero no avanza: ${video.value}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  await video.dispose();
}
