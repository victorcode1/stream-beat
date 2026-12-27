import 'package:flow_music/core/images/artwork_provider_stub.dart'
    if (dart.library.io) 'package:flow_music/core/images/artwork_provider_io.dart';
import 'package:flutter/widgets.dart';

export 'package:flow_music/core/images/artwork_provider_stub.dart'
    if (dart.library.io) 'package:flow_music/core/images/artwork_provider_io.dart'
    show artworkProvider;

/// Caratula de una cancion, album o artista.
///
/// Se usa igual que [Image.network], pero la imagen queda guardada en disco y
/// no se descarga otra vez al volver a abrir la app.
class ArtworkImage extends StatelessWidget {
  const ArtworkImage(
    this.url, {
    super.key,
    this.lightUrl,
    this.preferLight,
    this.width,
    this.height,
    this.fit,
    this.alignment = Alignment.center,
    this.cacheWidth,
    this.filterQuality = FilterQuality.medium,
    this.gaplessPlayback = false,
    this.excludeFromSemantics = false,
    this.loadingBuilder,
    this.errorBuilder,
  });

  final String url;

  /// La misma imagen con menos peso, para cuando [preferLight] lo pida.
  final String? lightUrl;
  final Future<bool> Function()? preferLight;

  final double? width;
  final double? height;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final int? cacheWidth;
  final FilterQuality filterQuality;
  final bool gaplessPlayback;
  final bool excludeFromSemantics;
  final ImageLoadingBuilder? loadingBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;

  @override
  Widget build(BuildContext context) => Image(
    image: ResizeImage.resizeIfNeeded(
      cacheWidth,
      null,
      artworkProvider(url, lightUrl: lightUrl, preferLight: preferLight),
    ),
    width: width,
    height: height,
    fit: fit,
    alignment: alignment,
    filterQuality: filterQuality,
    gaplessPlayback: gaplessPlayback,
    excludeFromSemantics: excludeFromSemantics,
    loadingBuilder: loadingBuilder,
    errorBuilder: errorBuilder,
  );
}
