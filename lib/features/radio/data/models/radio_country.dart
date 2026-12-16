import 'package:flow_music/core/utils/search_text_normalizer.dart';

class RadioCountry {
  const RadioCountry({
    required this.code,
    required this.name,
    required this.latitude,
    required this.longitude,
    required this.south,
    required this.west,
    required this.north,
    required this.east,
    this.stationCount,
  });

  final String code;
  final String name;
  final double latitude;
  final double longitude;
  final double south;
  final double west;
  final double north;
  final double east;
  final int? stationCount;

  bool intersects({
    required double boundsSouth,
    required double boundsWest,
    required double boundsNorth,
    required double boundsEast,
  }) {
    final latOverlap = south <= boundsNorth && north >= boundsSouth;
    if (!latOverlap) return false;

    if (boundsWest <= boundsEast) {
      return west <= boundsEast && east >= boundsWest;
    }

    return west <= boundsEast || east >= boundsWest;
  }

  double distanceScore(double latitude, double longitude) {
    final dLat = this.latitude - latitude;
    final dLng = this.longitude - longitude;
    return dLat * dLat + dLng * dLng;
  }

  RadioCountry copyWith({
    String? code,
    String? name,
    double? latitude,
    double? longitude,
    double? south,
    double? west,
    double? north,
    double? east,
    int? stationCount,
  }) {
    return RadioCountry(
      code: code ?? this.code,
      name: name ?? this.name,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      south: south ?? this.south,
      west: west ?? this.west,
      north: north ?? this.north,
      east: east ?? this.east,
      stationCount: stationCount ?? this.stationCount,
    );
  }
}

