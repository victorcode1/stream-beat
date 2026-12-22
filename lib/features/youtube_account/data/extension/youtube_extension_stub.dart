/// Fuera del navegador no hay extension.
bool get youtubeExtensionInstalled => false;

Future<Map<String, Object?>> callYouTubeExtension(
  String type, [
  Map<String, Object?> payload = const {},
]) => throw UnsupportedError('La extension solo existe en la web');

/// Descarga la extension que publica la propia web.
void downloadYouTubeExtension() =>
    throw UnsupportedError('Solo existe en la web');

/// Recarga la pagina para que entre la extension recien instalada.
void reloadPage() => throw UnsupportedError('Solo existe en la web');
