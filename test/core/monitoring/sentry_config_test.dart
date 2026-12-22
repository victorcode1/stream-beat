import 'package:flow_music/core/monitoring/sentry_config.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

void main() {
  test('does not initialize Sentry outside release builds', () async {
    expect(kReleaseMode, isFalse);

    var appRunnerCalled = false;
    await SentryConfig.initialize(
      appRunner: () {
        appRunnerCalled = true;
      },
    );

    expect(appRunnerCalled, isTrue);
    expect(Sentry.isEnabled, isFalse);
  });

  SentryEvent failure(String code, {String? message, String? details}) {
    return SentryEvent(
      throwable: PlatformException(
        code: code,
        message: message,
        details: details,
      ),
    );
  }

  test('filters recoverable Android radio source failures', () {
    final events = [
      failure('ERROR_CODE_IO_BAD_HTTP_STATUS', message: 'Source error'),
      failure('ERROR_CODE_IO_NETWORK_CONNECTION_FAILED'),
      failure('ERROR_CODE_PARSING_MANIFEST_MALFORMED'),
      failure(
        'AndroidAudioError',
        message: 'Failed to set source.',
        details: 'ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED',
      ),
    ];

    for (final event in events) {
      expect(SentryConfig.isRecoverableRadioPlaybackError(event), isTrue);
    }
  });

  test('keeps failures caused by the app or the device', () {
    final events = [
      failure('AndroidAudioError', message: 'Audio focus was denied.'),
      failure('ERROR_CODE_IO_NO_PERMISSION'),
      failure('ERROR_CODE_IO_CLEARTEXT_NOT_PERMITTED'),
      failure('ERROR_CODE_DECODING_FAILED'),
    ];

    for (final event in events) {
      expect(SentryConfig.isRecoverableRadioPlaybackError(event), isFalse);
    }
  });
}
