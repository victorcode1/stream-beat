/// Copia guardada de una cancion escuchada hace poco.
class RecentAudio {
  const RecentAudio({
    required this.filePath,
    required this.fullQuality,
    this.duration,
  });

  final String filePath;

  /// Falso si se guardo en la calidad baja que se usa con datos moviles.
  final bool fullQuality;
  final Duration? duration;
}

/// La web reproduce con el reproductor embebido: no hay nada que guardar.
Future<RecentAudio?> recentAudioFor(String videoId) async => null;

Future<void> keepListenedAudio(
  String videoId, {
  required Future<bool> Function() canDownload,
}) async {}

void offerRecentAudio({
  required String videoId,
  required String url,
  Map<String, String> requestHeaders = const {},
  String? mimeType,
  int? contentLength,
}) {}

void watchRecentAudio({
  required bool Function(String videoId) isInUse,
  required void Function() onCleared,
}) {}

Future<void> discardRecentAudio(String videoId) async {}

Future<void> clearRecentAudio() async {}

Future<({int count, int bytes})> recentAudioUsage() async =>
    (count: 0, bytes: 0);
