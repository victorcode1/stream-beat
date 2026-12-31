import 'dart:io';

import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Comprueba en un Windows de verdad que las emisoras suenan. No forma
/// parte de la app: la compila y ejecuta `.github/workflows/windows.yml`.
///
/// Escribe el resultado en el archivo de `PLAYBACK_REPORT` y sale con 0 si todo
/// funciono.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ProviderScope(child: SizedBox.shrink()));
  final report = File(Platform.environment['PLAYBACK_REPORT']!);
  var failed = false;

  Future<void> check(String name, Future<void> Function() body) async {
    String result;
    try {
      await body().timeout(const Duration(seconds: 40));
      result = 'OK';
    } catch (error) {
      failed = true;
      result = 'FALLO $error';
    }
    await report.writeAsString('$name: $result\n', mode: FileMode.append);
  }

  await check('Motor de audio', initFlowAudioHandler);
  for (final MapEntry(:key, :value) in _streams.entries) {
    await check(key, () => _playsStream(value));
  }
  await check('Detener y volver a sonar', _stopsAndResumes);
  await check('Aviso de emisora caida', _reportsDeadStation);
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

Future<void> _stopsAndResumes() async {
  await flowAudioHandler.stop();
  await Future<void>.delayed(const Duration(seconds: 1));
  await flowAudioHandler.play();
  await _advances();
}

Future<void> _reportsDeadStation() async {
  try {
    await _playsStream('https://icecast.radiofrance.fr/no-existe.mp3');
  } on PlatformException {
    return;
  }
  throw StateError('Una emisora inexistente no dio error');
}

/// La posicion solo avanza si el sistema recibe el sonido.
Future<void> _advances() {
  return flowAudioHandler.player.onPositionChanged.firstWhere(
    (position) => position >= const Duration(seconds: 3),
  );
}
