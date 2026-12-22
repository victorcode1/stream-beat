import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Donde esta el planeta de Radios en pantalla (null fuera de Radios). La
/// esfera vuela hasta ahi y se convierte en el planeta; al salir, vuelve.
final particlePlanetTarget = ValueNotifier<Rect?>(null);

/// Duracion de la transformacion esfera <-> planeta.
const particleMorphDuration = Duration(milliseconds: 1100);

/// Envuelve el planeta: avisa a la esfera de su posicion y lo hace aparecer
/// cuando llegan las particulas (tras [delay]).
class PlanetMorphAnchor extends StatefulWidget {
  const PlanetMorphAnchor({
    super.key,
    required this.child,
    this.delay = const Duration(milliseconds: 650),
  });

  final Widget child;

  /// Espera antes de mostrar el planeta; cero si no hay esfera.
  final Duration delay;

  @override
  State<PlanetMorphAnchor> createState() => _PlanetMorphAnchorState();
}

class _PlanetMorphAnchorState extends State<PlanetMorphAnchor>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  late final Animation<double> _curve = CurvedAnimation(
    parent: _intro,
    curve: Curves.easeOutBack,
  );
  Timer? _delay;

  /// Planetas montados, del mas antiguo al mas nuevo. Solo el ultimo (la
  /// pantalla de arriba) atrae a la esfera; al cerrarse, vuelve al anterior.
  static final _active = <_PlanetMorphAnchorState>[];

  @override
  void initState() {
    super.initState();
    _active.add(this);
    _delay = Timer(widget.delay, () {
      if (mounted) _intro.forward();
    });
  }

  void _report() {
    if (!mounted || !identical(_active.last, this)) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    if (particlePlanetTarget.value != rect) particlePlanetTarget.value = rect;
  }

  @override
  void dispose() {
    _delay?.cancel();
    _intro.dispose();
    // Al salir la esfera vuelve al planeta de abajo o a su sitio. Se avisa
    // despues del cuadro: ahora el arbol se esta desmontando y no admite
    // cambios.
    final wasTop = identical(_active.last, this);
    _active.remove(this);
    if (wasTop) {
      final mine = particlePlanetTarget.value;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (particlePlanetTarget.value != mine) return;
        if (_active.isEmpty) {
          particlePlanetTarget.value = null;
        } else {
          _active.last._report();
        }
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    return AnimatedBuilder(
      animation: _curve,
      child: widget.child,
      builder: (context, child) {
        final t = _curve.value;
        return Opacity(
          opacity: _intro.value,
          child: Transform.scale(scale: 0.7 + 0.3 * t, child: child),
        );
      },
    );
  }
}

/// Esfera de particulas que gira despacio. Al pasar el mouse o el dedo, las
/// particulas cercanas se apartan y se arremolinan, dejando estelas y rizos;
/// luego vuelven poco a poco a su sitio. Va en su propia capa, aparte de la
/// red de [ParticlesFly], y no recibe toques: el puntero le llega por
/// [pointer].
///
/// Pensada para gastar poca bateria:
/// - En reposo se repinta a [idleFps] con un temporizador, no en cada refresco
///   de pantalla (que en iPhone puede ser 120 Hz). Solo mientras hay
///   remolinos sube a [activeFps].
/// - Se detiene con la app en segundo plano o con «reducir movimiento».
/// - Reutiliza los mismos buffers en cada cuadro: no crea basura.
/// - La fisica solo corre mientras quedan particulas fuera de su sitio.
/// - Pinta con `drawRawPoints`, una llamada por banda de profundidad.
class ParticleSphere extends StatefulWidget {
  const ParticleSphere({
    super.key,
    this.pointer,
    this.visible = true,
    this.particleCount = 3200,
    this.opacity = 0.55,
    this.paused = false,
    this.idleFps = 30,
    this.activeFps = 60,
  });

  /// Posicion del mouse o del dedo en la pantalla; null si no hay.
  final ValueListenable<Offset?>? pointer;

  /// Oculta la esfera sin desmontarla: conserva su giro y no gasta nada.
  final bool visible;

  /// Puntos de la nube.
  final int particleCount;

  /// Opacidad general de la capa.
  final double opacity;

  /// Detiene la animacion (p. ej. con «reducir movimiento»).
  final bool paused;

  /// Cuadros por segundo en reposo: el giro es tan lento que 30 bastan.
  final int idleFps;

  /// Cuadros por segundo mientras las particulas se mueven por el puntero.
  final int activeFps;

  @override
  State<ParticleSphere> createState() => _ParticleSphereState();
}

