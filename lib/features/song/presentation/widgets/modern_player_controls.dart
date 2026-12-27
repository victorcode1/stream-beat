import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/core/utils/tv_mode.dart';
import 'package:flow_music/features/home/presentation/providers/desktop_queue_rail.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'track_change_transition.dart';
import 'artist_name_button.dart';

class ModernPlayerControls extends StatelessWidget {
  final ThemeData theme;
  final bool isDark;
  final Duration effectiveDuration;
  final Duration position;
  final bool isPlaying;

  /// La cancion aun no suena: el boton principal muestra el progreso.
  final bool isLoading;

  /// La cancion no se pudo reproducir: el boton principal reintenta.
  final bool playbackFailed;
  final bool isMuted;
  final double volume;
  final VoidCallback onTogglePlayPause;
  final ValueChanged<Duration> onSeek;
  final VoidCallback onSkipBackward;
  final VoidCallback onSkipForward;
  final VoidCallback onToggleMute;
  final ValueChanged<double> onVolumeChanged;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final bool repeatEnabled;
  final VoidCallback? onToggleRepeat;
  final bool shuffleEnabled;
  final VoidCallback? onShuffle;
  final String? title;
  final String? author;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;

  /// Identifica la cancion, para animar el relevo de titulo y artista.
  final String trackKey;

  /// Sentido del cambio: adelante en la cola o de vuelta a la anterior.
  final bool forward;

  /// Variante de escritorio: titulo centrado con barras de ecualizador,
  /// selector Audio/Video y fila de controles secundarios, como en el mockup
  /// "Escritorio · Reproduciendo". En movil nada de esto cabe.
  final bool wide;

  /// Reproduciendo el video en vez de solo el audio.
  final bool isVideo;

  /// Alterna entre audio y video. En escritorio este era el unico control que
  /// no tenia donde vivir: los chips del pie solo se dibujan en movil.
  final VoidCallback? onToggleVideo;

  /// Abre o pliega el riel de cola.
  final VoidCallback? onToggleQueue;

  /// Velocidad de reproduccion actual (1.0 = normal).
  final double playbackRate;

  /// Cicla la velocidad de reproduccion.
  final VoidCallback? onCyclePlaybackRate;

