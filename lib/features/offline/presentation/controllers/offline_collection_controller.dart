import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/core/utils/main_controller.dart';
import 'package:flow_music/features/offline/data/offline_audio_store_stub.dart'
    if (dart.library.io) 'package:flow_music/features/offline/data/offline_audio_store_io.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show Key;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Ids de las canciones guardadas sin conexion en el dispositivo.
final offlineVideoIdsProvider = FutureProvider<Set<String>>((ref) async {
  final audios = await listOfflineAudios();
  return {for (final audio in audios) audio.videoId};
});

/// Baja la copia sin conexion de una cancion. Separado para poder probar el
/// controller sin red.
final offlineCopyDownloaderProvider = Provider<Future<void> Function(String)>(
  (ref) =>
      (videoId) => ref.read(songController).downloadOfflineCopy(videoId),
);

/// Avisos al usuario. Separado para poder probar el controller sin la UI.
final offlineCollectionNotifierProvider = Provider<void Function(String)>(
  (ref) =>
      (message) => ref
          .read(mainController)
          .sendMesage(message, textKey: const Key('toast-offline-collection')),
);

/// Avance de la descarga de una lista.
@immutable
class OfflineCollectionProgress {
  const OfflineCollectionProgress({
    required this.total,
    this.done = 0,
    this.failed = 0,
  });

  final int total;

  /// Canciones ya procesadas (guardadas o fallidas).
  final int done;
  final int failed;

  double get fraction => total == 0 ? 0 : done / total;

  OfflineCollectionProgress advance({required bool ok}) =>
      OfflineCollectionProgress(
        total: total,
        done: done + 1,
        failed: ok ? failed : failed + 1,
      );
}

/// Descargas en curso por lista (favoritas, cada lista de YouTube…).
final offlineCollectionControllerProvider =
    NotifierProvider<
      OfflineCollectionController,
      Map<String, OfflineCollectionProgress>
    >(OfflineCollectionController.new);

/// Guarda sin conexion todas las canciones de una lista, una tras otra para
/// no disparar el limite de peticiones de YouTube. La reproduccion ya prefiere
/// la copia local, asi que despues la lista suena sin internet.
class OfflineCollectionController
    extends Notifier<Map<String, OfflineCollectionProgress>> {
  final Set<String> _cancelled = {};

  @override
  Map<String, OfflineCollectionProgress> build() => const {};

  bool isRunning(String collectionId) => state.containsKey(collectionId);

  /// Descarga las canciones de [videoIds] que aun no estan guardadas.
  Future<void> download(String collectionId, List<String> videoIds) async {
    if (isRunning(collectionId)) return;
    final notify = ref.read(offlineCollectionNotifierProvider);
    final saved = await ref.read(offlineVideoIdsProvider.future);
    final pending = [
      for (final id in videoIds.toSet())
        if (id.isNotEmpty && !saved.contains(id)) id,
    ];
    if (pending.isEmpty) {
      notify(LocaleKeys.offline_collection_already.tr());
      return;
    }

    _cancelled.remove(collectionId);
    _set(collectionId, OfflineCollectionProgress(total: pending.length));
    notify(
      LocaleKeys.offline_collection_started.tr(args: ['${pending.length}']),
    );

    final downloadCopy = ref.read(offlineCopyDownloaderProvider);
    var progress = OfflineCollectionProgress(total: pending.length);
    for (final videoId in pending) {
      if (!ref.mounted || _cancelled.contains(collectionId)) break;
      var ok = true;
      try {
        await downloadCopy(videoId);
      } catch (error) {
        ok = false;
        debugPrint('Offline download failed for $videoId: $error');
      }
      if (!ref.mounted) return;
      progress = progress.advance(ok: ok);
      _set(collectionId, progress);
      ref.invalidate(offlineVideoIdsProvider);
    }

    if (!ref.mounted) return;
    final cancelled = _cancelled.remove(collectionId);
    state = {...state}..remove(collectionId);
    if (cancelled) {
      notify(LocaleKeys.offline_collection_cancelled.tr());
    } else if (progress.failed > 0) {
      notify(
        LocaleKeys.offline_collection_failed.tr(args: ['${progress.failed}']),
      );
    } else {
      notify(LocaleKeys.offline_collection_done.tr(args: ['${progress.done}']));
    }
  }

  /// Detiene la descarga al terminar la cancion que se esta bajando.
  void cancel(String collectionId) {
    if (isRunning(collectionId)) _cancelled.add(collectionId);
  }

  void _set(String collectionId, OfflineCollectionProgress progress) {
    state = {...state, collectionId: progress};
  }
}
