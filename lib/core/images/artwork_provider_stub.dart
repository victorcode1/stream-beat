import 'package:flutter/widgets.dart';

/// En la web el navegador ya guarda las imagenes, asi que se piden como
/// siempre y siempre en su version normal.
ImageProvider<Object> artworkProvider(
  String url, {
  String? lightUrl,
  Future<bool> Function()? preferLight,
}) => NetworkImage(url);

Future<int> artworkCacheSizeBytes() async => 0;

Future<void> clearArtworkCache() async {}
