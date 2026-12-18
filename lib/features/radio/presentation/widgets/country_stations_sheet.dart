import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/data/repositories/radio_browser_repository.dart';
import 'package:flow_music/features/radio/presentation/widgets/radio_country_marker_layer.dart';
import 'package:flow_music/features/radio/presentation/widgets/radio_station_tile.dart';
import 'package:flutter/material.dart';

/// Al elegir una emisora: la lista del pais y la posicion elegida.
typedef CountryStationSelected =
    void Function(List<RadioStation> stations, int index);

/// Emisoras mas escuchadas de [country]. Al tocar una se cierra la hoja y se
/// avisa a [onSelected] (quien la reproduce con la lista como cola).
Future<void> showCountryStationsSheet(
  BuildContext context, {
  required RadioCountry country,
  required CountryStationSelected onSelected,
  Future<List<RadioStation>> Function(String countryCode)? load,
}) {
  final loader =
      load ??
      (code) =>
          RadioBrowserRepository().searchStations(countryCode: code, limit: 60);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => CountryStationsSheet(
      country: country,
      load: loader,
      onSelected: onSelected,
    ),
  );
}

class CountryStationsSheet extends StatefulWidget {
  const CountryStationsSheet({
    super.key,
    required this.country,
    required this.load,
    required this.onSelected,
  });

  final RadioCountry country;
  final Future<List<RadioStation>> Function(String countryCode) load;
  final CountryStationSelected onSelected;

  @override
  State<CountryStationsSheet> createState() => _CountryStationsSheetState();
}

class _CountryStationsSheetState extends State<CountryStationsSheet> {
  late Future<List<RadioStation>?> _stations = _fetch();

  Future<List<RadioStation>?> _fetch() async {
    try {
      final stations = await widget.load(widget.country.code);
      return stations.where((s) => s.isPlayable).toList(growable: false);
    } on Exception {
      return null;
    }
  }

  void _retry() {
    final stations = _fetch();
    setState(() {
      _stations = stations;
    });
  }

  void _play(List<RadioStation> stations, int index) {
    Navigator.of(context).pop();
    widget.onSelected(stations, index);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final flag = radioCountryFlag(widget.country.code);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      minChildSize: 0.35,
      maxChildSize: 0.92,
      builder: (context, scrollController) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            child: Text(
              [flag, widget.country.name].where((s) => s.isNotEmpty).join(' '),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Expanded(
            child: FutureBuilder<List<RadioStation>?>(
              future: _stations,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                final stations = snapshot.data;
                if (stations == null) {
                  return _Message(
                    text: LocaleKeys.radio_map_error.tr(),
                    actionLabel: LocaleKeys.radio_map_retry.tr(),
                    onAction: _retry,
                  );
                }
                if (stations.isEmpty) {
                  return _Message(text: LocaleKeys.no_radio_results.tr());
                }
                return ListView.separated(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  itemCount: stations.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, index) => RadioStationTile(
                    station: stations[index],
                    onTap: () => _play(stations, index),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, this.actionLabel, this.onAction});

  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, textAlign: TextAlign.center),
            if (actionLabel != null) ...[
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
