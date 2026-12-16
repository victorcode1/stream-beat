import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('findRadioCountryAt', () {
    test('ciudad de Panama cae en Panama, no en un vecino', () {
      expect(findRadioCountryAt(8.9824, -79.5199)?.code, 'PA');
    });

    test('Bogota cae en Colombia', () {
      expect(findRadioCountryAt(4.711, -74.0721)?.code, 'CO');
    });

    test('Madrid cae en Espana', () {
      expect(findRadioCountryAt(40.4168, -3.7038)?.code, 'ES');
    });

    test('en medio del oceano no hay pais', () {
      expect(findRadioCountryAt(-30, -140), isNull);
    });
  });
}
