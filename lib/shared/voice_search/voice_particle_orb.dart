import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flow_music/shared/voice_search/voice_search_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Esfera de particulas que vibra con la voz mientras se escucha.
///
/// - Preparando: las particulas llegan desde fuera y forman la esfera.
/// - Escuchando: respira en silencio; al hablar se infla, gira mas rapido y
///   la superficie ondula con el volumen del microfono.
/// - Terminando: se recoge girando, como si se tragara la frase.
/// - Sin microfono: queda quieta y apagada.
///
/// Con «reducir movimiento» ([animate] en false) no corre el reloj: solo se
/// repinta cuando cambia el volumen.
class VoiceParticleOrb extends StatelessWidget {
  const VoiceParticleOrb({
    super.key,
    required this.controller,
    this.animate = true,
    this.particleCount = 1400,
  });

  final VoiceSearchController controller;
  final bool animate;
  final int particleCount;

  @override
  Widget build(BuildContext context) {
    return ParticleOrb(
      listenable: controller,
      target: () => _targetFor(controller),
      animate: animate,
      particleCount: particleCount,
    );
  }
}

/// Hacia donde se mueve la esfera: [energy] la infla y ondula (0..1),
/// [gather] la reune (0 dispersa, 1 esfera completa) y [dim] la apaga.
typedef ParticleOrbTarget = ({double energy, double gather, double dim});

/// Esfera de particulas que sigue el [target] cada vez que [listenable]
/// avisa un cambio. La usan la busqueda por voz y el reconocimiento de
/// canciones.
class ParticleOrb extends StatefulWidget {
  const ParticleOrb({
    super.key,
    required this.listenable,
    required this.target,
    this.animate = true,
    this.particleCount = 1400,
  });

  final Listenable listenable;
  final ParticleOrbTarget Function() target;
  final bool animate;
  final int particleCount;

  @override
  State<ParticleOrb> createState() => _ParticleOrbState();
}

class _ParticleOrbState extends State<ParticleOrb>
    with SingleTickerProviderStateMixin {
  late final _OrbCloud _cloud = _OrbCloud.generate(widget.particleCount);
  late final Ticker _ticker = createTicker(_onTick);
  final _frame = ValueNotifier<int>(0);
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_onTarget);
    _onTarget();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant ParticleOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_onTarget);
      widget.listenable.addListener(_onTarget);
      _onTarget();
    }
    _syncTicker();
  }

  void _syncTicker() {
    if (widget.animate && !_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    } else if (!widget.animate && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _onTarget() {
    _cloud.target = widget.target();
    if (!widget.animate) {
      // Sin reloj, el cambio se aplica de golpe.
      _cloud
        ..energy = _cloud.target.energy
        ..gather = _cloud.target.gather
        ..dim = _cloud.target.dim;
      _frame.value++;
    }
  }

  void _onTick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    _cloud.step(dt);
    _frame.value++;
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_onTarget);
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: CustomPaint(
        painter: _OrbPainter(
          cloud: _cloud,
          repaint: _frame,
          accent: colors.primary,
          dot: Color.lerp(colors.onSurface, colors.primary, 0.18)!,
        ),
        size: Size.infinite,
      ),
    );
  }
}

/// Hacia donde se mueve la esfera segun la fase de la busqueda.
ParticleOrbTarget _targetFor(VoiceSearchController controller) {
  return switch (controller.phase) {
    VoiceSearchPhase.preparing => (energy: 0.0, gather: 0.55, dim: 0.0),
    VoiceSearchPhase.listening => (
      energy: controller.intensity.clamp(0.0, 1.0),
      gather: 1.0,
      dim: 0.0,
    ),
    VoiceSearchPhase.finishing => (energy: 0.15, gather: 0.35, dim: 0.0),
    VoiceSearchPhase.done => (energy: 0.0, gather: 0.35, dim: 0.0),
    VoiceSearchPhase.unavailable => (energy: 0.0, gather: 0.85, dim: 1.0),
  };
}

class _OrbCloud {
  _OrbCloud(this.xyz, this.seed, this.accent)
    : points = [
        for (var b = 0; b < _OrbPainter.bands * 2; b++)
          Float32List(xyz.length ~/ 3 * 2),
      ],
      counts = List<int>.filled(_OrbPainter.bands * 2, 0);

  /// Puntos de una esfera de Fibonacci (radio 1): x, y, z seguidos.
  factory _OrbCloud.generate(int count) {
    final random = Random(7);
    final xyz = Float32List(count * 3);
    final seed = Float32List(count * 2);
    final accent = Uint8List(count);
    final golden = pi * (3 - sqrt(5));
    for (var i = 0; i < count; i++) {
      final y = 1 - (i + 0.5) / count * 2;
      final r = sqrt(1 - y * y);
      final a = golden * i;
      xyz[i * 3] = cos(a) * r;
      xyz[i * 3 + 1] = y;
      xyz[i * 3 + 2] = sin(a) * r;
      // Fase propia y cuanto se dispara hacia fuera con la voz.
      seed[i * 2] = random.nextDouble() * pi * 2;
      seed[i * 2 + 1] = pow(random.nextDouble(), 3).toDouble();
      accent[i] = random.nextDouble() < 0.22 ? 1 : 0;
    }
    return _OrbCloud(xyz, seed, accent);
  }

  final Float32List xyz;
  final Float32List seed;
  final Uint8List accent;

  /// Buffers del pintor por banda de profundidad (normal y acento).
  final List<Float32List> points;
  final List<int> counts;

