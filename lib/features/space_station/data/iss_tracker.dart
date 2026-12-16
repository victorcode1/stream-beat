import 'package:satellite_observer/satellite_observer.dart';

/// Posicion de la Estacion Espacial calculada con SGP4 a partir de sus
/// elementos orbitales (formato GP/OMM de CelesTrak).
class IssTracker {
  IssTracker._(this.epoch, this._observer);

  /// Lee un registro GP en JSON. Devuelve `null` si le falta algo o los
  /// valores no son fisicos.
  static IssTracker? tryFromGp(Map<String, dynamic> gp) {
    double? number(String key) {
      final value = gp[key];
      return value is num && value.isFinite ? value.toDouble() : null;
    }

    final rawEpoch = gp['EPOCH'];
    final inclination = number('INCLINATION');
    final raan = number('RA_OF_ASC_NODE');
    final eccentricity = number('ECCENTRICITY');
    final argPerigee = number('ARG_OF_PERICENTER');
    final meanAnomaly = number('MEAN_ANOMALY');
    final meanMotion = number('MEAN_MOTION');
    if (rawEpoch is! String ||
        inclination == null ||
        raan == null ||
        eccentricity == null ||
        argPerigee == null ||
        meanAnomaly == null ||
        meanMotion == null) {
      return null;
    }
    // CelesTrak da la epoca en UTC sin la "Z".
    final epoch = DateTime.tryParse(
      rawEpoch.endsWith('Z') ? rawEpoch : '${rawEpoch}Z',
    );
    if (epoch == null) return null;
    try {
      final elements = GpElements.fromMeanElements(
        epoch: epoch,
        inclinationDeg: inclination,
        raanDeg: raan,
        eccentricity: eccentricity,
        argPerigeeDeg: argPerigee,
        meanAnomalyDeg: meanAnomaly,
        meanMotionRevPerDay: meanMotion,
        bStar: number('BSTAR') ?? 0,
        meanMotionDotRevPerDay2: number('MEAN_MOTION_DOT') ?? 0,
        meanMotionDdotRevPerDay3: number('MEAN_MOTION_DDOT') ?? 0,
        name: gp['OBJECT_NAME'] is String ? gp['OBJECT_NAME'] as String : 'ISS',
      );
      // Solo interesa el punto bajo la estacion: el observador da igual.
      final observer = SatelliteObserver(
        elements: elements,
        observer: Observer(latitudeDeg: 0, longitudeDeg: 0),
      );
      return IssTracker._(epoch, observer);
    } on InvalidElementsException {
      return null;
    }
  }

  /// Epoca de los elementos orbitales (UTC).
  final DateTime epoch;
  final SatelliteObserver _observer;

  /// Punto de la Tierra justo debajo de la estacion en [time], en grados, o
  /// `null` si SGP4 no puede propagar hasta ese momento.
  ({double latitude, double longitude})? positionAt(DateTime time) {
    try {
      final point = _observer.subPointAt(time.toUtc());
      return (latitude: point.latitudeDeg, longitude: point.longitudeDeg);
    } on SatelliteObserverException {
      return null;
    }
  }
}
