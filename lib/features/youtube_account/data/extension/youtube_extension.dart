/// Extension de Chrome de StreamBeat (carpeta `extension/`): en la web hace
/// lo que en las apps hace la vista web, usar la sesion de YouTube Music.
library;

export 'youtube_extension_stub.dart'
    if (dart.library.js_interop) 'youtube_extension_web.dart';
