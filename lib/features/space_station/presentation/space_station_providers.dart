import 'dart:async';

import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart'
    show settingsBoxName;
import 'package:flow_music/features/space_station/data/iss_orbit_repository.dart';
import 'package:flow_music/features/space_station/data/iss_tracker.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const String _visibleKey = 'iss_visible';
const String _orbitJsonKey = 'iss_orbit_json';
const String _orbitFetchedKey = 'iss_orbit_fetched_ms';

/// Si el planeta muestra la Estacion Espacial. Encendido por defecto.
final issVisibleProvider = NotifierProvider<IssVisibleController, bool>(
  IssVisibleController.new,
);

class IssVisibleController extends Notifier<bool> {
  @override
  bool build() => Hive.box(settingsBoxName).get(_visibleKey) != false;

  Future<void> setVisible(bool visible) async {
    await Hive.box(settingsBoxName).put(_visibleKey, visible);
    if (ref.mounted) state = visible;
  }
}

/// Elementos orbitales guardados en la caja local de ajustes.
class HiveIssOrbitCache implements IssOrbitCache {
  const HiveIssOrbitCache();

  Box get _box => Hive.box(settingsBoxName);

  @override
  ({String json, DateTime fetchedAt})? read() {
    final json = _box.get(_orbitJsonKey);
    final fetched = _box.get(_orbitFetchedKey);
    if (json is! String || fetched is! int) return null;
    return (
      json: json,
      fetchedAt: DateTime.fromMillisecondsSinceEpoch(fetched),
    );
  }

  @override
  Future<void> write(String json, DateTime fetchedAt) async {
    await _box.put(_orbitJsonKey, json);
    await _box.put(_orbitFetchedKey, fetchedAt.millisecondsSinceEpoch);
  }
}

final issOrbitRepositoryProvider = Provider<IssOrbitRepository>((ref) {
  final repository = IssOrbitRepository(cache: const HiveIssOrbitCache());
  ref.onDispose(repository.close);
  return repository;
});

/// El rastreador de la estacion; `null` si esta oculta o no hay datos.
final issTrackerProvider = FutureProvider<IssTracker?>((ref) async {
  if (!ref.watch(issVisibleProvider)) return null;
  final repository = ref.watch(issOrbitRepositoryProvider);
  final refresh = Timer(repository.refreshAfter, ref.invalidateSelf);
  ref.onDispose(refresh.cancel);
  return repository.load();
});
