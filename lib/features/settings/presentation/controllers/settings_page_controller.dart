import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/adaptive_layout.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/settings/data/settings_local_data_source.dart';
import 'package:flow_music/features/settings/presentation/controllers/audio_download_quality_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/auto_close_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/storage/presentation/controllers/storage_usage_controller.dart';
import 'package:flow_music/features/storage/presentation/widgets/storage_manager_content.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Helpers y acciones de presentacion para la pantalla de ajustes.
class SettingsPageController {
  const SettingsPageController();

  String get autoCloseTitle =>
      (autoCloseStopsPlaybackOnly
              ? LocaleKeys.auto_stop_playback
              : LocaleKeys.auto_close)
          .tr();

  String languageName(String languageCode) {
    return switch (languageCode) {
      'es' => LocaleKeys.spanish.tr(),
      _ => LocaleKeys.english.tr(),
    };
  }

  String themeModeLabel(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => LocaleKeys.theme_mode_light.tr(),
      ThemeMode.dark => LocaleKeys.theme_mode_dark.tr(),
      ThemeMode.system => LocaleKeys.theme_mode_system.tr(),
    };
  }

  String audioQualityLabel(AudioDownloadQuality quality) {
    return switch (quality) {
      AudioDownloadQuality.high => LocaleKeys.audio_quality_high.tr(),
      AudioDownloadQuality.medium => LocaleKeys.audio_quality_medium.tr(),
      AudioDownloadQuality.low => LocaleKeys.audio_quality_low.tr(),
    };
  }

  String playbackModeLabel(PlaybackMode mode) {
    return switch (mode) {
      PlaybackMode.audio => LocaleKeys.audio.tr(),
      PlaybackMode.video => LocaleKeys.video.tr(),
    };
  }

  IconData themeModeIcon(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => Icons.light_mode_rounded,
      ThemeMode.dark => Icons.dark_mode_rounded,
      ThemeMode.system => Icons.brightness_auto_rounded,
    };
  }

  Future<void> persistLocale(
    BuildContext context,
    WidgetRef ref,
    String languageCode,
  ) async {
    await context.setLocale(Locale(languageCode));
    final stored = const SettingsLocalDataSource().read();
    await const SettingsLocalDataSource().write(
      stored.copyWith(
        locale: languageCode,
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> showStorageManager(BuildContext context, WidgetRef ref) async {
    ref.invalidate(storageUsageControllerProvider);

    if (useFlowDesktopShell(context)) {
      final colors = Theme.of(context).colorScheme;
      await showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          backgroundColor: colors.surfaceBright,
          surfaceTintColor: Colors.transparent,
          clipBehavior: Clip.antiAlias,
          child: const SizedBox(width: 460, child: StorageManagerContent()),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => const SafeArea(child: StorageManagerContent()),
    );
  }
}
