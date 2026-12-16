import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/radio/presentation/widgets/particle_globe.dart';
import 'package:flow_music/features/space_station/presentation/space_station_providers.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

GlobeSatellite? watchIssGlobeSatellite(BuildContext context, WidgetRef ref) {
  if (!ref.watch(issVisibleProvider)) return null;
  final tracker = ref.watch(issTrackerProvider).value;
  if (tracker == null) return null;

  final language = Localizations.localeOf(context).languageCode;
  final ocean = LocaleKeys.iss_ocean.tr();
  final label = LocaleKeys.iss_over.tr();
  return GlobeSatellite(
    positionAt: tracker.positionAt,
    describe: (country) =>
        label.replaceFirst('{}', country?.nameIn(language) ?? ocean),
  );
}
