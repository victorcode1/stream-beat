import 'package:flutter/foundation.dart';

/// Quien hace la peticion, como piden Wikimedia, GDELT y CelesTrak.
const openDataUserAgent =
    'StreamBeat/1.1 (https://streambeat-web.vercel.app; radio app)';

/// Cabeceras para las APIs de datos abiertos.
///
/// En la web el navegador no deja cambiar `User-Agent`. Wikimedia acepta
/// `Api-User-Agent` en su lugar ([wikimedia]); a las demas no se les manda
/// porque una cabecera propia obliga a una consulta CORS previa.
Map<String, String> openDataHeaders({bool wikimedia = false}) => {
  if (!kIsWeb) 'User-Agent': openDataUserAgent,
  if (kIsWeb && wikimedia) 'Api-User-Agent': openDataUserAgent,
};
