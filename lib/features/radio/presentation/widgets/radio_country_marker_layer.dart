import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

class RadioCountryPin {
  const RadioCountryPin({
    required this.point,
    required this.country,
    required this.stationCount,
    required this.selected,
  });

  final LatLng point;
  final RadioCountry country;
  final int stationCount;
  final bool selected;
}

class RadioCountryMarkerLayer extends StatelessWidget {
  const RadioCountryMarkerLayer({
    super.key,
    required this.pins,
    required this.onSelected,
  });

  static const _targetSize = 48.0;

  final List<RadioCountryPin> pins;
  final ValueChanged<RadioCountry> onSelected;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    final center = camera.nonRotatedSize.center(Offset.zero);
    final radius = camera.nonRotatedSize.shortestSide / 2 - _targetSize / 2;
    final worldWidth = camera.getWorldWidthAtZoom();
    final groups = <({Offset anchor, List<RadioCountryPin> pins})>[];

    for (final pin in pins) {
      var point = camera.latLngToScreenOffset(pin.point);
      if (worldWidth > 0) {
        // Use the same repeated world as the marker closest to the viewport.
        final shift =
            ((center.dx - point.dx) / worldWidth).round() * worldWidth;
        point = point.translate(shift, 0);
      }
      if ((point - center).distance > radius) continue;

      final groupIndex = groups.indexWhere(
        (group) =>
            (group.anchor.dx - point.dx).abs() < _targetSize &&
            (group.anchor.dy - point.dy).abs() < _targetSize,
      );
      if (groupIndex == -1) {
        groups.add((anchor: point, pins: [pin]));
      } else {
        groups[groupIndex].pins.add(pin);
      }
    }

    return MarkerLayer(
      markers: [
        for (final group in groups)
          Marker(
            point: group.pins.first.point,
            width: _targetSize,
            height: _targetSize,
            child: _CountryPinButton(pins: group.pins, onSelected: onSelected),
          ),
      ],
    );
  }
}

class _CountryPinButton extends StatelessWidget {
  const _CountryPinButton({required this.pins, required this.onSelected});

  final List<RadioCountryPin> pins;
  final ValueChanged<RadioCountry> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final selected = pins.any((pin) => pin.selected);
    final single = pins.length == 1;
    final first = pins.first;
    final label = single
        ? radioCountryFlag(first.country.code)
        : '+${pins.length}';
    final tooltip = single
        ? '${first.country.name} · ${_stationCountLabel(first)}'
        : LocaleKeys.radio_map_choose_country.tr();
    final badge = Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: selected ? colors.primaryContainer : colors.surface,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? colors.primary : colors.outlineVariant,
          width: selected ? 2 : 1,
        ),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          color: selected ? colors.onPrimaryContainer : colors.onSurface,
          fontSize: single ? 17 : 12,
          fontWeight: FontWeight.w800,
        ),
      ),
    );

    if (single) {
      return IconButton(
        tooltip: tooltip,
        isSelected: selected,
        onPressed: () => onSelected(first.country),
        icon: badge,
        padding: EdgeInsets.zero,
      );
    }

    return PopupMenuButton<RadioCountry>(
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      position: PopupMenuPosition.under,
      onSelected: onSelected,
      color: colors.surfaceBright,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      constraints: const BoxConstraints(minWidth: 220, maxWidth: 300),
      itemBuilder: (context) => [
        for (final pin in pins)
          PopupMenuItem(
            value: pin.country,
            child: RadioCountryMenuLabel(
              country: pin.country,
              selected: pin.selected,
              detail: _stationCountLabel(pin),
            ),
          ),
      ],
      child: Center(child: badge),
    );
  }

  String _stationCountLabel(RadioCountryPin pin) =>
      LocaleKeys.stations_count.tr(args: ['${pin.stationCount}']);
}

class RadioCountryMenuLabel extends StatelessWidget {
  const RadioCountryMenuLabel({
    super.key,
    required this.country,
    required this.selected,
    this.detail,
  });

  final RadioCountry country;
  final bool selected;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      selected: selected,
      child: Row(
        children: [
          Text(radioCountryFlag(country.code)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(country.name, style: theme.textTheme.bodyMedium),
                if (detail case final description?)
                  Text(
                    description,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          if (selected)
            Icon(
              Icons.check_rounded,
              size: 18,
              color: theme.colorScheme.primary,
            ),
        ],
      ),
    );
  }
}

final _countryCodePattern = RegExp(r'^[A-Z]{2}$');

String radioCountryFlag(String code) {
  final countryCode = code.trim().toUpperCase();
  if (!_countryCodePattern.hasMatch(countryCode)) return '';
  const regionalIndicatorA = 0x1F1E6;
  const asciiA = 0x41;
  return String.fromCharCodes(
    countryCode.codeUnits.map((letter) => regionalIndicatorA + letter - asciiA),
  );
}
