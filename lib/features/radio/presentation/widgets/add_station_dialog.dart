import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/radio/data/custom_station.dart';
import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/data/repositories/country_catalog_repository.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_favorites_controller.dart';
import 'package:flow_music/features/radio/presentation/widgets/radio_country_marker_layer.dart'
    show radioCountryFlag;
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;

Future<void> showAddStationDialog(BuildContext context, WidgetRef ref) async {
  final station = await showDialog<RadioStation>(
    context: context,
    builder: (_) => const _AddStationDialog(),
  );
  if (station == null || !context.mounted) return;
  try {
    await ref.read(radioFavoritesControllerProvider.notifier).toggle(station);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(LocaleKeys.station_save_error.tr())),
      );
    }
  }
}

class _AddStationDialog extends StatefulWidget {
  const _AddStationDialog();

  @override
  State<_AddStationDialog> createState() => _AddStationDialogState();
}

class _AddStationDialogState extends State<_AddStationDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _stream = TextEditingController();
  final _website = TextEditingController();
  final _favicon = TextEditingController();
  final _countryClient = http.Client();
  late List<RadioCountry> _countries;
  String _countryCode = '';

  @override
  void initState() {
    super.initState();
    _countries = [...radioCountries]..sort((a, b) => a.name.compareTo(b.name));
    _loadCountries();
  }

  Future<void> _loadCountries() async {
    final catalog = await CountryCatalogRepository(
      client: _countryClient,
    ).countries();
    if (!mounted) return;
    final countriesByCode = {
      for (final country in radioCountries) country.code: country,
      for (final country in catalog) country.code: country,
    };
    setState(() {
      _countries = countriesByCode.values.toList()
        ..sort((a, b) => a.name.compareTo(b.name));
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _stream.dispose();
    _website.dispose();
    _favicon.dispose();
    _countryClient.close();
    super.dispose();
  }

  String? _validateUrl(String? value, {bool optional = false}) {
    if (optional && (value ?? '').trim().isEmpty) return null;
    return stationWebUri(value ?? '') == null
        ? LocaleKeys.station_invalid_url.tr()
        : null;
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    Navigator.of(context).pop(
      createCustomStation(
        name: _name.text,
        streamUrl: _stream.text,
        homepage: _website.text,
        favicon: _favicon.text,
        country: _countries
            .where((item) => item.code == _countryCode)
            .firstOrNull,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(LocaleKeys.station_add.tr()),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: LocaleKeys.station_name.tr(),
                ),
                validator: (value) => (value ?? '').trim().isEmpty
                    ? LocaleKeys.station_name_required.tr()
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _stream,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: LocaleKeys.station_stream_url.tr(),
                ),
                validator: _validateUrl,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _website,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: LocaleKeys.station_optional_website.tr(),
                ),
                validator: (value) => _validateUrl(value, optional: true),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _countryCode,
                isExpanded: true,
                menuMaxHeight: 320,
                decoration: InputDecoration(
                  labelText: LocaleKeys.station_optional_country.tr(),
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(LocaleKeys.station_no_country.tr()),
                  ),
                  for (final country in _countries)
                    DropdownMenuItem(
                      value: country.code,
                      child: Text(
                        '${radioCountryFlag(country.code)} ${country.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (code) => _countryCode = code ?? '',
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _favicon,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: LocaleKeys.station_optional_favicon.tr(),
                ),
                validator: (value) => _validateUrl(value, optional: true),
                onFieldSubmitted: (_) => _save(),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(LocaleKeys.cancel.tr()),
      ),
      FilledButton(onPressed: _save, child: Text(LocaleKeys.station_add.tr())),
    ],
  );
}
