import 'package:flow_music/features/home/data/location_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('flutter.baseflow.com/geolocator');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const service = LocationService();

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('requests the current fix directly after authorization', () async {
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      if (call.method == 'getCurrentPosition') return _panamaPosition();
      throw PlatformException(code: 'unexpected-call');
    });

    final location = await service.resolveLocation(
      checkedAccess: LocationAccessStatus.available,
    );

    expect(location.isResolved, isTrue);
    expect(location.longitude, -79.52);
    expect(methods, ['getCurrentPosition']);
  });

  test('checks cached coordinates only after the live request fails', () async {
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      if (call.method == 'getLastKnownPosition') return _panamaPosition();
      throw PlatformException(code: 'ERROR_WHILE_ACQUIRING_POSITION');
    });

    final location = await service.resolveLocation(
      checkedAccess: LocationAccessStatus.available,
    );

    expect(location.isLastKnown, isTrue);
    expect(methods, ['getCurrentPosition', 'getLastKnownPosition']);
  });

  test('does not ask for coordinates when permission is denied', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      fail('Unexpected location request: ${call.method}');
    });

    final location = await service.resolveLocation(
      checkedAccess: LocationAccessStatus.permissionDenied,
    );

    expect(location.isResolved, isFalse);
    expect(location.accessStatus, LocationAccessStatus.permissionDenied);
  });
}

Map<String, Object> _panamaPosition() => {
  'latitude': 8.98,
  'longitude': -79.52,
  'timestamp': DateTime.now().millisecondsSinceEpoch,
  'accuracy': 40.0,
};