const radioCountries = <RadioCountry>[
  RadioCountry(
    code: 'US',
    name: 'Estados Unidos',
    latitude: 39.8,
    longitude: -98.6,
    south: 24.4,
    west: -125.0,
    north: 49.4,
    east: -66.9,
  ),
  RadioCountry(
    code: 'CA',
    name: 'Canada',
    latitude: 56.1,
    longitude: -106.3,
    south: 41.7,
    west: -141.0,
    north: 83.1,
    east: -52.6,
  ),
  RadioCountry(
    code: 'MX',
    name: 'Mexico',
    latitude: 23.6,
    longitude: -102.5,
    south: 14.5,
    west: -118.4,
    north: 32.7,
    east: -86.7,
  ),
  RadioCountry(
    code: 'GT',
    name: 'Guatemala',
    latitude: 15.8,
    longitude: -90.2,
    south: 13.7,
    west: -92.3,
    north: 17.8,
    east: -88.2,
  ),
  RadioCountry(
    code: 'BZ',
    name: 'Belice',
    latitude: 17.2,
    longitude: -88.5,
    south: 15.9,
    west: -89.2,
    north: 18.5,
    east: -87.5,
  ),
  RadioCountry(
    code: 'SV',
    name: 'El Salvador',
    latitude: 13.8,
    longitude: -88.9,
    south: 13.1,
    west: -90.1,
    north: 14.5,
    east: -87.7,
  ),
  RadioCountry(
    code: 'HN',
    name: 'Honduras',
    latitude: 15.2,
    longitude: -86.2,
    south: 12.9,
    west: -89.4,
    north: 16.5,
    east: -83.1,
  ),
  RadioCountry(
    code: 'NI',
    name: 'Nicaragua',
    latitude: 12.9,
    longitude: -85.0,
    south: 10.7,
    west: -87.7,
    north: 15.1,
    east: -82.6,
  ),
  RadioCountry(
    code: 'CR',
    name: 'Costa Rica',
    latitude: 9.7,
    longitude: -84.2,
    south: 8.0,
    west: -86.0,
    north: 11.2,
    east: -82.6,
  ),
  RadioCountry(
    code: 'PA',
    name: 'Panama',
    latitude: 8.5,
    longitude: -80.0,
    south: 7.2,
    west: -83.1,
    north: 9.7,
    east: -77.1,
  ),
  RadioCountry(
    code: 'CU',
    name: 'Cuba',
    latitude: 21.5,
    longitude: -79.5,
    south: 19.8,
    west: -85.0,
    north: 23.3,
    east: -74.1,
  ),
  RadioCountry(
    code: 'DO',
    name: 'Republica Dominicana',
    latitude: 18.7,
    longitude: -70.2,
    south: 17.5,
    west: -72.0,
    north: 19.9,
    east: -68.3,
  ),
  RadioCountry(
    code: 'PR',
    name: 'Puerto Rico',
    latitude: 18.2,
    longitude: -66.5,
    south: 17.9,
    west: -67.3,
    north: 18.6,
    east: -65.2,
  ),
  RadioCountry(
    code: 'JM',
    name: 'Jamaica',
    latitude: 18.1,
    longitude: -77.3,
    south: 17.7,
    west: -78.4,
    north: 18.6,
    east: -76.2,
  ),
  RadioCountry(
    code: 'CO',
    name: 'Colombia',
    latitude: 4.6,
    longitude: -74.1,
    south: -4.2,
    west: -79.0,
    north: 13.4,
    east: -66.9,
  ),
  RadioCountry(
    code: 'VE',
    name: 'Venezuela',
    latitude: 7.0,
    longitude: -66.0,
    south: 0.6,
    west: -73.4,
    north: 12.2,
    east: -59.8,
  ),
  RadioCountry(
    code: 'EC',
    name: 'Ecuador',
    latitude: -1.8,
    longitude: -78.2,
    south: -5.0,
    west: -81.1,
    north: 1.7,
    east: -75.2,
  ),
  RadioCountry(
    code: 'PE',
    name: 'Peru',
    latitude: -9.2,
    longitude: -75.0,
    south: -18.4,
    west: -81.3,
    north: -0.1,
    east: -68.7,
  ),
  RadioCountry(
    code: 'BO',
    name: 'Bolivia',
    latitude: -16.3,
    longitude: -63.6,
    south: -22.9,
    west: -69.6,
    north: -9.7,
    east: -57.5,
  ),
  RadioCountry(
    code: 'CL',
    name: 'Chile',
    latitude: -35.7,
    longitude: -71.5,
    south: -55.9,
    west: -75.7,
    north: -17.5,
    east: -66.4,
  ),
  RadioCountry(
    code: 'AR',
    name: 'Argentina',
    latitude: -38.4,
    longitude: -63.6,
    south: -55.1,
    west: -73.6,
    north: -21.8,
    east: -53.6,
  ),
  RadioCountry(
    code: 'UY',
    name: 'Uruguay',
    latitude: -32.5,
    longitude: -55.8,
    south: -35.0,
    west: -58.5,
    north: -30.1,
    east: -53.1,
  ),
  RadioCountry(
    code: 'PY',
    name: 'Paraguay',
    latitude: -23.4,
    longitude: -58.4,
    south: -27.6,
    west: -62.7,
    north: -19.3,
    east: -54.2,
  ),
  RadioCountry(
    code: 'BR',
    name: 'Brasil',
    latitude: -10.8,
    longitude: -53.1,
    south: -33.8,
    west: -73.9,
    north: 5.3,
    east: -34.8,
  ),
  RadioCountry(
    code: 'GB',
    name: 'Reino Unido',
    latitude: 54.3,
    longitude: -2.7,
    south: 49.9,
    west: -8.6,
    north: 60.9,
    east: 1.8,
  ),
  RadioCountry(
    code: 'IE',
    name: 'Irlanda',
    latitude: 53.4,
    longitude: -8.2,
    south: 51.4,
    west: -10.7,
    north: 55.4,
    east: -5.4,
  ),
  RadioCountry(
    code: 'ES',
    name: 'Espana',
    latitude: 40.4,
    longitude: -3.7,
    south: 35.9,
    west: -9.4,
    north: 43.8,
    east: 3.4,
  ),
  RadioCountry(
    code: 'PT',
    name: 'Portugal',
    latitude: 39.4,
    longitude: -8.2,
    south: 36.9,
    west: -9.6,
    north: 42.2,
    east: -6.2,
  ),
  RadioCountry(
    code: 'FR',
    name: 'Francia',
    latitude: 46.2,
    longitude: 2.2,
    south: 41.3,
    west: -5.2,
    north: 51.1,
    east: 9.6,
  ),
  RadioCountry(
    code: 'BE',
    name: 'Belgica',
    latitude: 50.5,
    longitude: 4.5,
    south: 49.5,
    west: 2.5,
    north: 51.5,
    east: 6.4,
  ),
  RadioCountry(
    code: 'NL',
    name: 'Paises Bajos',
    latitude: 52.1,
    longitude: 5.3,
    south: 50.7,
    west: 3.3,
    north: 53.6,
    east: 7.2,
  ),
  RadioCountry(
    code: 'DE',
    name: 'Alemania',
    latitude: 51.2,
    longitude: 10.4,
    south: 47.3,
    west: 5.9,
    north: 55.1,
    east: 15.0,
  ),
  RadioCountry(
    code: 'CH',
    name: 'Suiza',
    latitude: 46.8,
    longitude: 8.2,
    south: 45.8,
    west: 5.9,
    north: 47.8,
    east: 10.5,
  ),
  RadioCountry(
    code: 'AT',
    name: 'Austria',
    latitude: 47.5,
    longitude: 14.6,
    south: 46.4,
    west: 9.5,
    north: 49.0,
    east: 17.2,
  ),
  RadioCountry(
    code: 'IT',
    name: 'Italia',
    latitude: 42.8,
    longitude: 12.5,
    south: 36.6,
    west: 6.6,
    north: 47.1,
    east: 18.5,
  ),
  RadioCountry(
    code: 'DK',
    name: 'Dinamarca',
    latitude: 56.0,
    longitude: 9.5,
    south: 54.5,
    west: 8.0,
    north: 57.8,
    east: 12.7,
  ),
  RadioCountry(
    code: 'NO',
    name: 'Noruega',
    latitude: 60.5,
    longitude: 8.5,
    south: 57.9,
    west: 4.5,
    north: 71.2,
    east: 31.2,
  ),
  RadioCountry(
    code: 'SE',
    name: 'Suecia',
    latitude: 62.0,
    longitude: 15.0,
    south: 55.3,
    west: 11.0,
    north: 69.1,
    east: 24.2,
  ),
  RadioCountry(
    code: 'FI',
    name: 'Finlandia',
    latitude: 64.0,
    longitude: 26.0,
    south: 59.8,
    west: 20.6,
    north: 70.1,
    east: 31.6,
  ),
  RadioCountry(
    code: 'PL',
    name: 'Polonia',
    latitude: 52.1,
    longitude: 19.1,
    south: 49.0,
    west: 14.1,
    north: 54.9,
    east: 24.2,
  ),
  RadioCountry(
    code: 'CZ',
    name: 'Republica Checa',
    latitude: 49.8,
    longitude: 15.5,
    south: 48.6,
    west: 12.1,
    north: 51.1,
    east: 18.9,
  ),
  RadioCountry(
    code: 'SK',
    name: 'Eslovaquia',
    latitude: 48.7,
    longitude: 19.7,
    south: 47.7,
    west: 16.8,
    north: 49.6,
    east: 22.6,
  ),
  RadioCountry(
    code: 'HU',
    name: 'Hungria',
    latitude: 47.2,
    longitude: 19.5,
    south: 45.7,
    west: 16.1,
    north: 48.6,
    east: 22.9,
  ),
  RadioCountry(
    code: 'RO',
    name: 'Rumania',
    latitude: 45.9,
    longitude: 24.9,
    south: 43.6,
    west: 20.2,
    north: 48.3,
    east: 29.7,
  ),
  RadioCountry(
    code: 'GR',
    name: 'Grecia',
    latitude: 39.1,
    longitude: 22.9,
    south: 34.8,
    west: 19.3,
    north: 41.8,
    east: 28.3,
  ),
  RadioCountry(
    code: 'TR',
    name: 'Turquia',
    latitude: 39.0,
    longitude: 35.2,
    south: 35.8,
    west: 26.0,
    north: 42.1,
    east: 44.8,
  ),
  RadioCountry(
    code: 'UA',
    name: 'Ucrania',
    latitude: 49.0,
    longitude: 31.4,
    south: 44.4,
    west: 22.1,
    north: 52.4,
    east: 40.2,
  ),
  RadioCountry(
    code: 'RU',
    name: 'Rusia',
    latitude: 61.5,
    longitude: 90.0,
    south: 41.2,
    west: 19.6,
    north: 81.9,
    east: 180.0,
  ),
  RadioCountry(
    code: 'MA',
    name: 'Marruecos',
    latitude: 31.8,
    longitude: -7.1,
    south: 27.7,
    west: -13.2,
    north: 35.9,
    east: -1.0,
  ),
  RadioCountry(
    code: 'DZ',
    name: 'Argelia',
    latitude: 28.0,
    longitude: 1.7,
    south: 18.9,
    west: -8.7,
    north: 37.1,
    east: 12.0,
  ),
  RadioCountry(
    code: 'TN',
    name: 'Tunez',
    latitude: 34.0,
    longitude: 9.5,
    south: 30.2,
    west: 7.5,
    north: 37.5,
    east: 11.6,
  ),
  RadioCountry(
    code: 'EG',
    name: 'Egipto',
    latitude: 26.8,
    longitude: 30.8,
    south: 22.0,
    west: 24.7,
    north: 31.7,
    east: 36.9,
  ),
  RadioCountry(
    code: 'ZA',
    name: 'Sudafrica',
    latitude: -30.6,
    longitude: 22.9,
    south: -34.8,
    west: 16.5,
    north: -22.1,
    east: 32.9,
  ),
  RadioCountry(
    code: 'NG',
    name: 'Nigeria',
    latitude: 9.1,
    longitude: 8.7,
    south: 4.3,
    west: 2.7,
    north: 13.9,
    east: 14.7,
  ),
  RadioCountry(
    code: 'KE',
    name: 'Kenia',
    latitude: 0.0,
    longitude: 37.9,
    south: -4.7,
    west: 33.9,
    north: 5.1,
    east: 41.9,
  ),
  RadioCountry(
    code: 'GH',
    name: 'Ghana',
    latitude: 7.9,
    longitude: -1.0,
    south: 4.7,
    west: -3.3,
    north: 11.2,
    east: 1.2,
  ),
  RadioCountry(
    code: 'ET',
    name: 'Etiopia',
    latitude: 9.1,
    longitude: 40.5,
    south: 3.4,
    west: 33.0,
    north: 14.9,
    east: 48.0,
  ),
  RadioCountry(
    code: 'SA',
    name: 'Arabia Saudita',
    latitude: 23.9,
    longitude: 45.1,
    south: 16.4,
    west: 34.5,
    north: 32.2,
    east: 55.7,
  ),
  RadioCountry(
    code: 'AE',
    name: 'Emiratos Arabes Unidos',
    latitude: 24.4,
    longitude: 54.4,
    south: 22.6,
    west: 51.5,
    north: 26.1,
    east: 56.4,
  ),
  RadioCountry(
    code: 'IL',
    name: 'Israel',
    latitude: 31.0,
    longitude: 35.0,
    south: 29.5,
    west: 34.2,
    north: 33.3,
    east: 35.9,
  ),
  RadioCountry(
    code: 'IN',
    name: 'India',
    latitude: 22.6,
    longitude: 79.0,
    south: 6.7,
    west: 68.1,
    north: 35.5,
    east: 97.4,
  ),
  RadioCountry(
    code: 'PK',
    name: 'Pakistan',
    latitude: 30.4,
    longitude: 69.3,
    south: 23.7,
    west: 60.9,
    north: 37.1,
    east: 77.1,
  ),
  RadioCountry(
    code: 'BD',
    name: 'Bangladesh',
    latitude: 23.7,
    longitude: 90.4,
    south: 20.7,
    west: 88.0,
    north: 26.6,
    east: 92.7,
  ),
  RadioCountry(
    code: 'LK',
    name: 'Sri Lanka',
    latitude: 7.9,
    longitude: 80.8,
    south: 5.9,
    west: 79.6,
    north: 9.9,
    east: 81.9,
  ),
  RadioCountry(
    code: 'CN',
    name: 'China',
    latitude: 35.9,
    longitude: 104.2,
    south: 18.2,
    west: 73.5,
    north: 53.6,
    east: 134.8,
  ),
  RadioCountry(
    code: 'JP',
    name: 'Japon',
    latitude: 36.2,
    longitude: 138.3,
    south: 24.0,
    west: 122.9,
    north: 45.6,
    east: 153.9,
  ),
  RadioCountry(
    code: 'KR',
    name: 'Corea del Sur',
    latitude: 36.5,
    longitude: 127.9,
    south: 33.1,
    west: 124.6,
    north: 38.6,
    east: 131.9,
  ),
  RadioCountry(
    code: 'TH',
    name: 'Tailandia',
    latitude: 15.9,
    longitude: 101.0,
    south: 5.6,
    west: 97.3,
    north: 20.5,
    east: 105.6,
  ),
  RadioCountry(
    code: 'VN',
    name: 'Vietnam',
    latitude: 16.0,
    longitude: 108.0,
    south: 8.6,
    west: 102.1,
    north: 23.4,
    east: 109.5,
  ),
  RadioCountry(
    code: 'MY',
    name: 'Malasia',
    latitude: 4.2,
    longitude: 102.0,
    south: 0.8,
    west: 99.6,
    north: 7.4,
    east: 119.3,
  ),
  RadioCountry(
    code: 'SG',
    name: 'Singapur',
    latitude: 1.35,
    longitude: 103.8,
    south: 1.2,
    west: 103.6,
    north: 1.5,
    east: 104.1,
  ),
  RadioCountry(
    code: 'ID',
    name: 'Indonesia',
    latitude: -2.5,
    longitude: 118.0,
    south: -11.0,
    west: 95.0,
    north: 6.1,
    east: 141.0,
  ),
  RadioCountry(
    code: 'PH',
    name: 'Filipinas',
    latitude: 12.9,
    longitude: 122.8,
    south: 4.6,
    west: 116.9,
    north: 21.2,
    east: 126.6,
  ),
  RadioCountry(
    code: 'AU',
    name: 'Australia',
    latitude: -25.3,
    longitude: 133.8,
    south: -43.7,
    west: 112.9,
    north: -10.7,
    east: 153.6,
  ),
  RadioCountry(
    code: 'NZ',
    name: 'Nueva Zelanda',
    latitude: -40.9,
    longitude: 174.9,
    south: -47.3,
    west: 166.4,
    north: -34.4,
    east: 178.6,
  ),
];