  const ModernPlayerControls({
    super.key,
    required this.theme,
    required this.isDark,
    required this.effectiveDuration,
    required this.position,
    required this.isPlaying,
    this.isLoading = false,
    this.playbackFailed = false,
    required this.isMuted,
    required this.volume,
    required this.onTogglePlayPause,
    required this.onSeek,
    required this.onSkipBackward,
    required this.onSkipForward,
    required this.onToggleMute,
    required this.onVolumeChanged,
    this.onPrevious,
    this.onNext,
    this.repeatEnabled = false,
    this.onToggleRepeat,
    this.shuffleEnabled = false,
    this.onShuffle,
    this.title,
    this.author,
    this.isFavorite = false,
    this.onToggleFavorite,
    this.trackKey = '',
    this.forward = true,
    this.wide = false,
    this.isVideo = false,
    this.onToggleVideo,
    this.onToggleQueue,
    this.playbackRate = 1,
    this.onCyclePlaybackRate,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      // Sin panel: el control fluye con el fondo inmersivo (igual al mockup),
      // sin tarjeta redondeada ni sombra que lo separe del artwork.
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Titulo de la cancion + artista + favorito (diseno StreamBeat,
          // pantalla D): el protagonista del reproductor inmersivo, sobre la
          // onda de progreso.
          if ((title ?? '').isNotEmpty) ...[
            if (wide)
              // Escritorio: titulo centrado con las barras de ecualizador al
              // lado, como en el mockup. El favorito baja a la fila de
              // controles secundarios.
              TrackChangeTransition(
                trackKey: trackKey.isNotEmpty ? trackKey : (title ?? ''),
                forward: forward,
                slide: 0.10,
                scaleFrom: 0.98,
                duration: const Duration(milliseconds: 360),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _EqualizerBars(
                          playing: isPlaying,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            title!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineLarge?.copyWith(
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.34,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if ((author ?? '').isNotEmpty) ...[
                      const SizedBox(height: 8),
                      ArtistNameButton(
                        artist: author!,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                          color: theme.colorScheme.onSurface.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: TrackChangeTransition(
                      trackKey: trackKey.isNotEmpty ? trackKey : (title ?? ''),
                      forward: forward,
                      alignment: Alignment.centerLeft,
                      slide: 0.10,
                      scaleFrom: 0.98,
                      duration: const Duration(milliseconds: 360),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            title!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
                            ),
                          ),
                          if ((author ?? '').isNotEmpty) ...[
                            const SizedBox(height: 2),
                            ArtistNameButton(
                              artist: author!,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  if (onToggleFavorite != null)
                    IconButton(
                      tooltip: LocaleKeys.add_to_favorites.tr(),
                      onPressed: onToggleFavorite,
                      iconSize: 28,
                      icon: Icon(
                        isFavorite
                            ? Icons.favorite_rounded
                            : Icons.favorite_border_rounded,
                        color: isFavorite
                            ? const Color(0xFFFF4D6D)
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 14),
          ],
          // Selector Audio / Video del mockup, entre el titulo y la onda.
          if (wide && onToggleVideo != null) ...[
            _ModeToggle(
              theme: theme,
              isVideo: isVideo,
              onSelect: onToggleVideo!,
            ),
            const SizedBox(height: 22),
          ],
          Builder(
            builder: (_) {
              final hasDuration = effectiveDuration.inMilliseconds > 0;
              final maxMs = hasDuration
                  ? effectiveDuration.inMilliseconds.toDouble()
                  : 1.0;
              final positionMs = position.inMilliseconds.toDouble().clamp(
                0.0,
                maxMs,
              );
              final displayPosition =
                  hasDuration && position > effectiveDuration
                  ? effectiveDuration
                  : position;

              final progress = hasDuration
                  ? (positionMs / maxMs).clamp(0.0, 1.0)
                  : 0.0;

              return Column(
                children: [
                  _ProgressSeekBar(
                    progress: progress,
                    isPlaying: isPlaying,
                    activeColor: theme.colorScheme.primary,
                    inactiveColor: theme.colorScheme.onSurface.withValues(
                      alpha: 0.14,
                    ),
                    onSeek: hasDuration
                        ? (fraction) => onSeek(
                            Duration(milliseconds: (fraction * maxMs).round()),
                          )
                        : null,
                  ),
                  const SizedBox(height: 6),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _formatDuration(displayPosition),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.6,
                            ),
                          ),
                        ),
                        Text(
                          _formatDuration(effectiveDuration),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurface.withValues(
                              alpha: 0.6,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
          if (playbackFailed && !isLoading)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  LocaleKeys.song_playback_failed.tr(),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ),
          const SizedBox(height: 20),
          // Fila principal de transporte del diseno StreamBeat (pantalla D):
          // aleatorio · anterior · play (blanco) · siguiente · repetir.
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _ModeButton(
                tooltip: LocaleKeys.shuffle.tr(),
                icon: Icons.shuffle_rounded,
                active: shuffleEnabled,
                onPressed: onShuffle,
              ),
              IconButton(
                icon: const Icon(Icons.skip_previous_rounded),
                iconSize: 36,
                onPressed: onPrevious,
                color: onPrevious == null
                    ? theme.colorScheme.onSurface.withValues(alpha: 0.4)
                    : theme.colorScheme.onSurface.withValues(alpha: 0.85),
              ),
              // Boton principal del reproductor inmersivo: circulo blanco con
              // icono oscuro, tal como el diseno StreamBeat (pantalla D).
              Container(
                width: wide ? 62 : 72,
                height: wide ? 62 : 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.28),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                // En el televisor el foco arranca en play/pausa: lo primero
                // que se busca con el control remoto.
                child: TvInitialFocus(
                  builder: (focusNode) => IconButton(
                    focusNode: focusNode,
                    icon: _mainButtonIcon(),
                    tooltip: _mainButtonLabel(),
                    onPressed: onTogglePlayPause,
                    color: const Color(0xFF121212),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.skip_next_rounded),
                iconSize: 36,
                onPressed: onNext,
                color: onNext == null
                    ? theme.colorScheme.onSurface.withValues(alpha: 0.4)
                    : theme.colorScheme.onSurface.withValues(alpha: 0.85),
              ),
              _ModeButton(
                tooltip: LocaleKeys.repeat_song.tr(),
                icon: repeatEnabled
                    ? Icons.repeat_one_rounded
                    : Icons.repeat_rounded,
                active: repeatEnabled,
                onPressed: onToggleRepeat,
              ),
            ],
          ),
          // Fila de controles secundarios del mockup. Aqui viven el favorito y
          // la cola a la izquierda, y velocidad y volumen a la derecha — el
          // volumen ya llegaba a este widget pero no se dibujaba en ningun
          // sitio, asi que en escritorio no habia forma de ajustarlo.
          if (wide) ...[
            const SizedBox(height: 16),
            _SecondaryControls(
              theme: theme,
              isFavorite: isFavorite,
              onToggleFavorite: onToggleFavorite,
              onToggleQueue: onToggleQueue,
              playbackRate: playbackRate,
              onCyclePlaybackRate: onCyclePlaybackRate,
              isMuted: isMuted,
              volume: volume,
              onToggleMute: onToggleMute,
              onVolumeChanged: onVolumeChanged,
            ),
          ],
        ],
      ),
    );
  }

  Widget _mainButtonIcon() {
    final size = wide ? 32.0 : 40.0;
    if (isLoading) {
      return SizedBox.square(
        dimension: size,
        child: const Padding(
          padding: EdgeInsets.all(4),
          child: CircularProgressIndicator(
            strokeWidth: 3,
            color: Color(0xFF121212),
          ),
        ),
      );
    }
    final icon = switch ((playbackFailed, isPlaying)) {
      (true, _) => Icons.refresh_rounded,
      (_, true) => Icons.pause_rounded,
      _ => Icons.play_arrow_rounded,
    };
    return Icon(icon, size: size);
  }

  String _mainButtonLabel() {
    if (isLoading) return LocaleKeys.loading.tr();
    if (playbackFailed) return LocaleKeys.retry.tr();
    return isPlaying ? LocaleKeys.pause.tr() : LocaleKeys.play.tr();
  }

  String _formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);

    if (hours > 0) {
      return '$hours:${twoDigits(minutes)}:${twoDigits(seconds)}';
    }
    return '${twoDigits(minutes)}:${twoDigits(seconds)}';
  }
}

/// Barra de progreso fina del reproductor: la parte reproducida es un
/// degradado del acento y el punto de reproduccion brilla suavemente mientras
/// suena. Con el raton encima la pista se engrosa y el punto crece; tocar o
/// arrastrar busca esa posicion.
class _ProgressSeekBar extends StatefulWidget {
  const _ProgressSeekBar({
    required this.progress,
    required this.isPlaying,
    required this.activeColor,
    required this.inactiveColor,
    required this.onSeek,
  });

  final double progress;
  final bool isPlaying;
  final Color activeColor;
  final Color inactiveColor;
  final ValueChanged<double>? onSeek;

  @override
  State<_ProgressSeekBar> createState() => _ProgressSeekBarState();
}

class _ProgressSeekBarState extends State<_ProgressSeekBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  bool _hovered = false;
  bool _dragging = false;
  bool _focused = false;

  /// Salto de cada flecha del control remoto: 2% de la cancion.
  static const _keyStep = 0.02;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final onSeek = widget.onSeek;
    if (onSeek == null || event is KeyUpEvent) return KeyEventResult.ignored;
    final step = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => -_keyStep,
      LogicalKeyboardKey.arrowRight => _keyStep,
      _ => null,
    };
    if (step == null) return KeyEventResult.ignored;
    onSeek((widget.progress + step).clamp(0.0, 1.0));
    return KeyEventResult.handled;
  }

  @override
  void initState() {
    super.initState();
    if (widget.isPlaying) _glow.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _ProgressSeekBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying == oldWidget.isPlaying) return;
    if (widget.isPlaying) {
      _glow.repeat(reverse: true);
    } else {
      _glow.stop();
    }
  }

