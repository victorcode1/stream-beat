const _signatureParameters = {'rs', 'sig', 'signature', 'lsig', 'expire'};

/// Version de la direccion de una imagen que se puede guardar en la cache.
///
/// Las direcciones firmadas caducan: la miniatura de un video se cambia por la
/// publica del mismo video. Null si no hay una equivalente sin firma.
String? storableArtworkUrl(String url) {
  if (url.isEmpty) return url;
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.endsWith('googlevideo.com')) return null;
  if (!uri.queryParameters.keys.any(_signatureParameters.contains)) return url;

  final path = uri.pathSegments;
  final isVideo =
      uri.host.endsWith('ytimg.com') &&
      path.length >= 3 &&
      (path.first == 'vi' || path.first == 'vi_webp');
  return isVideo ? 'https://i.ytimg.com/vi/${path[1]}/hqdefault.jpg' : null;
}
