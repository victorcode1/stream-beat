import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flow_music/features/radio/presentation/widgets/particle_globe_geometry.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

/// Latitud y longitud en grados.
typedef GlobePoint = ({double latitude, double longitude});

const _mapAsset = 'assets/maps/ne_110m_admin_0_countries.geojson';

/// Se calcula una sola vez por sesion: repartir y clasificar los puntos
/// cuesta unos milisegundos y se hace en otro isolate.
Future<GlobePoints>? _globePoints;

Future<GlobePoints> loadGlobePoints() => _globePoints ??= _loadGlobePoints();

Future<GlobePoints> _loadGlobePoints() async {
  final geoJson = await rootBundle.loadString(_mapAsset);
  return compute(_sample, geoJson);
}

GlobePoints _sample(String geoJson) => sampleGlobePoints(geoJson);

Future<GlobeCountryShapes>? _countryShapes;

/// Contornos de los paises, para saber sobre que pais pasa un satelite.
Future<GlobeCountryShapes> loadGlobeCountryShapes() =>
    _countryShapes ??= rootBundle
        .loadString(_mapAsset)
        .then((geoJson) => compute(parseGlobeCountryShapes, geoJson));

/// Un satelite que da vueltas sobre el planeta (la Estacion Espacial).
class GlobeSatellite {
  const GlobeSatellite({required this.positionAt, required this.describe});

  /// Punto bajo el satelite en ese momento; `null` si no se sabe.
  final GlobePoint? Function(DateTime time) positionAt;

  /// Texto al tocarlo, segun el pais que tiene debajo (`null`: el mar).
  final String Function(GlobeCountry? below) describe;
}

/// Planeta hecho de particulas: los continentes son puntos que giran
/// despacio. Se arrastra para girarlo y al tocar una bandera se elige ese
/// pais. Empieza mirando a [currentCountry] y vuelve a el si cambia.
class ParticleGlobe extends StatefulWidget {
  const ParticleGlobe({
    super.key,
    required this.countries,
    required this.onCountrySelected,
    this.currentCountry,
    this.focus,
    this.onViewChanged,
    this.onBackgroundTap,
    this.autoRotate = true,
    this.userLocation,
    this.satellite,
  });

  final List<RadioCountry> countries;
  final RadioCountry? currentCountry;
  final ValueChanged<RadioCountry> onCountrySelected;

  /// Punto (grados) al que mirar cuando no hay [currentCountry]; si cambia,
  /// el planeta vuela hasta el.
  final GlobePoint? focus;

  /// Al soltar el planeta tras girarlo: el punto que queda al centro.
  final ValueChanged<GlobePoint>? onViewChanged;

  /// Toque en el planeta fuera de una bandera o un satélite.
  final VoidCallback? onBackgroundTap;

  /// Giro lento cuando nadie lo toca.
  final bool autoRotate;

  /// Donde esta el usuario, si dio permiso de ubicacion: se marca con un
  /// punto azul.
  final GlobePoint? userLocation;

  /// Satelite a dibujar en orbita, si hay.
  final GlobeSatellite? satellite;

  @override
  State<ParticleGlobe> createState() => _ParticleGlobeState();
}