RadioCountry? findRadioCountry(String query) {
  final normalized = _normalize(query);
  if (normalized.isEmpty) return null;

  final exactMatch = findRadioCountryExact(query);
  if (exactMatch != null) return exactMatch;

  for (final country in radioCountries) {
    if (_normalize(country.name).contains(normalized)) return country;
  }

  return null;
}

RadioCountry? findRadioCountryExact(String query) {
  final normalized = _normalize(query);
  if (normalized.isEmpty) return null;

  for (final country in radioCountries) {
    if (_normalize(country.code) == normalized ||
        _normalize(country.name) == normalized) {
      return country;
    }
  }
  return null;
}

/// Pais cuyo recuadro contiene el punto; si hay varios, el de centro mas
/// cercano. Funciona sin red cuando el geocodificador del sistema falla.
RadioCountry? findRadioCountryAt(double latitude, double longitude) {
  RadioCountry? best;
  for (final country in radioCountries) {
    final inside =
        latitude >= country.south &&
        latitude <= country.north &&
        longitude >= country.west &&
        longitude <= country.east;
    if (!inside) continue;
    final score = country.distanceScore(latitude, longitude);
    if (best == null || score < best.distanceScore(latitude, longitude)) {
      best = country;
    }
  }
  return best;
}

RadioCountry? findRadioCountryByCode(String code) {
  final normalized = code.trim().toUpperCase();
  for (final country in radioCountries) {
    if (country.code == normalized) return country;
  }
  return null;
}

String _normalize(String value) {
  return normalizeSearchText(value);
}

/// Bandera en emoji de un codigo ISO de dos letras; vacio si no es valido.
String radioCountryFlag(String code) {
  final countryCode = code.trim().toUpperCase();
  if (!RegExp(r'^[A-Z]{2}$').hasMatch(countryCode)) return '';
  const regionalIndicatorA = 0x1F1E6;
  const asciiA = 0x41;
  return String.fromCharCodes(
    countryCode.codeUnits.map((letter) => regionalIndicatorA + letter - asciiA),
  );
}
