import 'dart:convert';

import 'package:flow_music/features/space_station/data/iss_orbit_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _OrbitCache implements IssOrbitCache {
  ({String json, DateTime fetchedAt})? record;

  @override
  ({String json, DateTime fetchedAt})? read() => record;

  @override
  Future<void> write(String json, DateTime fetchedAt) async {
    record = (json: json, fetchedAt: fetchedAt);
  }
}

void main() {
  final epoch = DateTime.utc(2026, 12, 16);
  final orbit = jsonEncode([
    {
      'OBJECT_NAME': 'ISS (ZARYA)',
      'EPOCH': '2026-12-16T00:00:00',
      'MEAN_MOTION': 15.5,
      'ECCENTRICITY': 0.0005,
      'INCLINATION': 51.64,
      'RA_OF_ASC_NODE': 40,
      'ARG_OF_PERICENTER': 60,
      'MEAN_ANOMALY': 300,
    },
  ]);

  test(
    'propagates the orbit, refreshes twice daily and falls back offline',
    () async {
      final cache = _OrbitCache();
      var now = epoch;
      var requests = 0;
      final repository = IssOrbitRepository(
        cache: cache,
        now: () => now,
        client: MockClient((request) async {
          expect(request.url.queryParameters['CATNR'], '25544');
          return ++requests == 1
              ? http.Response(orbit, 200)
              : http.Response('', 503);
        }),
      );
      addTearDown(repository.close);

      final tracker = (await repository.load())!;
      final initial = tracker.positionAt(epoch)!;
      final later = tracker.positionAt(epoch.add(const Duration(minutes: 5)))!;
      expect(tracker.epoch, epoch);
      expect(initial.latitude, closeTo(0, 1));
      expect(later.latitude.abs(), greaterThan(10));
      expect(later.longitude, inInclusiveRange(-180, 180));
      await repository.load();
      expect(requests, 1);

      now = epoch.add(const Duration(hours: 13));
      expect(await repository.load(), isNotNull);
      expect(await repository.load(), isNotNull);
      expect(requests, 2);

      now = epoch.add(const Duration(days: 6));
      expect(await repository.load(), isNull);
    },
  );
}