class _ParticleGlobeState extends State<ParticleGlobe>
    with SingleTickerProviderStateMixin {
  static const _drift = 0.05; // rad/s de giro solo
  static const _maxTilt = 1.2;

  late final Ticker _ticker = createTicker(_onTick);
  final _frame = ValueNotifier<int>(0);
  late final Future<GlobePoints> _points = loadGlobePoints();

  double _centerLat = 0.2;
  double _centerLon = 0;
  double _time = 0;
  Duration _last = Duration.zero;

  /// Girando solo basta con ~30 cuadros por segundo: ahorra bateria. Al
  /// arrastrar o volar a un pais se repinta en cada refresco.
  double _sincePaint = 0;
  static const _idleFrame = 1 / 30;
  bool _dragging = false;
  bool _animate = true;

  final _overlay = OverlayPortalController();
  double _zoom = 1;
  double _startZoom = 1;
  double _baseRadius = 0;
  Offset _centerOffset = Offset.zero;

  /// Vuelo hacia un pais: desde/hasta y progreso (0..1).
  ({double fromLat, double fromLon, double toLat, double toLon})? _flight;
  double _flightT = 1;

  /// Banderas dibujadas en el ultimo cuadro, para resolver los toques.
  List<({RadioCountry country, Offset at})> _hits = const [];

  /// Donde se dibujo el satelite en el ultimo cuadro, y su etiqueta al
  /// tocarlo (visible hasta [_satelliteLabelUntil], en segundos de [_time]).
  Offset? _satelliteAt;
  GlobeSatellite? _sampledSatellite;
  int? _sampledSecond;
  List<GlobePoint?> _orbitSamples = const [];

  List<GlobePoint?> _sampleOrbit(GlobeSatellite satellite) {
    final now = DateTime.now();
    final second = now.millisecondsSinceEpoch ~/ 1000;
    if (_sampledSatellite != satellite || _sampledSecond != second) {
      _sampledSatellite = satellite;
      _sampledSecond = second;
      _orbitSamples = [
        for (var step = 0; step <= 8; step++)
          satellite.positionAt(now.subtract(Duration(seconds: 15 * step))),
      ];
    }
    return _orbitSamples;
  }

  String? _satelliteLabel;
  double _satelliteLabelUntil = 0;

  @override
  void initState() {
    super.initState();
    final country = widget.currentCountry;
    final target = country == null
        ? widget.focus
        : (latitude: country.latitude, longitude: country.longitude);
    if (target != null) {
      _centerLat = _clampTilt(target.latitude * math.pi / 180);
      _centerLon = target.longitude * math.pi / 180;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate = !MediaQuery.disableAnimationsOf(context);
    if (_animate && !_ticker.isActive) _ticker.start();
    if (!_animate && _ticker.isActive) _ticker.stop();
  }

  @override
  void didUpdateWidget(ParticleGlobe oldWidget) {
    super.didUpdateWidget(oldWidget);
    final country = widget.currentCountry;
    if (country != null && country.code != oldWidget.currentCountry?.code) {
      _flyTo(country);
      return;
    }
    final focus = widget.focus;
    if (country == null && focus != null && focus != oldWidget.focus) {
      _flyToPoint(focus.latitude, focus.longitude);
    }
  }

  /// El punto que esta al centro ahora mismo, en grados.
  GlobePoint get _view {
    var lon = _centerLon * 180 / math.pi;
    lon = (lon + 180) % 360 - 180;
    return (latitude: _centerLat * 180 / math.pi, longitude: lon);
  }

  double _clampTilt(double value) => value.clamp(-_maxTilt, _maxTilt);

  void _flyTo(RadioCountry country) =>
      _flyToPoint(country.latitude, country.longitude);

  void _flyToPoint(double latitude, double longitude) {
    final toLat = _clampTilt(latitude * math.pi / 180);
    var toLon = longitude * math.pi / 180;
    // Por el camino corto.
    while (toLon - _centerLon > math.pi) {
      toLon -= 2 * math.pi;
    }
    while (toLon - _centerLon < -math.pi) {
      toLon += 2 * math.pi;
    }
    if (!_animate) {
      _centerLat = toLat;
      _centerLon = toLon;
      _frame.value++;
      return;
    }
    _flight = (
      fromLat: _centerLat,
      fromLon: _centerLon,
      toLat: toLat,
      toLon: toLon,
    );
    _flightT = 0;
  }

  void _onTick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6).clamp(0.0, 0.05);
    _last = elapsed;
    _time += dt;
    final flight = _flight;
    if (flight != null) {
      _flightT = math.min(1, _flightT + dt / 1.1);
      final t = Curves.easeInOutCubic.transform(_flightT);
      _centerLat = ui.lerpDouble(flight.fromLat, flight.toLat, t)!;
      _centerLon = ui.lerpDouble(flight.fromLon, flight.toLon, t)!;
      if (_flightT >= 1) _flight = null;
    } else if (widget.autoRotate && !_dragging && !_overlay.isShowing) {
      _centerLon += _drift * dt;
    }
    // Ampliado, el planeta se desliza al centro de la pantalla y se queda ahí.
    final centering = _overlay.isShowing && _centerOffset != Offset.zero;
    if (centering) {
      _centerOffset *= math.pow(0.0005, dt).toDouble();
      if (_centerOffset.distance < 0.5) _centerOffset = Offset.zero;
    }
    _sincePaint += dt;
    final busy = _dragging || flight != null || centering;
    if (!busy && _sincePaint < _idleFrame) return;
    _sincePaint = 0;
    _frame.value++;
  }

  void _startScale(ScaleStartDetails details) {
    _dragging = true;
    _flight = null;
    _startZoom = _zoom;
  }

  void _updateScale(ScaleUpdateDetails details) {
    final box = context.findRenderObject()! as RenderBox;
    if (box.size.isEmpty) return;
    if (details.pointerCount >= 2) {
      final next = (_startZoom * details.scale).clamp(1.0, 8.0);
      final screen = MediaQuery.sizeOf(context);
      final middle = screen.center(Offset.zero);
      if (!_overlay.isShowing) {
        if (next <= 1.02) return;
        _baseRadius = box.size.shortestSide * 0.46;
        _centerOffset =
            box.localToGlobal(box.size.center(Offset.zero)) - middle;
        setState(_overlay.show);
      }
      _zoom = next;
    } else {
      final radius = _overlay.isShowing
          ? _baseRadius * _zoom
          : box.size.shortestSide * 0.46;
      final delta = details.focalPointDelta;
      _centerLon -= delta.dx / radius;
      _centerLat = _clampTilt(_centerLat + delta.dy / radius);
    }
    _frame.value++;
  }

  void _endScale(ScaleEndDetails details) {
    _dragging = false;
    if (_zoom <= 1.02) _closeZoom();
    widget.onViewChanged?.call(_view);
  }

  void _closeZoom() {
    if (!_overlay.isShowing) return;
    setState(() {
      _overlay.hide();
      _zoom = 1;
      _dragging = false;
      _hits = const [];
    });
  }

  void _onTapUp(TapUpDetails details) {
    ({RadioCountry country, Offset at})? best;
    var bestDistance = 30.0;
    for (final hit in _hits) {
      final distance = (hit.at - details.localPosition).distance;
      if (distance < bestDistance) {
        best = hit;
        bestDistance = distance;
      }
    }
    final satelliteAt = _satelliteAt;
    if (satelliteAt != null &&
        (satelliteAt - details.localPosition).distance <
            math.min(16, bestDistance)) {
      unawaited(_showSatelliteLabel());
      return;
    }
    if (best == null) {
      widget.onBackgroundTap?.call();
      return;
    }
    HapticFeedback.selectionClick();
    _closeZoom();
    _flyTo(best.country);
    widget.onCountrySelected(best.country);
  }

  Future<void> _showSatelliteLabel() async {
    final satellite = widget.satellite;
    final position = satellite?.positionAt(DateTime.now());
    if (satellite == null || position == null) return;
    HapticFeedback.selectionClick();
    final shapes = await loadGlobeCountryShapes();
    if (!mounted || widget.satellite != satellite) return;
    _satelliteLabel = satellite.describe(
      shapes.countryAt(position.latitude, position.longitude),
    );
    _satelliteLabelUntil = _time + 5;
    _frame.value++;
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return FutureBuilder<GlobePoints>(
      future: _points,
      builder: (context, snapshot) {
        final points = snapshot.data;
        if (points == null) return const SizedBox.expand();
        final expanded = _overlay.isShowing;
        Widget surface({required bool visible}) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onScaleStart: _startScale,
            onScaleUpdate: _updateScale,
            onScaleEnd: _endScale,
            onTapUp: _onTapUp,
            child: visible
                ? RepaintBoundary(
                    child: CustomPaint(
                      size: Size.infinite,
                      painter: _GlobePainter(
                        repaint: _frame,
                        state: this,
                        points: points,
                        colors: colors,
                      ),
                    ),
                  )
                : const SizedBox.expand(),
          );
        }

        // El detector original sigue recibiendo los dedos del primer gesto.
        return PopScope(
          canPop: !expanded,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) _closeZoom();
          },
          child: OverlayPortal(
            controller: _overlay,
            overlayLocation: OverlayChildLocation.rootOverlay,
            overlayChildBuilder: (context) => Positioned.fill(
              child: Material(
                color: colors.surface,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    surface(visible: true),
                    SafeArea(
                      child: Align(
                        alignment: AlignmentDirectional.topStart,
                        child: CloseButton(onPressed: _closeZoom),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            child: Semantics(
              label: widget.currentCountry?.name,
              child: surface(visible: !expanded),
            ),
          ),
        );
      },
    );
  }
}

