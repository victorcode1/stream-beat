import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flow_music/features/radio/presentation/widgets/particle_globe_geometry.dart';
import 'package:flow_music/features/radio/presentation/widgets/radio_country_marker_layer.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

const _mapAsset = 'assets/maps/ne_110m_admin_0_countries.geojson';

/// Se calcula una sola vez por sesion: repartir y clasificar los puntos
/// cuesta unos milisegundos y se hace en otro isolate.
Future<GlobePoints>? _globePoints;

Future<GlobePoints> _loadGlobePoints() async {
  final geoJson = await rootBundle.loadString(_mapAsset);
  return compute(_sample, geoJson);
}

GlobePoints _sample(String geoJson) => sampleGlobePoints(geoJson);

/// Planeta hecho de particulas: los continentes son puntos que giran
/// despacio. Se arrastra para girarlo y al tocar una bandera se elige ese
/// pais. Empieza mirando a [currentCountry] y vuelve a el si cambia.
class ParticleGlobe extends StatefulWidget {
  const ParticleGlobe({
    super.key,
    required this.countries,
    required this.onCountrySelected,
    this.currentCountry,
  });

  final List<RadioCountry> countries;
  final RadioCountry? currentCountry;
  final ValueChanged<RadioCountry> onCountrySelected;

  @override
  State<ParticleGlobe> createState() => _ParticleGlobeState();
}

class _ParticleGlobeState extends State<ParticleGlobe>
    with SingleTickerProviderStateMixin {
  static const _drift = 0.05; // rad/s de giro solo
  static const _maxTilt = 1.2;

  late final Ticker _ticker = createTicker(_onTick);
  final _frame = ValueNotifier<int>(0);
  late final Future<GlobePoints> _points = _globePoints ??= _loadGlobePoints();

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

  /// Vuelo hacia un pais: desde/hasta y progreso (0..1).
  ({double fromLat, double fromLon, double toLat, double toLon})? _flight;
  double _flightT = 1;

  /// Banderas dibujadas en el ultimo cuadro, para resolver los toques.
  List<({RadioCountry country, Offset at})> _hits = const [];

  @override
  void initState() {
    super.initState();
    final country = widget.currentCountry;
    if (country != null) {
      _centerLat = _clampTilt(country.latitude * math.pi / 180);
      _centerLon = country.longitude * math.pi / 180;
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
    }
  }

  double _clampTilt(double value) => value.clamp(-_maxTilt, _maxTilt);

  void _flyTo(RadioCountry country) {
    final toLat = _clampTilt(country.latitude * math.pi / 180);
    var toLon = country.longitude * math.pi / 180;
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
    } else if (!_dragging) {
      _centerLon += _drift * dt;
    }
    _sincePaint += dt;
    final busy = _dragging || flight != null;
    if (!busy && _sincePaint < _idleFrame) return;
    _sincePaint = 0;
    _frame.value++;
  }

  void _onPanUpdate(DragUpdateDetails details, double radius) {
    _flight = null;
    _centerLon -= details.delta.dx / radius;
    _centerLat = _clampTilt(_centerLat + details.delta.dy / radius);
    _frame.value++;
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
    if (best == null) return;
    HapticFeedback.selectionClick();
    _flyTo(best.country);
    widget.onCountrySelected(best.country);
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
        return LayoutBuilder(
          builder: (context, constraints) {
            final radius =
                math.min(constraints.maxWidth, constraints.maxHeight) * 0.46;
            return Semantics(
              label: widget.currentCountry?.name,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (_) => _dragging = true,
                onPanUpdate: (details) => _onPanUpdate(details, radius),
                onPanEnd: (_) => _dragging = false,
                onPanCancel: () => _dragging = false,
                onTapUp: _onTapUp,
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.infinite,
                    painter: _GlobePainter(
                      repaint: _frame,
                      state: this,
                      points: points,
                      colors: colors,
                    ),
                  ),
                ),
              ),
            );
          },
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
    final center = size.center(Offset.zero);
    final radius = math.min(size.width, size.height) * 0.46;
    final lat = state._centerLat;
    final lon = state._centerLon;
    final time = state._time;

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

    _drawPoints(canvas, points.ocean, center, radius, lat, lon, time, false);
    _drawPoints(canvas, points.land, center, radius, lat, lon, time, true);
    _drawCountries(canvas, center, radius, lat, lon, time);
  }

  void _drawPoints(
    Canvas canvas,
    Float32List data,
    Offset center,
    double radius,
    double lat,
    double lon,
    double time,
    bool land,
  ) {
    // Tres capas segun la profundidad: lo del borde se ve mas tenue.
    final layers = [<double>[], <double>[], <double>[]];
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
      final layer = p.z > 0.66 ? 0 : (p.z > 0.33 ? 1 : 2);
      layers[layer]
        ..add(center.dx + p.x * radius * wobble)
        ..add(center.dy - p.y * radius * wobble);
    }
    const alphas = [0.95, 0.6, 0.3];
    for (var l = 0; l < layers.length; l++) {
      if (layers[l].isEmpty) continue;
      final base = land ? colors.primary : colors.onSurface;
      final paint = Paint()
        ..color = base.withValues(alpha: alphas[l] * (land ? 1 : 0.22))
        ..strokeWidth = land ? (l == 0 ? 2.6 : 2.1) : 1.4
        ..strokeCap = StrokeCap.round;
      canvas.drawRawPoints(
        ui.PointMode.points,
        Float32List.fromList(layers[l]),
        paint,
      );
    }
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
    final offset = at - Offset(painter.width / 2, painter.height / 2);
    if (opacity >= 0.99) {
      painter.paint(canvas, offset);
      return;
    }
    canvas.saveLayer(
      offset & painter.size,
      Paint()..color = Colors.white.withValues(alpha: opacity),
    );
    painter.paint(canvas, offset);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlobePainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.colors != colors;
}
