import 'dart:async';

import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/presentation/widgets/country_stations_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('retries after a 503 and a timeout, then shows stations', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CountryStationsSheet(
            country: findRadioCountryByCode('PA')!,
            load: (code) async {
              expect(code, 'PA');
              attempts++;
              if (attempts == 1) {
                throw Exception('Radio Browser returned 503');
              }
              if (attempts == 2) {
                throw TimeoutException('Radio Browser timeout');
              }
              return [
                RadioStation.fromJson({
                  'name': 'Radio de prueba',
                  'url': 'https://example.com/live',
                }),
              ];
            },
            onSelected: (_, _) {},
          ),
        ),
      ),
    );
    final retry = find.byType(FilledButton);
    await tester.pumpAndSettle();
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(retry, findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(find.text('Radio de prueba'), findsOneWidget);
    expect(attempts, 3);
    expect(tester.takeException(), isNull);
  });
}
