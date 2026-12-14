import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Puntos de la esfera para dibujar el planeta de particulas.
///
/// Cada punto guarda `cos(lat)`, `sin(lat)` y la longitud en radianes, para
/// proyectarlo rapido en cada cuadro.
class GlobePoints {
  const GlobePoints({required this.land, required this.ocean});

  /// Particulas sobre los continentes.
  final Float32List land;

  /// Pocas particulas en el mar, solo para que se lea la esfera.
  final Float32List ocean;

  int get landCount => land.length ~/ 3;
  int get oceanCount => ocean.length ~/ 3;
}

/// Reparte [count] puntos por la esfera (espiral de Fibonacci) y separa los
/// que caen en tierra segun los paises del GeoJSON [geoJson].
///
/// Pensada para correr en un isolate: solo recibe y devuelve datos.
GlobePoints sampleGlobePoints(String geoJson, {int count = 5200}) {
  final rings = _landRings(geoJson);
  final land = <double>[];
  final ocean = <double>[];
  const golden = 2.399963229728653; // pi * (3 - sqrt(5))
  for (var i = 0; i < count; i++) {
    final y = 1 - (i + 0.5) * 2 / count;
    final lat = math.asin(y);
    var lon = (i * golden) % (2 * math.pi);
    if (lon > math.pi) lon -= 2 * math.pi;
    final latDeg = lat * 180 / math.pi;
    final lonDeg = lon * 180 / math.pi;
    final onLand = rings.any((ring) => ring.contains(lonDeg, latDeg));
    if (onLand) {
      land.addAll([math.cos(lat), y, lon]);
    } else if (i % 7 == 0) {
      ocean.addAll([math.cos(lat), y, lon]);
    }
  }
  return GlobePoints(
    land: Float32List.fromList(land),
    ocean: Float32List.fromList(ocean),
  );
}

/// Posicion de un punto (lat/lon en grados) en un globo de radio 1 centrado
/// en ([centerLat], [centerLon]), en radianes. `z > 0` es la cara visible.
({double x, double y, double z}) projectOnGlobe({
  required double latitude,
  required double longitude,
  required double centerLat,
  required double centerLon,
}) {
  final lat = latitude * math.pi / 180;
  final lon = longitude * math.pi / 180;
  return projectUnit(
    cosLat: math.cos(lat),
    sinLat: math.sin(lat),
    longitude: lon,
    centerLat: centerLat,
    centerLon: centerLon,
  );
}

/// Proyeccion ortografica de un punto ya descompuesto. `y` crece hacia el
/// norte (en pantalla hay que invertirla).
({double x, double y, double z}) projectUnit({
  required double cosLat,
  required double sinLat,
  required double longitude,
  required double centerLat,
  required double centerLon,
}) {
  final dLon = longitude - centerLon;
  final x = cosLat * math.sin(dLon);
  final z0 = cosLat * math.cos(dLon);
  final sinC = math.sin(centerLat);
  final cosC = math.cos(centerLat);
  return (x: x, y: sinLat * cosC - z0 * sinC, z: sinLat * sinC + z0 * cosC);
}

class _Ring {
  _Ring(this.xs, this.ys)
    : minX = xs.reduce(math.min),
      maxX = xs.reduce(math.max),
      minY = ys.reduce(math.min),
      maxY = ys.reduce(math.max);

  final List<double> xs;
  final List<double> ys;
  final double minX, maxX, minY, maxY;

  /// Par-impar: cuenta cruces de un rayo horizontal.
  bool contains(double x, double y) {
    if (x < minX || x > maxX || y < minY || y > maxY) return false;
    var inside = false;
    for (var i = 0, j = xs.length - 1; i < xs.length; j = i++) {
      final yi = ys[i], yj = ys[j];
      if ((yi > y) != (yj > y) &&
          x < (xs[j] - xs[i]) * (y - yi) / (yj - yi) + xs[i]) {
        inside = !inside;
      }
    }
    return inside;
  }
}

/// Contornos exteriores de los paises (los huecos se ignoran: a esta
/// resolucion son lagos que no se notan).
List<_Ring> _landRings(String geoJson) {
  final data = jsonDecode(geoJson);
  final features = data is Map ? data['features'] : null;
  if (features is! List) return const [];
  final rings = <_Ring>[];

  void addPolygon(Object? polygon) {
    if (polygon is! List || polygon.isEmpty) return;
    final outer = polygon.first;
    if (outer is! List || outer.length < 3) return;
    final xs = <double>[];
    final ys = <double>[];
    for (final pair in outer) {
      if (pair is List && pair.length >= 2) {
        xs.add((pair[0] as num).toDouble());
        ys.add((pair[1] as num).toDouble());
      }
    }
    if (xs.length >= 3) rings.add(_Ring(xs, ys));
  }

  for (final feature in features) {
    final geometry = feature is Map ? feature['geometry'] : null;
    if (geometry is! Map) continue;
    final coordinates = geometry['coordinates'];
    switch (geometry['type']) {
      case 'Polygon':
        addPolygon(coordinates);
      case 'MultiPolygon':
        if (coordinates is List) coordinates.forEach(addPolygon);
    }
  }
  return rings;
}

/// Punto de la Tierra donde el sol esta justo encima en [utc], en grados.
/// Aproximacion con la declinacion y la ecuacion del tiempo: error de menos
/// de un grado, suficiente para dibujar el dia y la noche.
({double latitude, double longitude}) subsolarPoint(DateTime utc) {
  final time = utc.toUtc();
  final dayOfYear = time.difference(DateTime.utc(time.year)).inMinutes / 1440;
  final declination = -23.44 * math.cos(2 * math.pi / 365 * (dayOfYear + 10));
  final b = 2 * math.pi * (dayOfYear - 81) / 364;
  final equationOfTime =
      9.87 * math.sin(2 * b) - 7.53 * math.cos(b) - 1.5 * math.sin(b);
  final hours = time.hour + time.minute / 60 + time.second / 3600;
  var longitude = -15 * (hours - 12 + equationOfTime / 60);
  longitude = (longitude + 180) % 360 - 180;
  return (latitude: declination, longitude: longitude);
}

/// Cuanto le da el sol a un punto: 1 con el sol en el cenit, 0 en el
/// terminador y negativo de noche. [sun] en grados.
double sunlightAt({
  required double cosLat,
  required double sinLat,
  required double longitude,
  required ({double latitude, double longitude}) sun,
}) {
  final sunLat = sun.latitude * math.pi / 180;
  final sunLon = sun.longitude * math.pi / 180;
  return cosLat * math.cos(sunLat) * math.cos(longitude - sunLon) +
      sinLat * math.sin(sunLat);
}
