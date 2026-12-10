import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart'
    show settingsBoxName;
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const String _particleSphereKey = 'particle_sphere_enabled';

/// Si se muestra la esfera de particulas de fondo. Encendida por defecto;
/// apagarla ahorra bateria.
final particleSphereEnabledProvider =
    NotifierProvider<ParticleSphereController, bool>(
      ParticleSphereController.new,
    );

class ParticleSphereController extends Notifier<bool> {
  @override
  bool build() => Hive.box(settingsBoxName).get(_particleSphereKey) != false;

  Future<void> setEnabled(bool enabled) async {
    await Hive.box(settingsBoxName).put(_particleSphereKey, enabled);
    if (ref.mounted) state = enabled;
  }
}
