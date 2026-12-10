import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'auto_close_controller.g.dart';

const _autoCloseKey = 'auto_close_enabled';

bool get supportsAutoClose =>
    !kIsWeb && defaultTargetPlatform != TargetPlatform.fuchsia;

bool get autoCloseStopsPlaybackOnly =>
    defaultTargetPlatform == TargetPlatform.iOS;

@Riverpod(keepAlive: true)
class AutoCloseController extends _$AutoCloseController {
  @override
  bool build() => Hive.box(settingsBoxName).get(_autoCloseKey) == true;

  Future<void> setEnabled(bool enabled) async {
    await Hive.box(settingsBoxName).put(_autoCloseKey, enabled);
    if (ref.mounted) state = enabled;
  }
}