class _ParticleSphereState extends State<ParticleSphere> {
  /// Una vuelta completa cada minuto y medio.
  static const _turnMs = 90000;

  /// Fraccion de vuelta (0..1); cada cambio repinta.
  final _turn = ValueNotifier<double>(0);
  final _clock = Stopwatch();
  late final AppLifecycleListener _lifecycle;
  late _SphereCloud _cloud;
  Timer? _timer;
  int _timerFps = 0;

  /// Avance de la transformacion en planeta (0 esfera, 1 planeta).
  double _morph = 0;
  double _morphGoal = 0;

  bool get _morphing => _morph != _morphGoal;

  /// Ya es el planeta: no hay nada que pintar ni que animar.
  bool get _hidden => _morph == 1 && _morphGoal == 1;

  @override
  void initState() {
    super.initState();
    _cloud = _SphereCloud.generate(widget.particleCount);
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _syncTimer());
    widget.pointer?.addListener(_onPointer);
    particlePlanetTarget.addListener(_onPlanet);
    _onPlanet();
    _syncTimer();
  }

  bool get _windowVisible {
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) return true;
    // Una ventana de escritorio puede seguir visible aunque pierda el foco.
    if (kIsWeb || state != AppLifecycleState.inactive) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.macOS ||
      TargetPlatform.windows ||
      TargetPlatform.linux => true,
      _ => false,
    };
  }

  void _onPlanet() {
    final planet = particlePlanetTarget.value;
    if (planet != null) _cloud.planet = planet;
    final wasHidden = _hidden;
    _morphGoal = planet == null ? 0 : 1;
    if (wasHidden != _hidden) _rebuild();
    // Sin animaciones el cambio es inmediato.
    if (widget.paused || !widget.visible) _morph = _morphGoal;
    _cloud.morph = Curves.easeInOutCubic.transform(_morph);
    _syncTimer();
  }

  /// Repinta el widget; si el arbol esta ocupado, al terminar el cuadro.
  void _rebuild() {
    if (!mounted) return;
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.idle ||
        phase == SchedulerPhase.postFrameCallbacks) {
      setState(() {});
    } else {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
    }
  }

  /// Avanza un cuadro del temporizador (1/fps segundos).
  void _stepMorph() {
    if (!_morphing || _timerFps == 0) return;
    final step = 1000 / _timerFps / particleMorphDuration.inMilliseconds;
    _morph = _morphGoal > _morph
        ? min(_morphGoal, _morph + step)
        : max(_morphGoal, _morph - step);
    _cloud.morph = Curves.easeInOutCubic.transform(_morph);
    if (_hidden) {
      _syncTimer();
      _rebuild();
    }
  }

  @override
  void didUpdateWidget(covariant ParticleSphere oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.particleCount != widget.particleCount) {
      _cloud = _SphereCloud.generate(widget.particleCount);
    }
    if (oldWidget.pointer != widget.pointer) {
      oldWidget.pointer?.removeListener(_onPointer);
      widget.pointer?.addListener(_onPointer);
    }
    _syncTimer();
  }

  void _onPointer() {
    if (!widget.visible) return;
    final position = widget.pointer?.value;
    _cloud.movePointer(position);
    if (position != null) _syncTimer();
  }

  bool get _running =>
      _windowVisible && widget.visible && !widget.paused && !_hidden;

  bool get _fast => _cloud.active || _morphing;

  /// Corre solo con la ventana visible y sin pausa; al parar conserva el angulo.
  void _syncTimer() {
    if (!_running) {
      _stopTimer();
      _clock.stop();
      return;
    }
    _clock.start();
    final fps = (_fast ? widget.activeFps : widget.idleFps).clamp(1, 120);
    if (_timer != null && _timerFps == fps) return;
    _stopTimer();
    _timerFps = fps;
    _timer = Timer.periodic(Duration(microseconds: 1000000 ~/ fps), (_) {
      _stepMorph();
      _turn.value = (_clock.elapsedMilliseconds % _turnMs) / _turnMs;
      if (_timer == null) return;
      // Al calmarse los remolinos vuelve al ritmo de reposo (y viceversa).
      final wanted = _fast ? widget.activeFps : widget.idleFps;
      if (wanted != _timerFps) _syncTimer();
    });
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
    _timerFps = 0;
  }

  @override
  void dispose() {
    widget.pointer?.removeListener(_onPointer);
    particlePlanetTarget.removeListener(_onPlanet);
    _stopTimer();
    _lifecycle.dispose();
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible || _hidden) return const SizedBox.expand();
    final colors = Theme.of(context).colorScheme;
    return IgnorePointer(
      child: RepaintBoundary(
        child: Opacity(
          opacity: widget.opacity.clamp(0.0, 1.0),
          child: CustomPaint(
            size: Size.infinite,
            painter: _SpherePainter(
              cloud: _cloud,
              turn: _turn,
              dotColor: colors.onSurface,
              accentColor: colors.primary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Puntos de la nube, su desplazamiento por el puntero y los buffers de
/// dibujo. Todo en listas planas que se reutilizan.
class _SphereCloud {
  _SphereCloud(this.xyz, this.accent, this.noise)
    : offset = Float32List(xyz.length ~/ 3 * 2),
      velocity = Float32List(xyz.length ~/ 3 * 2),
      buffers = [
        for (var b = 0; b < _SpherePainter._bands * 2; b++)
          Float32List(xyz.length ~/ 3 * 2),
      ],
      counts = List<int>.filled(_SpherePainter._bands * 2, 0);

  /// Posicion en reposo: x, y, z seguidos, en una esfera de radio 1.
  final Float32List xyz;

  /// Que puntos se pintan con el color de acento.
  final Uint8List accent;

  /// Direccion y fase propias de cada punto para el «esponjado»: al mover
  /// el puntero la esfera se infla en una nube difusa y luego se recoge.
  final Float32List noise;

  /// Cuanto esta inflada la nube (0 = esfera limpia).
  double excitement = 0;

  /// Remolinos que deja el puntero a su paso: x, y, radio y vida (0..1).
  /// Atraen las particulas a un aro y las hacen girar: los rizos.
  static const maxVortices = 24;
  final vortices = Float32List(maxVortices * 4);
  int _nextVortex = 0;
  double _travel = 0;
  final _random = Random(11);

  /// Transformacion en planeta (ya suavizada) y donde esta el planeta.
  double morph = 0;
  Rect? planet;

  /// Escala de los remolinos; la fija el pintor segun el tamano.
  double vortexScale = 1;

  bool get hasVortices {
    for (var v = 0; v < maxVortices; v++) {
      if (vortices[v * 4 + 3] > 0) return true;
    }
    return false;
  }

  /// Desplazamiento en pantalla (px) y su velocidad, por punto.
  final Float32List offset;
  final Float32List velocity;

  /// Puntos proyectados por banda; se reutilizan en cada cuadro.
  final List<Float32List> buffers;
  final List<int> counts;

  /// Puntero actual y su movimiento desde el ultimo cuadro.
  Offset? pointer;
  Offset _lastPointer = Offset.zero;
  Offset pointerDelta = Offset.zero;

  /// Hay particulas fuera de su sitio (o un puntero encima).
  bool disturbed = false;

  bool get active =>
      disturbed || pointer != null || excitement > 0.002 || hasVortices;

  int get length => xyz.length ~/ 3;

  void movePointer(Offset? position) {
    if (position != null && pointer != null) {
      final delta = position - _lastPointer;
      pointerDelta += delta;
      // Mover el puntero infla la nube; quedarse quieto no.
      excitement = min(1, excitement + delta.distance * 0.0015);
      // Cada tramo recorrido deja un remolino cerca del camino.
      _travel += delta.distance;
      final step = 22 * vortexScale;
      while (_travel > step) {
        _travel -= step;
        _spawnVortex(position);
      }
    }
    pointer = position;
    if (position != null) _lastPointer = position;
  }

  void _spawnVortex(Offset at) {
    final spread = 40 * vortexScale;
    final v = _nextVortex * 4;
    vortices[v] = at.dx + (_random.nextDouble() * 2 - 1) * spread;
    vortices[v + 1] = at.dy + (_random.nextDouble() * 2 - 1) * spread;
    vortices[v + 2] = (6 + _random.nextDouble() * 16) * vortexScale;
    vortices[v + 3] = 1;
    _nextVortex = (_nextVortex + 1) % maxVortices;
  }

  factory _SphereCloud.generate(int count) {
    final random = Random(7);
    final xyz = Float32List(count * 3);
    final accent = Uint8List(count);
    final noise = Float32List(count * 3);
    for (var i = 0; i < count; i++) {
      // Direcciones uniformes: dos tercios en la cascara y el resto
      // rellenando el volumen, para que el centro no quede vacio.
      final u = random.nextDouble() * 2 - 1;
      final theta = random.nextDouble() * pi * 2;
      final ring = sqrt(1 - u * u);
      final radius = random.nextDouble() < 0.66
          ? 0.9 + 0.1 * random.nextDouble()
          : pow(random.nextDouble(), 1 / 3) * 0.9;
      xyz[i * 3] = ring * cos(theta) * radius;
      xyz[i * 3 + 1] = u * radius;
      xyz[i * 3 + 2] = ring * sin(theta) * radius;
      accent[i] = random.nextDouble() < 0.05 ? 1 : 0;
      noise[i * 3] = random.nextDouble() * 2 - 1;
      noise[i * 3 + 1] = random.nextDouble() * 2 - 1;
      noise[i * 3 + 2] = random.nextDouble() * pi * 2;
    }
    return _SphereCloud(xyz, accent, noise);
  }
}

class _SpherePainter extends CustomPainter {
  _SpherePainter({
    required this.cloud,
    required this.turn,
    required this.dotColor,
    required this.accentColor,
  }) : super(repaint: turn);

  final _SphereCloud cloud;
  final ValueListenable<double> turn;
  final Color dotColor;
  final Color accentColor;

  /// Bandas de profundidad: las del fondo mas tenues y pequenas.
  static const _bands = 3;
  static const _bandAlpha = [0.28, 0.5, 0.82];
  static const _bandSize = [1.1, 1.5, 2.0];

  // Fisica del remolino (por cuadro).
  static const _spring = 0.006; // vuelta lenta a su sitio
  static const _damping = 0.94; // poco freno: siguen girando y hacen rizos
  static const _push = 1.1; // empuje hacia fuera del puntero
  static const _swirl = 1.6; // giro alrededor del puntero
  static const _drag = 0.5; // arrastre en la direccion del puntero
  static const _rest = 0.05; // por debajo de esto ya esta quieta
  static const _calm = 0.985; // cuanto dura el esponjado (por cuadro)
  static const _vortexFade = 0.012; // vida que pierde un remolino por cuadro
  static const _vortexPull = 0.2; // atraccion hacia el aro del remolino
  static const _vortexSpin = 2.4; // giro dentro del remolino
  static const _puff = 0.16; // cuanto se infla, en radios de la esfera

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final m = cloud.morph;
    final planet = cloud.planet;
    var radius = min(size.width, size.height) * 0.42;
    var center = Offset(size.width / 2, size.height * 0.42);
    if (m > 0 && planet != null) {
      // Vuela hasta el planeta; a mitad de camino se infla como un estallido.
      radius = lerpDouble(radius, planet.shortestSide / 2, m)!;
      radius *= 1 + sin(m * pi) * 0.35;
      center = Offset.lerp(center, planet.center, m)!;
    }
    // Se desvanece al final, cuando el planeta ya aparece.
    final fade = 1 - ((m - 0.6) / 0.4).clamp(0.0, 1.0);
    if (fade <= 0) return;
    final reach = radius * 0.3;
    cloud.vortexScale = radius / 300;
    // Remolinos vivos de este cuadro, en una lista corta para el bucle.
    final vortices = cloud.vortices;
    final live = <int>[];
    for (var v = 0; v < _SphereCloud.maxVortices; v++) {
      final life = vortices[v * 4 + 3] - _vortexFade;
      vortices[v * 4 + 3] = life > 0 ? life : 0;
      if (life > 0) live.add(v * 4);
    }
    final reach2 = reach * reach;

    // Un giro extra durante la transformacion: el remolino «divertido».
    final angle = turn.value * pi * 2 + m * m * pi * 3;
    final cosY = cos(angle);
    final sinY = sin(angle);
    // Inclinacion fija y un leve vaiven para que se note el volumen.
    final tiltX = 0.32 + sin(angle * 2) * 0.05;
    final cosX = cos(tiltX);
    final sinX = sin(tiltX);

    final pointer = cloud.pointer;
    final px = pointer?.dx ?? 0;
    final py = pointer?.dy ?? 0;
    final dragX = cloud.pointerDelta.dx * _drag;
    final dragY = cloud.pointerDelta.dy * _drag;
    cloud.pointerDelta = Offset.zero;
    final simulate = cloud.disturbed || pointer != null || live.isNotEmpty;
    var moving = false;
    cloud.excitement *= _calm;
    if (cloud.excitement < 0.002) cloud.excitement = 0;
    final puff = cloud.excitement * radius * _puff;
    final noise = cloud.noise;
    // Fase lenta para que la nube inflada se mueva como humo.
    final wobble = angle * 6;

    final n = cloud.length;
    final xyz = cloud.xyz;
    final offset = cloud.offset;
    final velocity = cloud.velocity;
    final points = cloud.buffers;
    final counts = cloud.counts..fillRange(0, cloud.counts.length, 0);
    const perspective = 2.6;

    for (var i = 0; i < n; i++) {
      var x = xyz[i * 3];
      var y = xyz[i * 3 + 1];
      var z = xyz[i * 3 + 2];
      if (m > 0) {
        // Los puntos de dentro suben a la superficie: forman el planeta.
        final norm = sqrt(x * x + y * y + z * z);
        if (norm > 0.001) {
          final k = lerpDouble(1, 1 / norm, m)!;
          x *= k;
          y *= k;
          z *= k;
        }
      }
      // Giro en Y y luego inclinacion en X.
      final rx = x * cosY + z * sinY;
      final rz = -x * sinY + z * cosY;
      final ry = y * cosX - rz * sinX;
      final rz2 = y * sinX + rz * cosX;
      final scale = perspective / (perspective - rz2);
      var homeX = center.dx + rx * radius * scale;
      var homeY = center.dy + ry * radius * scale;
      if (puff > 0) {
        final phase = sin(wobble + noise[i * 3 + 2]);
        homeX += (noise[i * 3] + rx * 0.6) * puff * phase;
        homeY += (noise[i * 3 + 1] + ry * 0.6) * puff * phase;
      }

      var ox = offset[i * 2];
      var oy = offset[i * 2 + 1];
      if (simulate) {
        var vx = velocity[i * 2];
        var vy = velocity[i * 2 + 1];
        if (pointer != null) {
          final dx = homeX + ox - px;
          final dy = homeY + oy - py;
          final d2 = dx * dx + dy * dy;
          if (d2 < reach2 && d2 > 0.01) {
            final d = sqrt(d2);
            final falloff = 1 - d / reach;
            final f = falloff * falloff;
            final nx = dx / d;
            final ny = dy / d;
            // Empuje hacia fuera + giro tangente + arrastre del puntero.
            vx += (nx * _push - ny * _swirl) * f + dragX * f;
            vy += (ny * _push + nx * _swirl) * f + dragY * f;
          }
        }
        if (live.isNotEmpty) {
          final cx = homeX + ox;
          final cy = homeY + oy;
          for (final v in live) {
            final ring = vortices[v + 2];
            final dx = cx - vortices[v];
            final dy = cy - vortices[v + 1];
            final d2 = dx * dx + dy * dy;
            final outer = ring * 2.4;
            if (d2 >= outer * outer || d2 < 0.01) continue;
            final d = sqrt(d2);
            final life = vortices[v + 3];
            final nx = dx / d;
            final ny = dy / d;
            // Hacia el aro (radio ring) y girando a su alrededor.
            final pull = (ring - d) * _vortexPull * life;
            final spin = _vortexSpin * life * (1 - d / outer);
            vx += nx * pull - ny * spin;
            vy += ny * pull + nx * spin;
          }
        }
        vx = (vx - ox * _spring) * _damping;
        vy = (vy - oy * _spring) * _damping;
        ox += vx;
        oy += vy;
        if (vx.abs() + vy.abs() > _rest || ox.abs() + oy.abs() > 0.5) {
          moving = true;
        } else {
          vx = 0;
          vy = 0;
          ox = 0;
          oy = 0;
        }
        velocity[i * 2] = vx;
        velocity[i * 2 + 1] = vy;
        offset[i * 2] = ox;
        offset[i * 2 + 1] = oy;
      }

      final depth = ((rz2 + 1) / 2).clamp(0.0, 0.999);
      final band = (depth * _bands).floor() + cloud.accent[i] * _bands;
      final c = counts[band]++;
      points[band][c * 2] = homeX + ox;
      points[band][c * 2 + 1] = homeY + oy;
    }
    if (simulate) cloud.disturbed = moving;

    final paint = Paint()..strokeCap = StrokeCap.round;
    for (var b = 0; b < _bands * 2; b++) {
      if (counts[b] == 0) continue;
      final depthBand = b % _bands;
      final isAccent = b >= _bands;
      paint
        ..color = (isAccent ? accentColor : dotColor).withValues(
          alpha: _bandAlpha[depthBand] * (isAccent ? 1 : 0.85) * fade,
        )
        ..strokeWidth = _bandSize[depthBand] * (isAccent ? 1.25 : 1);
      canvas.drawRawPoints(
        PointMode.points,
        Float32List.sublistView(points[b], 0, counts[b] * 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SpherePainter oldDelegate) {
    return oldDelegate.cloud != cloud ||
        oldDelegate.dotColor != dotColor ||
        oldDelegate.accentColor != accentColor;
  }
}