  @override
  void dispose() {
    _glow.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final active = _hovered || _dragging || _focused;

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        void seek(double dx) {
          if (widget.onSeek == null || width <= 0) return;
          widget.onSeek!((dx / width).clamp(0.0, 1.0));
        }

        final bar = MouseRegion(
          cursor: widget.onSeek == null
              ? MouseCursor.defer
              : SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: (d) => seek(d.localPosition.dx),
            onHorizontalDragStart: (_) => setState(() => _dragging = true),
            onHorizontalDragUpdate: (d) => seek(d.localPosition.dx),
            onHorizontalDragEnd: (_) => setState(() => _dragging = false),
            child: RepaintBoundary(
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: active ? 1 : 0),
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOut,
                builder: (context, emphasis, _) => SizedBox(
                  height: 28,
                  width: width,
                  child: CustomPaint(
                    painter: _ProgressPainter(
                      progress: widget.progress,
                      glow: _glow,
                      emphasis: emphasis,
                      activeColor: widget.activeColor,
                      inactiveColor: widget.inactiveColor,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        // Con el control remoto la barra se enfoca y las flechas adelantan o
        // retroceden; arriba y abajo siguen moviendo el foco.
        return Focus(
          canRequestFocus: widget.onSeek != null,
          onKeyEvent: _onKey,
          onFocusChange: (value) => setState(() => _focused = value),
          child: bar,
        );
      },
    );
  }
}

class _ProgressPainter extends CustomPainter {
  _ProgressPainter({
    required this.progress,
    required this.glow,
    required this.emphasis,
    required this.activeColor,
    required this.inactiveColor,
  }) : super(repaint: glow);

  final double progress;
  final Animation<double> glow;

  /// 0 en reposo, 1 con el raton encima o arrastrando.
  final double emphasis;
  final Color activeColor;
  final Color inactiveColor;

  @override
  void paint(Canvas canvas, Size size) {
    final centerY = size.height / 2;
    final trackHeight = 4 + 2 * emphasis;
    final radius = Radius.circular(trackHeight / 2);
    final thumbRadius = 6 + 2 * emphasis;
    // El punto no se sale por los extremos.
    final usable = size.width - thumbRadius * 2;
    final x = thumbRadius + usable * progress.clamp(0.0, 1.0);

    final track = RRect.fromLTRBR(
      0,
      centerY - trackHeight / 2,
      size.width,
      centerY + trackHeight / 2,
      radius,
    );
    canvas.drawRRect(track, Paint()..color = inactiveColor);

    if (x > 0) {
      final played = RRect.fromLTRBR(
        0,
        centerY - trackHeight / 2,
        x,
        centerY + trackHeight / 2,
        radius,
      );
      canvas.drawRRect(
        played,
        Paint()
          ..shader = LinearGradient(
            colors: [activeColor.withValues(alpha: 0.45), activeColor],
          ).createShader(Rect.fromLTRB(0, 0, x, size.height)),
      );
    }

    // Halo que respira mientras suena.
    final halo = 0.18 + 0.22 * glow.value;
    canvas.drawCircle(
      Offset(x, centerY),
      thumbRadius + 6 + 3 * glow.value,
      Paint()
        ..color = activeColor.withValues(alpha: halo)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    canvas.drawCircle(
      Offset(x, centerY),
      thumbRadius,
      Paint()..color = activeColor,
    );
    canvas.drawCircle(
      Offset(x, centerY),
      thumbRadius * 0.42,
      Paint()..color = Colors.white.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(_ProgressPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.glow != glow ||
        oldDelegate.emphasis != emphasis ||
        oldDelegate.activeColor != activeColor ||
        oldDelegate.inactiveColor != inactiveColor;
  }
}

/// Barras de ecualizador junto al titulo, como en el mockup.
///
/// Solo animan mientras suena: en pausa se quedan quietas a media altura, para
/// que el movimiento signifique algo en vez de ser adorno permanente.
class _EqualizerBars extends StatefulWidget {
  const _EqualizerBars({required this.playing, required this.color});

  final bool playing;
  final Color color;

  @override
  State<_EqualizerBars> createState() => _EqualizerBarsState();
}

class _EqualizerBarsState extends State<_EqualizerBars>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  /// Periodo y desfase de cada barra, para que no latan al unisono.
  static const _bars = <({double period, double delay})>[
    (period: 0.70, delay: 0.00),
    (period: 0.90, delay: 0.15),
    (period: 0.60, delay: 0.30),
    (period: 0.80, delay: 0.10),
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    if (widget.playing) _controller.repeat();
  }

  @override
  void didUpdateWidget(_EqualizerBars old) {
    super.didUpdateWidget(old);
    if (widget.playing == old.playing) return;
    if (widget.playing) {
      _controller.repeat();
    } else {
      _controller.stop();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 16,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final bar in _bars)
                Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Container(
                    width: 3,
                    height: 16 * _heightFactor(bar.period, bar.delay),
                    decoration: BoxDecoration(
                      color: widget.color,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// Onda triangular entre 0.3 y 1.0, como el keyframe `eqbar` del mockup.
  double _heightFactor(double period, double delay) {
    if (!widget.playing) return 0.55;
    final t = ((_controller.value + delay) / period) % 1.0;
    final wave = t < 0.5 ? t * 2 : (1 - t) * 2;
    return 0.3 + wave * 0.7;
  }
}

/// Selector de pastilla Audio / Video.
class _ModeToggle extends StatelessWidget {
  const _ModeToggle({
    required this.theme,
    required this.isVideo,
    required this.onSelect,
  });

  final ThemeData theme;
  final bool isVideo;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: theme.colorScheme.onSurface.withValues(alpha: 0.1),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ModeOption(
            theme: theme,
            icon: Icons.music_note_rounded,
            label: LocaleKeys.audio.tr(),
            selected: !isVideo,
            onTap: isVideo ? onSelect : null,
          ),
          _ModeOption(
            theme: theme,
            icon: Icons.videocam_rounded,
            label: LocaleKeys.video.tr(),
            selected: isVideo,
            onTap: isVideo ? null : onSelect,
          ),
        ],
      ),
    );
  }
}

class _ModeOption extends StatelessWidget {
  const _ModeOption({
    required this.theme,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final ThemeData theme;
  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = selected
        ? const Color(0xFF121212)
        : theme.colorScheme.onSurface.withValues(alpha: 0.75);

    return Material(
      color: selected ? Colors.white : Colors.transparent,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: foreground),
              const SizedBox(width: 7),
              Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fila inferior del reproductor de escritorio: favorito y cola a la
/// izquierda; velocidad y volumen a la derecha.
class _SecondaryControls extends StatelessWidget {
  const _SecondaryControls({
    required this.theme,
    required this.isFavorite,
    required this.onToggleFavorite,
    required this.onToggleQueue,
    required this.playbackRate,
    required this.onCyclePlaybackRate,
    required this.isMuted,
    required this.volume,
    required this.onToggleMute,
    required this.onVolumeChanged,
  });

  final ThemeData theme;
  final bool isFavorite;
  final VoidCallback? onToggleFavorite;
  final VoidCallback? onToggleQueue;
  final double playbackRate;
  final VoidCallback? onCyclePlaybackRate;
  final bool isMuted;
  final double volume;
  final VoidCallback onToggleMute;
  final ValueChanged<double> onVolumeChanged;

  @override
  Widget build(BuildContext context) {
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.6);

    // Wrap en vez de Row: en columnas angostas (televisor, ventana estrecha)
    // los dos grupos bajan de linea en vez de desbordar.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 4,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onToggleFavorite != null)
              IconButton(
                tooltip: LocaleKeys.add_to_favorites.tr(),
                iconSize: 20,
                color: isFavorite ? const Color(0xFFFF4D6D) : muted,
                icon: Icon(
                  isFavorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                ),
                onPressed: onToggleFavorite,
              ),
            if (onToggleQueue != null)
              TapRegion(
                groupId: desktopQueueTapGroup,
                child: IconButton(
                  tooltip: LocaleKeys.queue.tr(),
                  iconSize: 20,
                  color: muted,
                  icon: const Icon(Icons.queue_music_rounded),
                  onPressed: onToggleQueue,
                ),
              ),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (onCyclePlaybackRate != null) ...[
              Tooltip(
                message: LocaleKeys.playback_speed.tr(),
                child: OutlinedButton(
                  onPressed: onCyclePlaybackRate,
                  style: OutlinedButton.styleFrom(
                    minimumSize: Size.zero,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 4,
                    ),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: muted,
                    side: BorderSide(
                      color: theme.colorScheme.onSurface.withValues(
                        alpha: 0.16,
                      ),
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                  child: Text(
                    '${playbackRate.toStringAsFixed(playbackRate % 1 == 0 ? 1 : 2)}×',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: muted,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
            ],
            IconButton(
              tooltip: LocaleKeys.volume.tr(),
              iconSize: 19,
              color: muted,
              icon: Icon(
                isMuted || volume == 0
                    ? Icons.volume_off_rounded
                    : Icons.volume_up_rounded,
              ),
              onPressed: onToggleMute,
            ),
            // En el televisor el volumen va con el control remoto, y un
            // slider enfocable se comeria las flechas izquierda/derecha.
            if (!isTvDevice)
              SizedBox(
                width: 90,
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    trackHeight: 4,
                    activeTrackColor: theme.colorScheme.onSurface,
                    inactiveTrackColor: theme.colorScheme.onSurface.withValues(
                      alpha: 0.18,
                    ),
                    thumbColor: theme.colorScheme.onSurface,
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 12,
                    ),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 5.5,
                    ),
                  ),
                  child: Slider(
                    value: (isMuted ? 0.0 : volume).clamp(0.0, 1.0),
                    onChanged: onVolumeChanged,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// Boton de modo (aleatorio, repetir). Encendido se pinta con el color de
/// acento, fondo suave y un punto debajo; apagado queda atenuado, para que el
/// estado se distinga de un vistazo.
class _ModeButton extends StatelessWidget {
  const _ModeButton({
    required this.tooltip,
    required this.icon,
    required this.active,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final bool active;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final color = active
        ? colors.primary
        : colors.onSurface.withValues(alpha: onPressed == null ? 0.3 : 0.6);
    return Semantics(
      toggled: active,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          IconButton(
            tooltip: tooltip,
            icon: Icon(icon),
            iconSize: 26,
            onPressed: onPressed,
            color: color,
            style: IconButton.styleFrom(
              backgroundColor: active
                  ? colors.primary.withValues(alpha: 0.16)
                  : Colors.transparent,
            ),
          ),
          Positioned(
            bottom: -6,
            child: AnimatedOpacity(
              opacity: active ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: colors.primary,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
