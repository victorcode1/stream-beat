import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flow_music/features/radio/presentation/widgets/radio_country_marker_layer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';

void main() {
  for (final width in [320.0, 600.0]) {
    testWidgets('nearby pins remain selectable on a ${width}px globe', (
      tester,
    ) async {
      final panama = radioCountries.firstWhere(
        (country) => country.code == 'PA',
      );
      final costaRica = radioCountries.firstWhere(
        (country) => country.code == 'CR',
      );
      final center = LatLng(panama.latitude, panama.longitude);
      final controller = MapController();
      addTearDown(controller.dispose);
      RadioCountry? selected;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox.square(
                dimension: width,
                child: FlutterMap(
                  mapController: controller,
                  options: MapOptions(initialCenter: center, initialZoom: 3.55),
                  children: [
                    RadioCountryMarkerLayer(
                      pins: [
                        for (final country in [panama, costaRica])
                          RadioCountryPin(
                            point: LatLng(country.latitude, country.longitude),
                            country: country,
                            stationCount: 30,
                            selected: false,
                          ),
                      ],
                      onSelected: (country) => selected = country,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('+2'), findsOneWidget);
      await tester.tap(find.text('+2'));
      await tester.pumpAndSettle();
      expect(find.byType(PopupMenuItem<RadioCountry>), findsNWidgets(2));
      final countryItems = tester.widgetList<PopupMenuItem<RadioCountry>>(
        find.byType(PopupMenuItem<RadioCountry>),
      );
      await tester.tap(
        find.byWidget(
          countryItems.singleWhere((item) => item.value == costaRica),
        ),
      );
      await tester.pumpAndSettle();
      expect(selected?.code, 'CR');

      controller.move(center, 6);
      await tester.pumpAndSettle();
      expect(find.text('+2'), findsNothing);
      await tester.tap(find.text(radioCountryFlag(panama.code)));
      expect(selected?.code, 'PA');
    });
  }
}
