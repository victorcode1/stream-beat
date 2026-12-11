import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/offline/presentation/controllers/offline_collection_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Boton para guardar una lista entera y escucharla sin conexion.
///
/// Muestra el avance mientras baja (tocarlo cancela) y una palomita cuando
/// todas las canciones ya estan en el dispositivo.
class OfflineCollectionButton extends ConsumerWidget {
  const OfflineCollectionButton({
    super.key,
    required this.collectionId,
    required this.videoIds,
  });

  /// Identifica la lista ("favorites", "yt:<id>"…).
  final String collectionId;
  final List<String> videoIds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // En la web no hay donde guardar los archivos.
    if (kIsWeb || videoIds.isEmpty) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    final progress = ref.watch(
      offlineCollectionControllerProvider.select(
        (downloads) => downloads[collectionId],
      ),
    );
    final notifier = ref.read(offlineCollectionControllerProvider.notifier);

    if (progress != null) {
      return IconButton(
        key: const Key('offline-collection-cancel'),
        tooltip: LocaleKeys.offline_collection_downloading.tr(
          args: ['${progress.done}', '${progress.total}'],
        ),
        onPressed: () => notifier.cancel(collectionId),
        icon: SizedBox.square(
          dimension: 24,
          child: Stack(
            alignment: Alignment.center,
            children: [
              CircularProgressIndicator(
                value: progress.done == 0 ? null : progress.fraction,
                strokeWidth: 2.4,
              ),
              const Icon(Icons.close_rounded, size: 14),
            ],
          ),
        ),
      );
    }

    final saved = ref.watch(offlineVideoIdsProvider).value ?? const {};
    final allSaved = videoIds.every(saved.contains);
    if (allSaved) {
      return IconButton(
        key: const Key('offline-collection-ready'),
        tooltip: LocaleKeys.offline_collection_ready.tr(),
        onPressed: () => ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(LocaleKeys.offline_collection_already.tr())),
        ),
        icon: Icon(Icons.download_done_rounded, color: colors.primary),
      );
    }

    return IconButton(
      key: const Key('offline-collection-download'),
      tooltip: LocaleKeys.offline_collection_download.tr(),
      onPressed: () =>
          unawaited(notifier.download(collectionId, List.of(videoIds))),
      icon: const Icon(Icons.download_for_offline_outlined),
    );
  }
}
