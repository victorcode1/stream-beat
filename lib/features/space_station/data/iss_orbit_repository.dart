import 'dart:async';
import 'dart:convert';

import 'package:flow_music/core/network/open_data_headers.dart';
import 'package:flow_music/features/space_station/data/iss_tracker.dart';
import 'package:http/http.dart' as http;

/// Donde se guardan los elementos orbitales entre sesiones.
abstract interface class IssOrbitCache {
  ({String json, DateTime fetchedAt})? read();

  Future<void> write(String json, DateTime fetchedAt);
}

/// Elementos orbitales de la Estacion Espacial (NORAD 25544) desde CelesTrak.
///
/// CelesTrak los actualiza unas pocas veces al dia y pide no consultarlos a
/// cada rato: se descargan como mucho cada [refreshAfter] y, si falla la red,
/// se usan los guardados mientras no tengan mas de [maxAge].
class IssOrbitRepository {
  IssOrbitRepository({
    required IssOrbitCache cache,
    http.Client? client,
    DateTime Function()? now,
    this.refreshAfter = const Duration(hours: 12),
    this.maxAge = const Duration(days: 5),
  }) : _cache = cache,
       _client = client ?? http.Client(),
       _now = now ?? DateTime.now;

  static final Uri source = Uri.parse(
    'https://celestrak.org/NORAD/elements/gp.php?CATNR=25544&FORMAT=json',
  );

  final IssOrbitCache _cache;
  final http.Client _client;
  final DateTime Function() _now;
  final Duration refreshAfter;
  final Duration maxAge;

  DateTime? _lastAttempt;
  Future<IssTracker?>? _pending;

  void close() => _client.close();

  /// El rastreador de la estacion, o `null` si no hay datos frescos.
  Future<IssTracker?> load() =>
      _pending ??= _load().whenComplete(() => _pending = null);

  Future<IssTracker?> _load() async {
    final now = _now();
    final cached = _cache.read();
    if (cached != null && now.difference(cached.fetchedAt) < refreshAfter) {
      final tracker = _parse(cached.json);
      if (tracker != null) return tracker;
    }

    final lastAttempt = _lastAttempt;
    if (lastAttempt != null && now.difference(lastAttempt) < refreshAfter) {
      return _fallback(cached, now);
    }
    _lastAttempt = now;
    final fresh = await _download();
    if (fresh != null) {
      final tracker = _parse(fresh);
      if (tracker != null) {
        await _cache.write(fresh, now);
        return tracker;
      }
    }

    return _fallback(cached, now);
  }

  IssTracker? _fallback(
    ({String json, DateTime fetchedAt})? cached,
    DateTime now,
  ) {
    if (cached == null || now.difference(cached.fetchedAt) >= maxAge) {
      return null;
    }
    return _parse(cached.json);
  }

  Future<String?> _download() async {
    try {
      final response = await _client
          .get(source, headers: openDataHeaders())
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return null;
      return response.body;
    } on Exception {
      return null;
    }
  }

  static IssTracker? _parse(String json) {
    try {
      final data = jsonDecode(json);
      final record = data is List && data.isNotEmpty ? data.first : data;
      if (record is! Map<String, dynamic>) return null;
      return IssTracker.tryFromGp(record);
    } on FormatException {
      return null;
    }
  }
}
