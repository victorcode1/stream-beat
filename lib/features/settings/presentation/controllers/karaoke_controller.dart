import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart'
    show settingsBoxName;
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const String _karaokeKey = 'karaoke_enabled';

/// Si el reproductor grande muestra la letra de la cancion. Encendido por
/// defecto.
final karaokeEnabledProvider = NotifierProvider<KaraokeController, bool>(
  KaraokeController.new,
);

class KaraokeController extends Notifier<bool> {
  @override
  bool build() => Hive.box(settingsBoxName).get(_karaokeKey) != false;

  Future<void> setEnabled(bool enabled) async {
    await Hive.box(settingsBoxName).put(_karaokeKey, enabled);
    if (ref.mounted) state = enabled;
  }
}
