import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/theme/desktop_theme.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'modern_player_artwork.dart';
import 'track_change_transition.dart';
import 'youtube_embed_view_stub.dart'
    if (dart.library.js_interop) 'youtube_embed_view_web.dart';

class ModernPlayerWideLayout extends StatelessWidget {
  final ThemeData theme;
  final bool isDark;
  final bool showBackground;
  final Gradient? backgroundGradient;
  final Color? backgroundColor;
  final bool isLoading;

  /// La pista nueva se esta abriendo, pero ya hay caratula que mostrar: se
  /// atenua en vez de vaciar la pantalla.
  final bool isBusy;

  /// Identifica la cancion en pantalla, para animar el relevo de caratulas.
  final String trackKey;

  /// Sentido del cambio: adelante en la cola o de vuelta a la anterior.
  final bool forward;

  final String? webEmbedVideoId;
  final String? videoTitle;
  final String? videoAuthor;
  final String? thumbnailUrl;
  final VideoPlayerController? videoController;
  final Widget controls;

  /// Riel derecho del reproductor (cola "A continuación" / "Letra"), como en
  /// el mockup StreamBeat. Null en pantallas sin cola.
  final Widget? sideRail;

  /// Etiqueta de origen ("Reproduciendo desde…") mostrada sobre la carátula.
  final String? sourceLabel;

  const ModernPlayerWideLayout({
    super.key,
    required this.theme,
    required this.isDark,
    this.showBackground = true,
    this.backgroundGradient,
    this.backgroundColor,
    required this.isLoading,
    this.isBusy = false,
    this.trackKey = '',
    this.forward = true,
    this.webEmbedVideoId,
    this.videoTitle,
    this.videoAuthor,
    this.thumbnailUrl,
    this.videoController,
    required this.controls,
    this.sideRail,
    this.sourceLabel,
  });

  @override
  Widget build(BuildContext context) {
    final colors = theme.colorScheme;
    // Fondo inmersivo del mockup StreamBeat: base oscura con un resplandor
    // radial del color de marca arriba y otro tenue abajo.
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: showBackground ? backgroundGradient : null,
        color: showBackground ? backgroundColor ?? colors.surface : null,
      ),
      child: Stack(
        children: [
          if (showBackground)
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: const Alignment(0, -1.1),
                    radius: 1.1,
                    colors: [
                      colors.primary.withValues(alpha: isDark ? 0.26 : 0.12),
                      colors.primary.withValues(alpha: isDark ? 0.08 : 0.04),
                      Colors.transparent,
                    ],
                    stops: const [0, 0.4, 1],
                  ),
                ),
              ),
            ),
          if (isLoading)
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(
                    color: colors.primary,
                    strokeWidth: 3,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    LocaleKeys.loading.tr(),
                    style: theme.textTheme.titleMedium,
                  ),
                ],
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: _buildNowPlaying(context)),
                if (sideRail != null && webEmbedVideoId == null)
                  SizedBox(
                    width: FlowDesktopTheme.sideRailWidth,
                    child: Material(
                      color: colors.surfaceContainerLowest.withValues(
                        alpha: isDark ? 0.27 : 0.55,
                      ),
                      child: sideRail,
                    ),
                  ),
              ],
            ),
        ],
      ),
    );
  }

  /// Columna central del reproductor inmersivo: origen, carátula, y los
  /// controles (título + onda de progreso + transporte).
  ///
  /// En pantallas apaisadas y bajas (televisor, ventana achatada) la columna
  /// no cabe y los controles quedaban fuera de la pantalla: ahi la caratula
  /// pasa a la izquierda y los controles a la derecha, todo a la vista sin
  /// desplazarse. Se decide por el espacio disponible, no por plataforma.
  Widget _buildNowPlaying(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final short =
            constraints.maxHeight < _stackedMinHeight &&
            constraints.maxWidth >= _sideBySideMinWidth;
        return short ? _buildSideBySide(constraints) : _buildStacked();
      },
    );
  }

  /// Alto minimo para apilar caratula y controles sin desplazarse.
  static const double _stackedMinHeight = 640;

  /// Ancho minimo para poner caratula y controles lado a lado.
  static const double _sideBySideMinWidth = 640;

  Widget _buildStacked() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(40, 28, 40, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ..._sourceLabel(),
              // La caratula mide 300px como en el mockup, pero se encoge si
              // la ventana esta en su ancho minimo con el riel de cola
              // abierto: el reproductor se estrecha en vez de desbordar.
              _buildArtwork(300),
              const SizedBox(height: 28),
              _controlsOrStatus(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSideBySide(BoxConstraints constraints) {
    const padding = EdgeInsets.fromLTRB(36, 24, 36, 24);
    // La caratula llena el alto, pero nunca deja a los controles menos de
    // ~55% del ancho: con el riel de cola abierto el titulo se cortaba.
    final artSize = math
        .min(
          constraints.maxHeight - padding.vertical,
          (constraints.maxWidth - padding.horizontal) * 0.45,
        )
        .clamp(160.0, 360.0)
        .toDouble();
    return Padding(
      padding: padding,
      child: Row(
        children: [
          _buildArtwork(artSize),
          const SizedBox(width: 40),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [..._sourceLabel(), _controlsOrStatus()],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _sourceLabel() {
    if ((sourceLabel ?? '').isEmpty) return const [];
    return [
      Text(
        sourceLabel!.toUpperCase(),
        textAlign: TextAlign.center,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          letterSpacing: 1.6,
        ),
      ),
      const SizedBox(height: 20),
    ];
  }

  Widget _controlsOrStatus() =>
      webEmbedVideoId != null ? _buildWebEmbedStatus() : controls;

  Widget _buildArtwork(double size) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: size),
      child: AspectRatio(
        aspectRatio: 1,
        child: webEmbedVideoId == null
            ? Stack(
                fit: StackFit.expand,
                children: [
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 260),
                    opacity: isBusy ? 0.5 : 1,
                    child: TrackChangeTransition(
                      trackKey: trackKey.isNotEmpty
                          ? trackKey
                          : (thumbnailUrl ?? ''),
                      forward: forward,
                      expandToParent: true,
                      child: ModernPlayerArtwork(
                        theme: theme,
                        videoController: videoController,
                        thumbnailUrl: thumbnailUrl,
                        borderRadius: 18,
                      ),
                    ),
                  ),
                  if (isBusy)
                    Center(
                      child: SizedBox.square(
                        dimension: 32,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.6,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ),
                ],
              )
            : _buildWebEmbed(webEmbedVideoId!),
      ),
    );
  }

  Widget _buildWebEmbed(String videoId) {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: theme.colorScheme.primary.withValues(alpha: 0.22),
              blurRadius: 42,
              offset: const Offset(0, 20),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: YoutubeEmbedView(videoId: videoId),
      ),
    );
  }

  Widget _buildWebEmbedStatus() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.play_circle_rounded, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Text(
            videoTitle == null ? LocaleKeys.playing.tr() : 'YouTube',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}
