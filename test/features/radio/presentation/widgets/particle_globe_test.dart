import 'dart:io';
import 'dart:math' as math;

import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/presentation/widgets/country_stations_sheet.dart';
import 'package:flow_music/features/radio/presentation/widgets/particle_globe.dart';
import 'package:flow_music/features/radio/presentation/widgets/particle_globe_geometry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sampleGlobePoints', () {
    final geoJson = File(
      'assets/maps/ne_110m_admin_0_countries.geojson',
    ).readAsStringSync();
    final points = sampleGlobePoints(geoJson, count: 3000);

    test('about a third of the planet is land', () {
      final share = points.landCount / 3000;
      expect(share, inInclusiveRange(0.22, 0.36));
      expect(points.oceanCount, greaterThan(0));
    });

    test('land points fall on continents, not the open ocean', () {
      var pacific = 0;
      for (var i = 0; i < points.land.length; i += 3) {
        final lat =
            math.atan2(points.land[i + 1], points.land[i]) * 180 / math.pi;
        final lon = points.land[i + 2] * 180 / math.pi;
        if (lat.abs() < 15 && lon > -170 && lon < -110) pacific++;
      }
      expect(pacific, 0);
    });
  });

  test('the center of the view faces the viewer', () {
    final p = projectOnGlobe(
      latitude: 9,
      longitude: -79.5,
      centerLat: 9 * math.pi / 180,
      centerLon: -79.5 * math.pi / 180,
    );
    expect(p.x, closeTo(0, 1e-9));
    expect(p.y, closeTo(0, 1e-9));
    expect(p.z, closeTo(1, 1e-9));

    final opposite = projectOnGlobe(
      latitude: -9,
      longitude: 100.5,
      centerLat: 9 * math.pi / 180,
      centerLon: -79.5 * math.pi / 180,
    );
    expect(opposite.z, closeTo(-1, 1e-9));
  });

  testWidgets(
    'pinch expands the globe, keeps flags interactive and restores the player',
    (tester) async {
      await tester.runAsync(loadGlobePoints);
      final panama = findRadioCountryByCode('PA')!;
      RadioCountry? selected;
      var backgroundTaps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: 240,
                child: ParticleGlobe(
                  countries: [panama],
                  currentCountry: panama,
                  onCountrySelected: (country) => selected = country,
                  onBackgroundTap: () => backgroundTaps++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(() async => Future<void>.delayed(Duration.zero));
      await tester.pump();
      expect(find.byType(OverlayPortal), findsOneWidget);
      final center = tester.getCenter(find.byType(ParticleGlobe));
      Future<void> pinch(double start, double end) async {
        final left = await tester.startGesture(center - Offset(start, 0));
        final right = await tester.startGesture(center + Offset(start, 0));
        for (var step = 1; step <= 5; step++) {
          final delta = Offset(start + (end - start) * step / 5, 0);
          await left.moveTo(center - delta);
          await right.moveTo(center + delta);
          await tester.pump();
        }
        await left.up();
        await right.up();
        await tester.pump();
      }

      await pinch(40, 180);
      expect(find.byType(CloseButton), findsOneWidget);
      expect(selected, isNull);
      await pinch(180, 20);
      expect(find.byType(CloseButton), findsNothing);

      await pinch(40, 180);
      await tester.tap(find.byType(CloseButton));
      await tester.pump();
      expect(find.byType(CloseButton), findsNothing);

      await pinch(40, 180);
      const drag = Offset(160, 0);
      await tester.dragFrom(center, drag);
      await tester.pump();
      await tester.tapAt(center + drag);
      await tester.pump();
      expect(selected, panama);
      expect(find.byType(CloseButton), findsNothing);
      expect(backgroundTaps, 0);

      await tester.tapAt(center + const Offset(0, 85));
      await tester.pump();
      expect(backgroundTaps, 1);
    },
  );

  testWidgets('country sheet lists stations and reports the chosen one', (
    tester,
  ) async {
    final panama = findRadioCountryByCode('PA')!;
    String? requested;
    ({int count, int index})? chosen;
    final stations = [
      for (final name in ['Like 105.7', 'Radio Mia'])
        RadioStation.fromJson({
          'stationuuid': name,
          'name': name,
          'url': 'https://example.com/$name',
          'countrycode': 'PA',
        }),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showCountryStationsSheet(
              context,
              country: panama,
              load: (code) async {
                requested = code;
                return stations;
              },
              onSelected: (list, index) =>
                  chosen = (count: list.length, index: index),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(requested, 'PA');
    expect(find.text('Radio Mia'), findsOneWidget);

    await tester.tap(find.text('Radio Mia'));
    await tester.pumpAndSettle();
    expect(chosen, (count: 2, index: 1));
    expect(find.text('Radio Mia'), findsNothing);
  });

  group('day and night', () {
    test('the sun follows the seasons and the clock', () {
      final june = subsolarPoint(DateTime.utc(2026, 6, 21, 12));
      expect(june.latitude, closeTo(23.4, 0.6));
      expect(june.longitude, closeTo(0, 2.5));

      final december = subsolarPoint(DateTime.utc(2026, 12, 21, 18));
      expect(december.latitude, closeTo(-23.4, 0.6));
      expect(december.longitude, closeTo(-90, 2.5));
    });

    test('it is day under the sun and night on the other side', () {
      final sun = subsolarPoint(DateTime.utc(2026, 12, 14, 19, 45));
      double light(double lat, double lon) => sunlightAt(
        cosLat: math.cos(lat * math.pi / 180),
        sinLat: math.sin(lat * math.pi / 180),
        longitude: lon * math.pi / 180,
        sun: sun,
      );
      // 2:45 p. m. en Panamá: de día allí y de noche en Japón.
      expect(light(9, -79.5), greaterThan(0.5));
      expect(light(36, 139), lessThan(0));
    });
  });
}
