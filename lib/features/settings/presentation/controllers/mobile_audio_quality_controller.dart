import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart'
    show settingsBoxName;
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final mobileAudioQualityEnabledProvider =
    NotifierProvider<MobileAudioQualityController, bool>(
      MobileAudioQualityController.new,
    );

class MobileAudioQualityController extends Notifier<bool> {
  static const _key = 'mobile_audio_quality';

  @override
  bool build() {
    if (!Hive.isBoxOpen(settingsBoxName)) return false;
    return Hive.box(settingsBoxName).get(_key) != false;
  }

  Future<void> setEnabled(bool enabled) async {
    await Hive.box(settingsBoxName).put(_key, enabled);
    if (ref.mounted) state = enabled;
  }
}
