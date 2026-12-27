import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/storage/data/storage_usage.dart';
import 'package:flow_music/features/storage/presentation/controllers/storage_usage_controller.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class StorageManagerContent extends ConsumerWidget {
  const StorageManagerContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final usage = ref.watch(storageUsageControllerProvider);
    final controller = ref.read(storageUsageControllerProvider.notifier);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 14, 18, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  LocaleKeys.storage_manager.tr(),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                tooltip: LocaleKeys.close.tr(),
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const SizedBox(height: 10),
          usage.when(
            loading: () => const SizedBox(
              height: 112,
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => Center(
              child: TextButton.icon(
                onPressed: controller.refresh,
                icon: const Icon(Icons.refresh_rounded),
                label: Text(LocaleKeys.retry.tr()),
              ),
            ),
            data: (data) => _buildUsage(context, data, controller),
          ),
        ],
      ),
    );
  }

  Widget _buildUsage(
    BuildContext context,
    StorageUsage data,
    StorageUsageController controller,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            color: colors.onSurface.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  LocaleKeys.total_storage.tr(),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _formatBytes(data.totalBytes),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        _StorageUsageRow(
          icon: Icons.download_done_rounded,
          title: LocaleKeys.downloaded_files.tr(),
          detail: '${data.downloadCount} · ${_formatBytes(data.downloadBytes)}',
        ),
        const Divider(height: 1),
        _StorageUsageRow(
          icon: Icons.offline_bolt_rounded,
          title: LocaleKeys.offline_library.tr(),
          detail: '${data.offlineCount} · ${_formatBytes(data.offlineBytes)}',
          onClear: data.offlineBytes == 0 ? null : controller.clearOffline,
        ),
        const Divider(height: 1),
        _StorageUsageRow(
          icon: Icons.history_rounded,
          title: LocaleKeys.recent_audio.tr(),
          detail: '${data.recentCount} · ${_formatBytes(data.recentBytes)}',
          onClear: data.recentBytes == 0 ? null : controller.clearRecent,
        ),
        const Divider(height: 1),
        _StorageUsageRow(
          icon: Icons.cached_rounded,
          title: LocaleKeys.app_cache.tr(),
          detail: _formatBytes(data.cacheBytes),
          onClear: data.cacheBytes == 0 ? null : controller.clearCache,
        ),
      ],
    );
  }
}

class _StorageUsageRow extends StatelessWidget {
  const _StorageUsageRow({
    required this.icon,
    required this.title,
    required this.detail,
    this.onClear,
  });

  final IconData icon;
  final String title;
  final String detail;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: colors.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodyMedium),
                const SizedBox(height: 3),
                Text(
                  detail,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (onClear != null)
            TextButton(onPressed: onClear, child: Text(LocaleKeys.clear.tr())),
        ],
      ),
    );
  }
}

String _formatBytes(int bytes) {
  if (bytes <= 0) return '0 B';
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var size = bytes.toDouble();
  var unit = 0;
  while (size >= 1024 && unit < units.length - 1) {
    size /= 1024;
    unit++;
  }
  final formatted = size >= 100 || unit == 0
      ? size.toStringAsFixed(0)
      : size.toStringAsFixed(1);
  return '$formatted ${units[unit]}';
}
