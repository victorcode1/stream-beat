import 'package:flutter/foundation.dart';

/// La cuenta de YouTube Music se puede apagar al compilar con
/// `--dart-define=STREAMBEAT_YT_ACCOUNT=false`. El APK publico sale asi: la
/// sesion de Google por cookie es solo para las builds internas (TestFlight).
const bool _youtubeAccountEnabled = bool.fromEnvironment(
  'STREAMBEAT_YT_ACCOUNT',
  defaultValue: true,
);

/// Si la app ofrece la cuenta. En la web solo en computadoras: la sesion llega
/// por la extension de Chrome, que no existe en los navegadores del telefono.
bool get youtubeAccountAvailable =>
    _youtubeAccountEnabled && (!kIsWeb || _isDesktop);

bool get _isDesktop => switch (defaultTargetPlatform) {
  TargetPlatform.macOS ||
  TargetPlatform.windows ||
  TargetPlatform.linux => true,
  _ => false,
};
