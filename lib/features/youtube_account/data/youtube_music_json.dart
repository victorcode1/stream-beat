/// Lectura tolerante de las respuestas JSON de la API interna de YouTube
/// Music: cualquier campo puede faltar o cambiar de forma sin aviso.
library;

/// Primer mapa bajo la clave [key], buscando en profundidad.
Map<Object?, Object?>? ytFirst(Object? node, String key) {
  return ytCollect(node, key).firstOrNull;
}

/// Todos los mapas bajo la clave [key], en orden; no entra en ellos.
Iterable<Map<Object?, Object?>> ytCollect(Object? node, String key) sync* {
  if (node is List) {
    for (final entry in node) {
      yield* ytCollect(entry, key);
    }
    return;
  }
  if (node is! Map) return;
  final match = node[key];
  if (match is Map<Object?, Object?>) {
    yield match;
    return;
  }
  for (final value in node.values) {
    yield* ytCollect(value, key);
  }
}

/// Valor en la ruta [path] de mapas anidados; null si algo falta.
Object? ytPath(Object? node, List<String> path) {
  var current = node;
  for (final key in path) {
    if (current is! Map) return null;
    current = current[key];
  }
  return current;
}

/// Texto de un objeto `{runs: [...]}` o `{simpleText: ...}`, sin espacios de
/// sobra.
String ytText(Object? text) {
  if (text is! Map) return '';
  final simple = text['simpleText'];
  if (simple is String) return simple.trim();
  return ytRuns(text)
      .map((run) => run['text'])
      .whereType<String>()
      .join()
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

List<Map<Object?, Object?>> ytRuns(Object? text) {
  final runs = text is Map ? text['runs'] : null;
  if (runs is! List) return const [];
  return runs.whereType<Map<Object?, Object?>>().toList();
}

/// `browseId` de un `navigationEndpoint`.
String? ytBrowseId(Object? endpoint) {
  final id = ytPath(endpoint, const ['browseEndpoint', 'browseId']);
  return id is String && id.isNotEmpty ? id : null;
}

/// URL de la miniatura mas grande de un `thumbnail` o `thumbnailRenderer`.
String ytThumbnail(Object? node) {
  final thumbnails = ytFirst(node, 'thumbnail')?['thumbnails'];
  if (thumbnails is! List || thumbnails.isEmpty) return '';
  final url = ytPath(thumbnails.last, const ['url']);
  return url is String ? url : '';
}

/// Id de la lista que reproduce el boton de una tarjeta o encabezado.
String? ytPlayPlaylistId(Object? node) {
  for (final watch in ytCollect(node, 'watchPlaylistEndpoint')) {
    final id = watch['playlistId'];
    // Los mixes (`RD...`) no son la lista del album.
    if (id is String && id.isNotEmpty && !id.startsWith('RD')) return id;
  }
  return null;
}
