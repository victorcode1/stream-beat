import 'dart:io';

import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:media_kit/media_kit.dart';

import 'libmpv_audioplayers.dart';

/// Cambia el motor de audioplayers por libmpv en Windows y Linux, donde el suyo
/// no abre emisoras HLS. En las demas plataformas no cambia nada.
void registerDesktopAudioEngine() {
  if (!Platform.isWindows && !Platform.isLinux) return;
  MediaKit.ensureInitialized();
  AudioplayersPlatformInterface.instance = LibmpvAudioplayers();
}