  ParticleOrbTarget target = (energy: 0.0, gather: 0.55, dim: 0.0);

  /// Volumen suavizado: sube rapido al hablar y baja despacio.
  double energy = 0;

  /// 1 = esfera formada; menos, las particulas estan dispersas.
  double gather = 0;
  double dim = 0;
  double time = 0;
  double spin = 0;

  void step(double dt) {
    time += dt;
    final rise = target.energy > energy ? 14.0 : 3.5;
    energy += (target.energy - energy) * (1 - exp(-rise * dt));
    gather += (target.gather - gather) * (1 - exp(-3.2 * dt));
    dim += (target.dim - dim) * (1 - exp(-4 * dt));
    // Gira mas rapido con la voz y al recogerse.
    final collapsing = (1 - gather).clamp(0.0, 1.0);
    spin += dt * (0.35 + energy * 2.4 + collapsing * 3) * (1 - dim * 0.9);
  }
}

class _OrbPainter extends CustomPainter {
  _OrbPainter({
    required this.cloud,
    required Listenable repaint,
    required this.accent,
    required this.dot,
  }) : super(repaint: repaint);

  static const bands = 4;
  static const _bandAlpha = [0.18, 0.38, 0.65, 0.95];
  static const _bandSize = [1.4, 1.9, 2.5, 3.2];
  static const _tilt = 0.42;

  final _OrbCloud cloud;
  final Color accent;
  final Color dot;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final base = size.shortestSide * 0.32;
    final energy = cloud.energy;
    final gather = cloud.gather;
    final dim = cloud.dim;
    final t = cloud.time;
    final breath = 0.025 * sin(t * 1.6) * (1 - dim);
    final radius = base * (0.55 + gather * 0.45 + energy * 0.22 + breath);

    _paintGlow(canvas, center, radius, energy, dim);

    final cosS = cos(cloud.spin);
    final sinS = sin(cloud.spin);
    final cosT = cos(_tilt);
    final sinT = sin(_tilt);
    final scatter = (1 - gather).clamp(0.0, 1.0);
    final counts = cloud.counts..fillRange(0, cloud.counts.length, 0);
    final xyz = cloud.xyz;
    final seed = cloud.seed;
    final count = xyz.length ~/ 3;

    for (var i = 0; i < count; i++) {
      final x = xyz[i * 3];
      final y = xyz[i * 3 + 1];
      final z = xyz[i * 3 + 2];
      final phase = seed[i * 2];
      final reach = seed[i * 2 + 1];

      // Ondas que recorren la superficie; su altura la marca la voz.
      final wave =
          sin(y * 7 + t * 5.5 + phase * 0.3) * 0.55 +
          sin(atan2(z, x) * 5 - t * 3.8) * 0.45;
      final spike = reach * energy * 0.9 * (0.6 + 0.4 * sin(t * 9 + phase));
      final shimmer = 0.012 * sin(t * 2.3 + phase) * (1 - dim);
      final lift =
          1 + energy * 0.2 * wave + spike + shimmer + scatter * reach * 1.6;

      // Giro sobre Y y luego inclinacion sobre X.
      final rx = x * cosS + z * sinS;
      final rz = -x * sinS + z * cosS;
      final ry = y * cosT - rz * sinT;
      final rz2 = y * sinT + rz * cosT;

      final perspective = 1 / (1.9 - rz2 * 0.55);
      final px = center.dx + rx * lift * radius * perspective * 1.6;
      final py = center.dy + ry * lift * radius * perspective * 1.6;

      final depth = ((rz2 + 1) / 2).clamp(0.0, 0.999);
      final band = (depth * bands).floor() + cloud.accent[i] * bands;
      final c = counts[band]++;
      cloud.points[band][c * 2] = px;
      cloud.points[band][c * 2 + 1] = py;
    }

    final grey = Color.lerp(dot, Colors.grey, dim)!;
    final accentNow = Color.lerp(accent, Colors.grey, dim)!;
    final fade = (0.35 + gather * 0.65) * (1 - dim * 0.55);
    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var b = 0; b < bands * 2; b++) {
      if (counts[b] == 0) continue;
      final depthBand = b % bands;
      final isAccent = b >= bands;
      final boost = isAccent ? 1 + energy * 0.6 : 1.0;
      paint
        ..color = (isAccent ? accentNow : grey).withValues(
          alpha: (_bandAlpha[depthBand] * fade * boost).clamp(0.0, 1.0),
        )
        ..strokeWidth = _bandSize[depthBand] * (isAccent ? 1.2 + energy : 1);
      canvas.drawRawPoints(
        PointMode.points,
        Float32List.sublistView(cloud.points[b], 0, counts[b] * 2),
        paint,
      );
    }
  }

  void _paintGlow(
    Canvas canvas,
    Offset center,
    double radius,
    double energy,
    double dim,
  ) {
    final strength = (0.16 + energy * 0.4) * (1 - dim);
    if (strength <= 0.01) return;
    final glowRadius = radius * (1.9 + energy * 0.6);
    canvas.drawCircle(
      center,
      glowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            accent.withValues(alpha: strength),
            accent.withValues(alpha: strength * 0.35),
            accent.withValues(alpha: 0),
          ],
          stops: const [0, 0.45, 1],
        ).createShader(Rect.fromCircle(center: center, radius: glowRadius)),
    );
  }

  @override
  bool shouldRepaint(covariant _OrbPainter oldDelegate) {
    return oldDelegate.cloud != cloud ||
        oldDelegate.accent != accent ||
        oldDelegate.dot != dot;
  }
}