class _GlobePainter extends CustomPainter {
  _GlobePainter({
    required Listenable repaint,
    required this.state,
    required this.points,
    required this.colors,
  }) : super(repaint: repaint);

  final _ParticleGlobeState state;
  final GlobePoints points;
  final ColorScheme colors;

  static final _flagCache = <String, TextPainter>{};

  @override
  void paint(Canvas canvas, Size size) {
    final expanded = state._overlay.isShowing;
    final center =
        size.center(Offset.zero) +
        (expanded ? state._centerOffset : Offset.zero);
    final radius = expanded
        ? state._baseRadius * state._zoom
        : size.shortestSide * 0.46;
    final lat = state._centerLat;
    final lon = state._centerLon;
    final time = state._time;
    final sun = subsolarPoint(DateTime.now());

    // Halo suave detras del planeta.
    canvas.drawCircle(
      center,
      radius * 1.08,
      Paint()
        ..shader = RadialGradient(
          colors: [
            colors.primary.withValues(alpha: 0.10),
            colors.primary.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: center, radius: radius * 1.08)),
    );

    _drawDaylight(canvas, center, radius, lat, lon, sun);
    _drawPoints(
      canvas,
      points.ocean,
      center,
      radius,
      lat,
      lon,
      time,
      sun,
      false,
    );
    _drawPoints(canvas, points.land, center, radius, lat, lon, time, sun, true);
    _drawSatellite(canvas, center, radius, lat, lon, time);
    _drawCountries(canvas, center, radius, lat, lon, time);
    _drawUserLocation(canvas, center, radius, lat, lon, time);
  }

