import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/features/settings/presentation/controllers/keep_screen_on_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/mobile_audio_quality_controller.dart';
import 'package:flow_music/features/space_station/presentation/space_station_providers.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/audio_tools/presentation/controllers/audio_tools_controller.dart';
import 'package:flow_music/features/radio/presentation/widgets/add_station_dialog.dart';
import 'package:flow_music/features/settings/presentation/controllers/accent_color_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/audio_download_quality_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/auto_close_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/autoplay_enabled_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/karaoke_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/particle_sphere_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/default_playback_mode_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/settings_page_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart';
import 'package:flow_music/features/settings/presentation/controllers/visual_style_controller.dart';
import 'package:flow_music/features/settings/presentation/widgets/accent_color_palette.dart';
import 'package:flow_music/features/settings/presentation/widgets/developer_contact_card.dart';
import 'package:flow_music/features/settings/presentation/widgets/donation_card.dart';
import 'package:flow_music/features/settings/presentation/widgets/settings_web_card.dart';
import 'package:flow_music/features/settings/presentation/widgets/visual_style_selector.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class SettingsDesktopContent extends ConsumerWidget {
  const SettingsDesktopContent({
    super.key,
    required this.embedded,
    required this.onBack,
    required this.pageController,
  });

  final bool embedded;
  final VoidCallback onBack;
  final SettingsPageController pageController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final themeMode = ref.watch(themeModeControllerProvider);
    final themeModeController = ref.read(themeModeControllerProvider.notifier);
    final accent = ref.watch(accentColorControllerProvider);
    final accentController = ref.read(accentColorControllerProvider.notifier);
    final visualStyle = ref.watch(visualStyleControllerProvider);
    final visualStyleController = ref.read(
      visualStyleControllerProvider.notifier,
    );
    final autoplayEnabled = ref.watch(autoplayEnabledControllerProvider);
    final particleSphere = ref.watch(particleSphereEnabledProvider);
    final karaoke = ref.watch(karaokeEnabledProvider);
    final autoplayController = ref.read(
      autoplayEnabledControllerProvider.notifier,
    );
    final defaultPlaybackMode = ref.watch(
      defaultPlaybackModeControllerProvider,
    );
    final defaultPlaybackModeController = ref.read(
      defaultPlaybackModeControllerProvider.notifier,
    );
    final audioQuality = ref.watch(audioDownloadQualityControllerProvider);
    final audioQualityController = ref.read(
      audioDownloadQualityControllerProvider.notifier,
    );
    final autoCloseEnabled = ref.watch(autoCloseControllerProvider);
    final autoCloseController = ref.read(autoCloseControllerProvider.notifier);
    final smoothTransitions = ref.watch(
      audioToolsControllerProvider.select((s) => s.smoothTransitions),
    );
    final audioToolsController = ref.read(
      audioToolsControllerProvider.notifier,
    );

    final content = SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!embedded) ...[
                  Row(
                    children: [
                      IconButton(
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: onBack,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        LocaleKeys.settings.tr(),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 28),
                ],
                Expanded(
                  child: ListView(
                    children: [
                      SettingsWebCard(
                        icon: Icons.language_rounded,
                        title: LocaleKeys.language.tr(),
                        trailing: _SettingsDropdown<String>(
                          value: context.locale.languageCode,
                          onChanged: (String? newValue) {
                            if (newValue != null) {
                              pageController.persistLocale(
                                context,
                                ref,
                                newValue,
                              );
                            }
                          },
                          items: [
                            DropdownMenuItem(
                              value: 'en',
                              child: Text(LocaleKeys.english.tr()),
                            ),
                            DropdownMenuItem(
                              value: 'es',
                              child: Text(LocaleKeys.spanish.tr()),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.storage_rounded,
                        title: LocaleKeys.storage_manager.tr(),
                        subtitle: LocaleKeys.storage_manager_subtitle.tr(),
                        trailing: FilledButton.tonalIcon(
                          onPressed: () =>
                              pageController.showStorageManager(context, ref),
                          icon: const Icon(Icons.folder_open_rounded),
                          label: Text(LocaleKeys.open.tr()),
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.queue_music_rounded,
                        title: LocaleKeys.autoplay_queue.tr(),
                        subtitle: LocaleKeys.autoplay_queue_subtitle.tr(),
                        trailing: Switch(
                          value: autoplayEnabled,
                          onChanged: autoplayController.setEnabled,
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.network_cell_outlined,
                        title: LocaleKeys.mobile_audio_quality.tr(),
                        subtitle: LocaleKeys.mobile_audio_quality_subtitle.tr(),
                        trailing: Switch(
                          value: ref.watch(mobileAudioQualityEnabledProvider),
                          onChanged: ref
                              .read(mobileAudioQualityEnabledProvider.notifier)
                              .setEnabled,
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.brightness_high_outlined,
                        title: LocaleKeys.keep_screen_on.tr(),
                        subtitle: LocaleKeys.keep_screen_on_subtitle.tr(),
                        trailing: Switch(
                          value: ref.watch(keepScreenOnProvider),
                          onChanged: ref
                              .read(keepScreenOnProvider.notifier)
                              .setEnabled,
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.satellite_alt_rounded,
                        title: LocaleKeys.iss_title.tr(),
                        subtitle: LocaleKeys.iss_source.tr(),
                        trailing: Switch(
                          value: ref.watch(issVisibleProvider),
                          onChanged: ref
                              .read(issVisibleProvider.notifier)
                              .setVisible,
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.blur_on_rounded,
                        title: LocaleKeys.particle_background.tr(),
                        subtitle: LocaleKeys.particle_background_subtitle.tr(),
                        trailing: Switch(
                          value: particleSphere,
                          onChanged: ref
                              .read(particleSphereEnabledProvider.notifier)
                              .setEnabled,
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.add_link_rounded,
                        title: LocaleKeys.add_stations.tr(),
                        subtitle: LocaleKeys.add_stations_subtitle.tr(),
                        trailing: FilledButton.tonalIcon(
                          onPressed: () => showAddStationDialog(context, ref),
                          icon: const Icon(Icons.add_rounded),
                          label: Text(LocaleKeys.add_stations.tr()),
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.lyrics_rounded,
                        title: LocaleKeys.karaoke.tr(),
                        subtitle: LocaleKeys.karaoke_subtitle.tr(),
                        trailing: Switch(
                          value: karaoke,
                          onChanged: ref
                              .read(karaokeEnabledProvider.notifier)
                              .setEnabled,
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.play_circle_outline_rounded,
                        title: LocaleKeys.default_playback_mode.tr(),
                        trailing: _SettingsDropdown<PlaybackMode>(
                          value: defaultPlaybackMode,
                          onChanged: (PlaybackMode? newValue) {
                            if (newValue != null) {
                              defaultPlaybackModeController.setMode(newValue);
                            }
                          },
                          items: [
                            DropdownMenuItem(
                              value: PlaybackMode.audio,
                              child: Text(LocaleKeys.audio.tr()),
                            ),
                            DropdownMenuItem(
                              value: PlaybackMode.video,
                              child: Text(LocaleKeys.video.tr()),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.blur_on_rounded,
                        title: LocaleKeys.smooth_transitions.tr(),
                        subtitle: LocaleKeys.smooth_transitions_subtitle.tr(),
                        trailing: Switch(
                          value: smoothTransitions,
                          onChanged: audioToolsController.setSmoothTransitions,
                        ),
                      ),
                      if (supportsAutoClose) ...[
                        const SizedBox(height: 9),
                        SettingsWebCard(
                          icon: Icons.timer_outlined,
                          title: pageController.autoCloseTitle,
                          subtitle: LocaleKeys.auto_close_subtitle.tr(),
                          trailing: Switch(
                            value: autoCloseEnabled,
                            onChanged: autoCloseController.setEnabled,
                          ),
                        ),
                      ],
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.high_quality_rounded,
                        title: LocaleKeys.audio_download_quality.tr(),
                        trailing: _SettingsDropdown<AudioDownloadQuality>(
                          value: audioQuality,
                          onChanged: (AudioDownloadQuality? newValue) {
                            if (newValue != null) {
                              audioQualityController.setQuality(newValue);
                            }
                          },
                          items: [
                            DropdownMenuItem(
                              value: AudioDownloadQuality.high,
                              child: Text(LocaleKeys.audio_quality_high.tr()),
                            ),
                            DropdownMenuItem(
                              value: AudioDownloadQuality.medium,
                              child: Text(LocaleKeys.audio_quality_medium.tr()),
                            ),
                            DropdownMenuItem(
                              value: AudioDownloadQuality.low,
                              child: Text(LocaleKeys.audio_quality_low.tr()),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 9),
                      SettingsWebCard(
                        icon: Icons.style_rounded,
                        title: LocaleKeys.visual_style.tr(),
                        subtitle: visualStyle.alwaysDark
                            ? LocaleKeys.visual_style_always_dark.tr()
                            : LocaleKeys.theme_and_appearance.tr(),
                        trailing: SizedBox(
                          width: 340,
                          child: VisualStyleSelector(
                            current: visualStyle,
                            onSelected: visualStyleController.setStyle,
                          ),
                        ),
                      ),
                      const SizedBox(height: 9),
                      // Mola y Carteles traen su propio color y son siempre
                      // oscuros: apariencia y acento solo aplican al resto.
                      if (!visualStyle.alwaysDark) ...[
                        SettingsWebCard(
                          icon: pageController.themeModeIcon(themeMode),
                          title: LocaleKeys.theme_mode.tr(),
                          trailing: _SettingsDropdown<ThemeMode>(
                            value: themeMode,
                            onChanged: (ThemeMode? newValue) {
                              if (newValue != null) {
                                themeModeController.setMode(newValue);
                              }
                            },
                            items: [
                              DropdownMenuItem(
                                value: ThemeMode.system,
                                child: Text(LocaleKeys.theme_mode_system.tr()),
                              ),
                              DropdownMenuItem(
                                value: ThemeMode.light,
                                child: Text(LocaleKeys.theme_mode_light.tr()),
                              ),
                              DropdownMenuItem(
                                value: ThemeMode.dark,
                                child: Text(LocaleKeys.theme_mode_dark.tr()),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 9),
                      ],
                      if (visualStyle.usesAccent) ...[
                        SettingsWebCard(
                          icon: Icons.palette_rounded,
                          title: LocaleKeys.accent_color.tr(),
                          subtitle: LocaleKeys.theme_and_appearance.tr(),
                          trailing: SizedBox(
                            width: 340,
                            child: AccentColorPalette(
                              current: accent,
                              onSelected: accentController.setAccent,
                              minSwatchSize: 44,
                              maxSwatchSize: 48,
                              spacing: 10,
                            ),
                          ),
                        ),
                        const SizedBox(height: 9),
                      ],
                      const DonationCard(),
                      const SizedBox(height: 9),
                      const DeveloperContactCard(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (embedded) {
      return ColoredBox(color: Colors.transparent, child: content);
    }

    return Scaffold(backgroundColor: Colors.transparent, body: content);
  }
}

class _SettingsDropdown<T> extends StatelessWidget {
  const _SettingsDropdown({
    required this.value,
    required this.items,
    required this.onChanged,
  });

  final T value;
  final List<DropdownMenuItem<T>> items;
  final ValueChanged<T?> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Material(
      color: colors.primary.withValues(alpha: 0.10),
      shape: const StadiumBorder(),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          items: items,
          onChanged: onChanged,
          icon: const Icon(Icons.keyboard_arrow_down_rounded),
          iconEnabledColor: colors.primary,
          style: theme.textTheme.labelLarge,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          borderRadius: BorderRadius.circular(12),
        ),
      ),
    );
  }
}
