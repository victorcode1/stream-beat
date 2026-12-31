import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Carpeta donde la app guarda sus datos y descargas.
///
/// En Windows los documentos son la carpeta personal del usuario, compartida
/// con StreamBeat Radio: ahi se usa la de datos propia de cada app.
Future<String> appDataPath() async {
  if (kIsWeb) return '';
  final directory = defaultTargetPlatform == TargetPlatform.windows
      ? await getApplicationSupportDirectory()
      : await getApplicationDocumentsDirectory();
  return directory.path;
}
