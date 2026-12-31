import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Carpeta donde la app guarda sus datos y descargas.
///
/// En Windows y Linux los documentos son una carpeta compartida con StreamBeat
/// Radio: ahi se usa la de datos propia de cada app.
Future<String> appDataPath() async {
  if (kIsWeb) return '';
  final isSharedDocuments =
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux;
  final directory = isSharedDocuments
      ? await getApplicationSupportDirectory()
      : await getApplicationDocumentsDirectory();
  return directory.path;
}
