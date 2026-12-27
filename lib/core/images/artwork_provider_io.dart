import 'dart:async';
import 'dart:ui' as ui;

import 'package:flow_music/core/images/artwork_store_io.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Caratula remota que se guarda en disco. Ver [ArtworkStore.load] para el
/// significado de [lightUrl] y [preferLight].
ImageProvider<Object> artworkProvider(
  String url, {
  String? lightUrl,
  Future<bool> Function()? preferLight,
}) => CachedArtworkProvider(url, lightUrl: lightUrl, preferLight: preferLight);

Future<int> artworkCacheSizeBytes() => ArtworkStore.shared.sizeBytes();

Future<void> clearArtworkCache() => ArtworkStore.shared.clear();

/// Equivalente a [NetworkImage] que pasa por [ArtworkStore].
///
/// Dos proveedores son iguales si comparten [url]: elegir la version ligera o
/// la normal ocurre al cargar, asi que cambiar de red no cambia la imagen que
/// ya esta en pantalla.
@immutable
class CachedArtworkProvider extends ImageProvider<CachedArtworkProvider> {
  CachedArtworkProvider(
    this.url, {
    this.lightUrl,
    this.preferLight,
    ArtworkStore? store,
  }) : _store = store ?? ArtworkStore.shared;

  final String url;
  final String? lightUrl;
  final Future<bool> Function()? preferLight;
  final ArtworkStore _store;

  @override
  Future<CachedArtworkProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    CachedArtworkProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: key._load(decode),
    scale: 1,
    debugLabel: key.url,
    informationCollector: () => [
      DiagnosticsProperty<ImageProvider>('Image provider', this),
    ],
  );

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    try {
      final bytes = await _store.load(
        url,
        lightUrl: lightUrl,
        preferLight: preferLight,
      );
      return await _decode(bytes, decode);
    } catch (_) {
      // Un fallo no debe quedar en memoria: el proximo intento vuelve a pedir.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  Future<ui.Codec> _decode(Uint8List bytes, ImageDecoderCallback decode) async {
    try {
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      // Un archivo dañado se borra para no fallar en cada apertura.
      await _store.discard(url);
      if (lightUrl case final light?) await _store.discard(light);
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CachedArtworkProvider &&
      other.url == url &&
      identical(other._store, _store);

  @override
  int get hashCode => Object.hash(url, _store);

  @override
  String toString() => 'CachedArtworkProvider("$url")';
}