  void _drawPoints(
    Canvas canvas,
    Float32List data,
    Offset center,
    double radius,
    double lat,
    double lon,
    double time,
    GlobePoint sun,
    bool land,
  ) {
    // Capas segun la profundidad (lo del borde se ve mas tenue) y la luz del
    // sol de verdad: dia, crepusculo y noche.
    final layers = List.generate(9, (_) => <double>[]);
    for (var i = 0; i < data.length; i += 3) {
      final p = projectUnit(
        cosLat: data[i],
        sinLat: data[i + 1],
        longitude: data[i + 2],
        centerLat: lat,
        centerLon: lon,
      );
      if (p.z <= 0.02) continue;
      // Las particulas respiran un poco, cada una a su ritmo.
      final wobble = land ? 1 + 0.012 * math.sin(time * 1.7 + i * 0.37) : 1.0;
      final depth = p.z > 0.66 ? 0 : (p.z > 0.33 ? 1 : 2);
      final light = sunlightAt(
        cosLat: data[i],
        sinLat: data[i + 1],
        longitude: data[i + 2],
        sun: sun,
      );
      final phase = light > 0.08 ? 0 : (light > -0.1 ? 1 : 2);
      layers[phase * 3 + depth]
        ..add(center.dx + p.x * radius * wobble)
        ..add(center.dy - p.y * radius * wobble);
    }
    const depthAlpha = [0.95, 0.6, 0.3];
    const lightAlpha = [1.0, 0.5, 0.16];
    for (var l = 0; l < layers.length; l++) {
      if (layers[l].isEmpty) continue;
      final depth = l % 3;
      final phase = l ~/ 3;
      final base = land ? colors.primary : colors.onSurface;
      final alpha = depthAlpha[depth] * lightAlpha[phase] * (land ? 1 : 0.22);
      final width = land ? (depth == 0 ? 2.6 : 2.1) : 1.4;
      final paint = Paint()
        ..color = base.withValues(alpha: alpha)
        // De dia las particulas brillan un poco mas grandes.
        ..strokeWidth = phase == 0 ? width + 0.4 : width
        ..strokeCap = StrokeCap.round;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(layers[l]),
        paint,
      );
    }
  }

  /// Resplandor sobre el lado donde ahora es de dia.
  void _drawDaylight(
    Canvas canvas,
    Offset center,
    double radius,
    double lat,
    double lon,
    GlobePoint sun,
  ) {
    final p = projectOnGlobe(
      latitude: sun.latitude,
      longitude: sun.longitude,
      centerLat: lat,
      centerLon: lon,
    );
    final strength = ((p.z + 0.4) / 1.4).clamp(0.0, 1.0);
    if (strength == 0) return;
    final glowCenter = Offset(
      center.dx + p.x * radius * 0.7,
      center.dy - p.y * radius * 0.7,
    );
    final glowRadius = radius * 1.05;
    canvas.save();
    canvas.clipPath(
      Path()..addOval(Rect.fromCircle(center: center, radius: radius)),
    );
    canvas.drawCircle(
      glowCenter,
      glowRadius,
      Paint()
        ..shader = RadialGradient(
          colors: [
            colors.primary.withValues(alpha: 0.16 * strength),
            colors.primary.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: glowCenter, radius: glowRadius)),
    );
    canvas.restore();
  }

  void _drawCountries(
    Canvas canvas,
    Offset center,
    double radius,
    double lat,
    double lon,
    double time,
  ) {
    final current = state.widget.currentCountry?.code;
    final visible = <({RadioCountry country, Offset at, double z})>[];
    for (final country in state.widget.countries) {
      final p = projectOnGlobe(
        latitude: country.latitude,
        longitude: country.longitude,
        centerLat: lat,
        centerLon: lon,
      );
      if (p.z <= 0.25) continue;
      visible.add((
        country: country,
        at: Offset(center.dx + p.x * radius, center.dy - p.y * radius),
        z: p.z,
      ));
    }
    // Primero el pais actual y lo mas cercano al frente; las banderas que se
    // pisarian con otra ya dibujada se quedan en un punto.
    visible.sort((a, b) {
      if (a.country.code == current) return -1;
      if (b.country.code == current) return 1;
      return b.z.compareTo(a.z);
    });
    final hits = <({RadioCountry country, Offset at})>[];
    final dot = Paint()..color = colors.onSurface.withValues(alpha: 0.55);
    for (final item in visible) {
      final isCurrent = item.country.code == current;
      final crowded = hits.any((hit) => (hit.at - item.at).distance < 30);
      if (crowded && !isCurrent) {
        canvas.drawCircle(item.at, 1.6, dot);
        continue;
      }
      final opacity = ((item.z - 0.25) / 0.35).clamp(0.0, 1.0);
      if (isCurrent) {
        final pulse = 0.5 + 0.5 * math.sin(time * 2.4);
        canvas.drawCircle(
          item.at,
          17 + 4 * pulse,
          Paint()
            ..color = colors.primary.withValues(alpha: 0.18 + 0.12 * pulse)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
        canvas.drawCircle(
          item.at,
          15,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6
            ..color = colors.primary.withValues(alpha: 0.9),
        );
      }
      _drawFlag(canvas, item.country.code, item.at, opacity, isCurrent);
      hits.add((country: item.country, at: item.at));
    }
    state._hits = hits;
  }

  /// Color de "estas aqui", el mismo que usan los mapas del sistema.
  static const _userLocationColor = Color(0xFF3D8BFF);

  /// Punto azul con una onda que se expande sobre la ubicacion del usuario.
  void _drawUserLocation(
    Canvas canvas,
    Offset center,
    double radius,
    double lat,
    double lon,
    double time,
  ) {
    final me = state.widget.userLocation;
    if (me == null) return;
    final p = projectOnGlobe(
      latitude: me.latitude,
      longitude: me.longitude,
      centerLat: lat,
      centerLon: lon,
    );
    if (p.z <= 0.1) return;
    final at = Offset(center.dx + p.x * radius, center.dy - p.y * radius);
    final fade = ((p.z - 0.1) / 0.3).clamp(0.0, 1.0);
    final wave = (time * 0.7) % 1.0;
    canvas
      ..drawCircle(
        at,
        5 + 14 * wave,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = _userLocationColor.withValues(
            alpha: (1 - wave) * 0.8 * fade,
          ),
      )
      ..drawCircle(at, 6, Paint()..color = Colors.white.withValues(alpha: fade))
      ..drawCircle(
        at,
        4.2,
        Paint()..color = _userLocationColor.withValues(alpha: fade),
      );
  }

  static const _satelliteColor = Color(0xFFFFC857);

  /// Que tan por encima de la superficie se dibuja el satelite. La estacion
  /// va a ~420 km (1.07); un poco mas alto se lee mejor.
  static const _orbitScale = 1.1;

  /// Proyecta un punto de la orbita; `null` si queda detras del planeta.
  Offset? _orbitPoint(
    GlobePoint point,
    Offset center,
    double radius,
    double lat,
    double lon,
  ) {
    final p = projectOnGlobe(
      latitude: point.latitude,
      longitude: point.longitude,
      centerLat: lat,
      centerLon: lon,
    );
    final outsideDisk = math.sqrt(p.x * p.x + p.y * p.y) * _orbitScale > 1;
    if (p.z <= 0 && !outsideDisk) return null;
    return Offset(
      center.dx + p.x * radius * _orbitScale,
      center.dy - p.y * radius * _orbitScale,
    );
  }

  /// La estacion con su estela de los ultimos minutos y, si se toco, su
  /// etiqueta.
  void _drawSatellite(
    Canvas canvas,
    Offset center,
    double radius,
    double lat,
    double lon,
    double time,
  ) {
    state._satelliteAt = null;
    final satellite = state.widget.satellite;
    if (satellite == null) return;
    final samples = state._sampleOrbit(satellite);
    final position = samples.first;
    if (position == null) return;
    final at = _orbitPoint(position, center, radius, lat, lon);
    if (at == null) return;

    // Estela de los últimos dos minutos.
    Offset? previous = at;
    for (var step = 1; step < samples.length; step++) {
      final past = samples[step];
      final point = past == null
          ? null
          : _orbitPoint(past, center, radius, lat, lon);
      if (point == null || previous == null) break;
      canvas.drawLine(
        previous,
        point,
        Paint()
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round
          ..color = _satelliteColor.withValues(
            alpha: 0.5 * (1 - step / samples.length),
          ),
      );
      previous = point;
    }

    final glow = 0.5 + 0.5 * math.sin(time * 3);
    canvas
      ..drawCircle(
        at,
        9 + 2 * glow,
        Paint()
          ..color = _satelliteColor.withValues(alpha: 0.18)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      )
      // Paneles solares y modulo central.
      ..drawLine(
        at - const Offset(7, 0),
        at + const Offset(7, 0),
        Paint()
          ..strokeWidth = 3
          ..color = _satelliteColor.withValues(alpha: 0.85),
      )
      ..drawRect(
        Rect.fromCenter(center: at, width: 4, height: 5),
        Paint()..color = Colors.white,
      );
    state._satelliteAt = at;

    final label = state._satelliteLabel;
    if (label != null && time < state._satelliteLabelUntil) {
      _drawLabel(canvas, label, at, (state._satelliteLabelUntil - time) * 2);
    }
  }

  void _drawLabel(Canvas canvas, String text, Offset at, double fade) {
    final opacity = fade.clamp(0.0, 1.0);
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: colors.onInverseSurface.withValues(alpha: opacity),
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: 220);
    final box = Rect.fromCenter(
      center: at - Offset(0, 22 + painter.height / 2),
      width: painter.width + 20,
      height: painter.height + 10,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(10)),
      Paint()..color = colors.inverseSurface.withValues(alpha: 0.9 * opacity),
    );
    painter.paint(canvas, box.topLeft + const Offset(10, 5));
  }

  void _drawFlag(
    Canvas canvas,
    String code,
    Offset at,
    double opacity,
    bool large,
  ) {
    final flag = radioCountryFlag(code);
    if (flag.isEmpty) return;
    final key = '$code-$large';
    final painter = _flagCache.putIfAbsent(
      key,
      () => TextPainter(
        text: TextSpan(
          text: flag,
          style: TextStyle(fontSize: large ? 18 : 13),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );
    final scale = math.sqrt(state._zoom).clamp(1.0, 1.6);
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(scale);
    final offset = Offset(-painter.width / 2, -painter.height / 2);
    if (opacity < 0.99) {
      canvas.saveLayer(
        offset & painter.size,
        Paint()..color = Colors.white.withValues(alpha: opacity),
      );
    }
    painter.paint(canvas, offset);
    if (opacity < 0.99) canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlobePainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.colors != colors;
}
