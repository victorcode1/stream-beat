import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart'
    show settingsBoxName;
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final keepScreenOnProvider = NotifierProvider<KeepScreenOnController, bool>(
  KeepScreenOnController.new,
);

class KeepScreenOnController extends Notifier<bool> {
  static const _key = 'keep_screen_on';

  @override
  bool build() => Hive.box(settingsBoxName).get(_key) == true;

  Future<void> setEnabled(bool enabled) async {
    await Hive.box(settingsBoxName).put(_key, enabled);
    if (ref.mounted) state = enabled;
  }
}
