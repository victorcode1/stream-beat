import 'package:just_audio_media_kit/just_audio_media_kit.dart';

/// Da a just_audio un motor (libmpv) en Windows, donde no trae uno propio. En
/// las demas plataformas no cambia nada.
void registerDesktopAudioEngine() {
  JustAudioMediaKit.title = 'StreamBeat Music';
  JustAudioMediaKit.ensureInitialized(linux: false);
}
