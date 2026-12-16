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
    final ring = _outerRing(polygon);
    if (ring != null) rings.add(ring);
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

/// Pais del mapa del planeta, con su nombre en los idiomas de la app.
class GlobeCountry {
  const GlobeCountry({required this.code, required this.names});

  /// Codigo ISO de dos letras (puede faltar en territorios en disputa).
  final String code;

  /// Nombre por idioma: `es`, `en` y `pt`.
  final Map<String, String> names;

  /// Nombre en [languageCode], o en ingles si no hay.
  String nameIn(String languageCode) =>
      names[languageCode] ?? names['en'] ?? code;
}

/// Contornos de los paises para saber que hay debajo de un punto.
class GlobeCountryShapes {
  const GlobeCountryShapes._(this._countries, this._rings);

  final List<GlobeCountry> _countries;
  final List<_Ring> _rings;

  /// Pais bajo ([latitude], [longitude]) en grados; `null` en el mar.
  GlobeCountry? countryAt(double latitude, double longitude) {
    for (var i = 0; i < _rings.length; i++) {
      if (_rings[i].contains(longitude, latitude)) return _countries[i];
    }
    return null;
  }
}

/// Lee los paises del GeoJSON de Natural Earth. Pensada para un isolate.
GlobeCountryShapes parseGlobeCountryShapes(String geoJson) {
  final data = jsonDecode(geoJson);
  final features = data is Map ? data['features'] : null;
  final countries = <GlobeCountry>[];
  final rings = <_Ring>[];
  if (features is! List) return const GlobeCountryShapes._([], []);

  for (final feature in features) {
    if (feature is! Map) continue;
    final properties = feature['properties'];
    final geometry = feature['geometry'];
    if (properties is! Map || geometry is! Map) continue;
    String read(String key) {
      final value = properties[key];
      return value is String && value != '-99' ? value.trim() : '';
    }

    final country = GlobeCountry(
      code: read('ISO_A2_EH'),
      names: {
        for (final (language, key) in const [
          ('es', 'NAME_ES'),
          ('en', 'NAME_EN'),
          ('pt', 'NAME_PT'),
        ])
          if (read(key).isNotEmpty) language: read(key),
      },
    );
    final polygons = switch (geometry['type']) {
      'Polygon' => [geometry['coordinates']],
      'MultiPolygon' => geometry['coordinates'] as List? ?? const [],
      _ => const [],
    };
    for (final polygon in polygons) {
      final ring = _outerRing(polygon);
      if (ring == null) continue;
      countries.add(country);
      rings.add(ring);
    }
  }
  return GlobeCountryShapes._(countries, rings);
}

_Ring? _outerRing(Object? polygon) {
  if (polygon is! List || polygon.isEmpty) return null;
  final outer = polygon.first;
  if (outer is! List || outer.length < 3) return null;
  final xs = <double>[];
  final ys = <double>[];
  for (final pair in outer) {
    if (pair is List && pair.length >= 2) {
      xs.add((pair[0] as num).toDouble());
      ys.add((pair[1] as num).toDouble());
    }
  }
  return xs.length >= 3 ? _Ring(xs, ys) : null;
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
