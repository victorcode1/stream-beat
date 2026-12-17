import 'package:flow_music/features/settings/presentation/widgets/keep_screen_on_scope.dart';
import 'package:flow_music/features/space_station/presentation/iss_globe_satellite.dart';
import 'package:flow_music/features/country_news/presentation/country_headlines.dart';
import 'package:flow_music/core/theme/desktop_theme.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/theme/custom_theme.dart';
import 'package:flow_music/core/utils/adaptive_layout.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/home/data/location_service.dart';
import 'package:flow_music/features/home/presentation/providers/text_search.dart';
import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/presentation/widgets/radio_country_marker_layer.dart';
import 'package:flow_music/features/radio/data/repositories/country_catalog_repository.dart';
import 'package:flow_music/features/radio/data/repositories/radio_browser_repository.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_favorites_controller.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_queue_controller.dart';
import 'package:flow_music/features/radio/presentation/utils/play_radio_station.dart';
import 'package:flow_music/features/radio/presentation/widgets/particle_globe.dart';
import 'package:flow_music/features/radio/presentation/widgets/radio_playlist_actions.dart';
import 'package:flow_music/features/settings/presentation/controllers/particle_sphere_controller.dart';
import 'package:flow_music/shared/widgets/particle_sphere.dart';
import 'package:flow_music/features/radio/presentation/pages/radio_player_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:latlong2/latlong.dart';

const String _naturalEarthMapAsset =
    'assets/maps/ne_110m_admin_0_countries.geojson';

/// Color de "estas aqui", igual que el punto del planeta.
const _userLocationColor = Color(0xFF3D8BFF);

class _WorldPolygon {
  const _WorldPolygon({required this.points, required this.holes});

  final List<LatLng> points;
  final List<List<LatLng>> holes;
}

Future<List<_WorldPolygon>> _loadWorldPolygons() async {
  final source = await rootBundle.loadString(_naturalEarthMapAsset);
  final collection = jsonDecode(source) as Map<String, dynamic>;
  final features = collection['features'] as List<dynamic>? ?? const [];
  final polygons = <_WorldPolygon>[];

  for (final feature in features.whereType<Map<String, dynamic>>()) {
    final geometry = feature['geometry'] as Map<String, dynamic>?;
    if (geometry == null) continue;

    final coordinates = geometry['coordinates'];
    switch (geometry['type']) {
      case 'Polygon':
        _appendWorldPolygon(polygons, coordinates);
      case 'MultiPolygon':
        if (coordinates is List<dynamic>) {
          for (final polygonCoordinates in coordinates) {
            _appendWorldPolygon(polygons, polygonCoordinates);
          }
        }
    }
  }

  return List.unmodifiable(polygons);
}

void _appendWorldPolygon(List<_WorldPolygon> polygons, dynamic rawCoordinates) {
  if (rawCoordinates is! List<dynamic> || rawCoordinates.isEmpty) return;

  final points = _decodeGeoJsonRing(rawCoordinates.first);
  if (points.length < 3) return;

  final holes = rawCoordinates
      .skip(1)
      .map(_decodeGeoJsonRing)
      .where((ring) => ring.length >= 3)
      .toList(growable: false);
  polygons.add(_WorldPolygon(points: points, holes: holes));
}

List<LatLng> _decodeGeoJsonRing(dynamic rawRing) {
  if (rawRing is! List<dynamic>) return const [];

  return rawRing
      .whereType<List<dynamic>>()
      .where((pair) => pair.length >= 2)
      .map(
        (pair) =>
            LatLng((pair[1] as num).toDouble(), (pair[0] as num).toDouble()),
      )
      .toList(growable: false);
}

String _stationPlaybackId(RadioStation station) =>
    station.stationUuid.isEmpty ? station.streamUrl : station.stationUuid;

String _normalizeCountryQuery(String value) {
  const replacements = {
    'á': 'a',
    'é': 'e',
    'í': 'i',
    'ó': 'o',
    'ú': 'u',
    'ü': 'u',
    'ñ': 'n',
  };
  var normalized = value.trim().toLowerCase();
  for (final entry in replacements.entries) {
    normalized = normalized.replaceAll(entry.key, entry.value);
  }
  return normalized;
}

class RadioMapExplorerPage extends ConsumerStatefulWidget {
  const RadioMapExplorerPage({super.key});

  @override
  ConsumerState<RadioMapExplorerPage> createState() =>
      _RadioMapExplorerPageState();
}

class _RadioMapExplorerPageState extends ConsumerState<RadioMapExplorerPage> {
  static const _initialCenter = LatLng(19, -64);
  static const _initialZoom = 3.65;
  static const _desktopInitialZoom = 3.9;
  static const _locationZoom = 5.75;
  static const _desktopLocationZoom = 5.95;
  static const _maxVisibleCountries = 14;
  static const _stationsPerCountry = 30;
  // La lista de emisoras arranca escondida (solo asoma su cabecera): se
  // abre al elegir un pais y se vuelve a esconder al elegir una emisora.
  //
  // En movil la lista esta abierta o cerrada, nunca a medias: cerrada se
  // convierte en una capsula flotante (_StationsDock) sobre las pestañas.
  static const _sheetInitialChildSize = 0.0;
  static const _sheetMinChildSize = 0.0;
  static const _sheetCountrySize = 0.56;
  static const _sheetMaxChildSize = 0.74;

  final RadioBrowserRepository _repository = RadioBrowserRepository();
  final CountryCatalogRepository _countryCatalogRepository =
      CountryCatalogRepository();
  final LocationService _locationService = const LocationService();
  final _sheetController = DraggableScrollableController();
  final MapController _mapController = MapController();
  late final TextEditingController _searchController;
  final Map<String, List<RadioStation>> _countryStationCache = {};
  final Map<String, Future<List<RadioStation>>> _pendingCountryLoads = {};

  StreamSubscription<PlayerState>? _playerStateSubscription;
  StreamSubscription<Object?>? _mediaItemSubscription;
  Timer? _mapDebounce;
  Timer? _searchDebounce;
  String _lastSearchText = '';
  int _loadToken = 0;
  String _visibleCountryKey = '';
  String? _playingStationUuid;
  PlayerState _playerState = PlayerState.stopped;
  String? _loadingStationId;
  bool _desktopPanelExpanded = false;
  bool _isLoadingStations = true;
  bool _isSearching = false;
  bool _didResolveInitialLocation = false;
  bool _isResolvingLocation = false;
  late final AppLifecycleListener _locationLifecycle;
  late double _userLocationZoom;
  bool _isMapReady = false;
  String? _errorMessage;
  RadioCountry? _selectedCountry;

  /// A donde mira el planeta de particulas: sigue a la camara del mapa, que
  /// queda oculto y solo decide que paises cargar.
  GlobePoint? _globeFocus;

  /// Ubicacion del usuario (si dio permiso) y su pais, para marcarlo en el
  /// planeta y llevarlo alli con un boton.
  GlobePoint? _userLocation;
  RadioCountry? _userCountry;

  /// El usuario movio el mapa o eligio un pais: solo entonces tiene sentido
  /// el boton «Volver al mundo», que se oculta solo al volver.
  bool _awayFromWorld = false;
  List<RadioCountry> _visibleCountries = const [];
  List<RadioCountry> _markerCountries = const [];
  List<RadioCountry> _countryCatalog = radioCountries;
  List<RadioStation> _stations = const [];

  @override
  void initState() {
    super.initState();
    _locationLifecycle = AppLifecycleListener(
      onResume: () {
        if (ModalRoute.isCurrentOf(context) == true && _isMapReady) {
          unawaited(_refreshUserLocation());
        }
      },
    );
    _searchController = ref.read(searchProvider);
    _lastSearchText = _searchController.text.trim();
    _playerState = flowAudioHandler.player.state;
    _playingStationUuid = flowAudioHandler.mediaItem.value?.id;
    _mediaItemSubscription = flowAudioHandler.mediaItem.listen((item) {
      if (mounted) setState(() => _playingStationUuid = item?.id);
    });
    _playerStateSubscription = flowAudioHandler.player.onPlayerStateChanged
        .listen((state) {
          if (mounted) setState(() => _playerState = state);
        });
    _searchController.addListener(_onSearchChanged);
    _loadCountryCatalog();
  }

  @override
  void dispose() {
    _locationLifecycle.dispose();
    _mapDebounce?.cancel();
    _searchDebounce?.cancel();
    _playerStateSubscription?.cancel();
    _mediaItemSubscription?.cancel();
    _searchController.removeListener(_onSearchChanged);
    _sheetController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _onMapReady(double locationZoom) {
    _userLocationZoom = locationZoom;
    _isMapReady = true;
    final query = _searchController.text.trim();
    if (query.isEmpty) {
      _moveToInitialLocation();
    } else {
      _runSearch(query);
    }
  }

  Future<void> _loadCountryCatalog() async {
    final countries = await _countryCatalogRepository.countries();
    if (!mounted) return;

    setState(() => _countryCatalog = countries);
    if (_isMapReady && _searchController.text.trim().isEmpty) {
      _loadCountriesForCamera(_mapController.camera, force: true);
    }
  }

  Future<void> _moveToInitialLocation() async {
    unawaited(_loadCountriesForCamera(_mapController.camera, force: true));
    if (_didResolveInitialLocation) return;
    _didResolveInitialLocation = true;
    await _refreshUserLocation(prompt: true, center: true);
  }

  Future<void> _refreshUserLocation({
    bool prompt = false,
    bool center = false,
    bool showFailure = false,
  }) async {
    if (kIsWeb || _isResolvingLocation || !_isMapReady) return;
    setState(() => _isResolvingLocation = true);
    try {
      var access = await _locationService.locationAccessStatus();
      if (!mounted) return;
      if (access != LocationAccessStatus.available) {
        // macOS can report an undetermined status from a static check even
        // after the authorization callback allowed a fix in this session.
        final uncertainOnMac =
            defaultTargetPlatform == TargetPlatform.macOS &&
            access == LocationAccessStatus.permissionDenied;
        if (_userLocation != null && !uncertainOnMac) {
          setState(() {
            _userLocation = null;
            _userCountry = null;
          });
        }
        if (!prompt) return;
        final requested = await _showLocationAccessPrompt(access);
        if (!mounted || requested == null) return;
        access = requested;
        if (access != LocationAccessStatus.available) return;
      } else if (_userLocation != null) {
        if (center) _goToMyLocation();
        return;
      }

      final location = await _locationService.resolveLocation(
        timeLimit: const Duration(seconds: 20),
        checkedAccess: access,
      );
      if (!mounted) return;
      if (!location.isResolved) {
        if (showFailure) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            SnackBar(
              content: Text(LocaleKeys.location_position_unavailable.tr()),
            ),
          );
        }
        return;
      }

      final point = (
        latitude: location.latitude!,
        longitude: location.longitude!,
      );
      final shouldCenter =
          showFailure ||
          (center && !_awayFromWorld && _searchController.text.trim().isEmpty);
      setState(() {
        _userLocation = point;
        if (shouldCenter) _globeFocus = point;
      });
      if (shouldCenter) {
        _mapController.move(
          LatLng(point.latitude, point.longitude),
          _userLocationZoom,
        );
      }
      unawaited(_resolveUserCountry(point.latitude, point.longitude));
    } finally {
      if (mounted) setState(() => _isResolvingLocation = false);
    }
  }

  Future<void> _resolveUserCountry(double latitude, double longitude) async {
    final resolved = await _locationService.countryAt(latitude, longitude);
    if (!mounted ||
        _userLocation != (latitude: latitude, longitude: longitude)) {
      return;
    }
    final code =
        resolved.countryCode ??
        (await loadGlobeCountryShapes()).countryAt(latitude, longitude)?.code;
    if (code == null) return;
    if (!mounted ||
        _userLocation != (latitude: latitude, longitude: longitude)) {
      return;
    }
    final country = findRadioCountryByCode(code);
    if (country != null) setState(() => _userCountry = country);
  }

  /// Boton "mi pais": abre las emisoras del pais del usuario o, si no se
  /// sabe cual es, al menos gira el planeta hacia el.
  void _goToMyLocation() {
    final country = _userCountry;
    if (country != null) return _openCountry(country);
    final me = _userLocation;
    if (me == null) {
      unawaited(
        _refreshUserLocation(prompt: true, center: true, showFailure: true),
      );
      return;
    }
    setState(() => _globeFocus = me);
    _mapController.move(LatLng(me.latitude, me.longitude), _userLocationZoom);
  }

  Future<LocationAccessStatus?> _showLocationAccessPrompt(
    LocationAccessStatus status,
  ) async {
    if (status == LocationAccessStatus.webUnsupported) return null;

    final copy = switch (status) {
      LocationAccessStatus.serviceDisabled => (
        title: 'Activa tu ubicación',
        message:
            'Explorar por mapa funciona mejor cuando la ubicación del dispositivo está activa. Así podemos mostrarte radios cercanas desde el inicio.',
        action: 'Abrir ajustes',
      ),
      LocationAccessStatus.permissionDenied => (
        title: 'Permite usar tu ubicación',
        message:
            'Para una mejor experiencia en Explorar por mapa, permite la ubicación. Solo la usamos para centrar el mapa cerca de ti.',
        action: 'Permitir ubicación',
      ),
      LocationAccessStatus.permissionDeniedForever => (
        title: 'Habilita la ubicación',
        message:
            'El permiso de ubicación está bloqueado para StreamBeat. Puedes habilitarlo desde los ajustes de la app.',
        action: 'Abrir ajustes',
      ),
      LocationAccessStatus.available || LocationAccessStatus.webUnsupported => (
        title: '',
        message: '',
        action: '',
      ),
    };

    final shouldContinue = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          icon: const Icon(Icons.location_on_rounded),
          title: Text(copy.title),
          content: Text(copy.message),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Ahora no'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(copy.action),
            ),
          ],
        );
      },
    );
    if (!mounted || shouldContinue != true) return null;

    switch (status) {
      case LocationAccessStatus.permissionDenied:
        final result = await _locationService.requestLocationAccess();
        if (!mounted) return null;
        if (result != LocationAccessStatus.available) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'La ubicación sigue sin permiso. Puedes activarla luego desde Configuración.',
              ),
            ),
          );
        }
        return result;
      case LocationAccessStatus.permissionDeniedForever:
        await _locationService.openAppLocationSettings();
      case LocationAccessStatus.serviceDisabled:
        await _locationService.openDeviceLocationSettings();
      case LocationAccessStatus.available:
      case LocationAccessStatus.webUnsupported:
        break;
    }
    return null;
  }

  void _onPositionChanged(MapCamera camera, bool hasGesture) {
    final center = camera.center;
    final focus = (latitude: center.latitude, longitude: center.longitude);
    if (focus != _globeFocus && mounted) setState(() => _globeFocus = focus);
    if (hasGesture && !_awayFromWorld) setState(() => _awayFromWorld = true);
    if (_searchController.text.trim().isNotEmpty) return;

    _mapDebounce?.cancel();
    _mapDebounce = Timer(const Duration(milliseconds: 650), () {
      _loadCountriesForCamera(camera);
    });
  }

  Future<void> _loadCountriesForCamera(
    MapCamera camera, {
    bool force = false,
  }) async {
    final countries = _countriesForCamera(camera);
    final countryKey = countries.map((country) => country.code).join(',');
    if (!force && countryKey == _visibleCountryKey && _errorMessage == null) {
      return;
    }

    _visibleCountryKey = countryKey;
    final token = ++_loadToken;

    setState(() {
      _isSearching = false;
      _isLoadingStations = true;
      _errorMessage = null;
      _visibleCountries = countries;
      _selectedCountry = null;
    });

    try {
      final stationGroups = await Future.wait(
        countries.map(_stationsForCountry),
      );
      if (!mounted || token != _loadToken) return;

      final loadedCountries = <RadioCountry>[];
      final stations = <RadioStation>[];
      for (var i = 0; i < countries.length; i++) {
        final group = stationGroups[i];
        if (group.isEmpty) continue;
        loadedCountries.add(countries[i]);
        stations.addAll(group);
      }

      setState(() {
        _markerCountries = loadedCountries;
        _stations = stations;
        _isLoadingStations = false;
      });
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _errorMessage = LocaleKeys.radio_map_error.tr();
        _isLoadingStations = false;
      });
    }
  }

  List<RadioCountry> _countriesForCamera(MapCamera camera) {
    final bounds = camera.visibleBounds;
    final center = camera.center;
    final latitudePadding = math.max(2.5, (bounds.north - bounds.south) * 0.18);
    final longitudePadding = math.max(
      3.5,
      (bounds.east - bounds.west).abs() * 0.2,
    );
    final paddedSouth = (bounds.south - latitudePadding).clamp(-90.0, 90.0);
    final paddedNorth = (bounds.north + latitudePadding).clamp(-90.0, 90.0);
    final paddedWest = bounds.west - longitudePadding;
    final paddedEast = bounds.east + longitudePadding;
    final countries =
        _countryCatalog
            .where(
              (country) => country.intersects(
                boundsSouth: paddedSouth,
                boundsWest: paddedWest,
                boundsNorth: paddedNorth,
                boundsEast: paddedEast,
              ),
            )
            .toList()
          ..sort(
            (a, b) => a
                .distanceScore(center.latitude, center.longitude)
                .compareTo(b.distanceScore(center.latitude, center.longitude)),
          );

    return countries.take(_maxVisibleCountries).toList(growable: false);
  }

  Future<List<RadioStation>> _stationsForCountry(RadioCountry country) {
    final cached = _countryStationCache[country.code];
    if (cached != null) return Future.value(cached);

    final pending = _pendingCountryLoads[country.code];
    if (pending != null) return pending;

    final future = _repository
        .searchStations(countryCode: country.code, limit: _stationsPerCountry)
        .then((stations) {
          _countryStationCache[country.code] = stations;
          _pendingCountryLoads.remove(country.code);
          return stations;
        })
        .catchError((Object error) {
          _pendingCountryLoads.remove(country.code);
          throw error;
        });

    _pendingCountryLoads[country.code] = future;
    return future;
  }

  void _onSearchChanged() {
    final query = _searchController.text.trim();
    if (query == _lastSearchText) return;
    _lastSearchText = query;
    _searchDebounce?.cancel();
    _mapDebounce?.cancel();
    if (!_isMapReady) return;

    // Invalida la respuesta anterior incluso mientras espera el debounce.
    _loadToken++;
    _searchDebounce = Timer(const Duration(milliseconds: 450), () {
      _runSearch(query);
    });
  }

  Future<void> _runSearch(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) {
      _loadCountriesForCamera(_mapController.camera, force: true);
      return;
    }

    final country = _findCountry(query);
    if (country != null) {
      _moveToCountry(country);
      await _selectCountry(country, moveMap: false);
      return;
    }

    final token = ++_loadToken;
    setState(() {
      _isSearching = true;
      _isLoadingStations = true;
      _errorMessage = null;
      _selectedCountry = null;
    });

    try {
      final stations = await _repository.searchStations(name: query, limit: 36);
      if (!mounted || token != _loadToken) return;

      final countries = stations
          .map((station) => _findCountryByCode(station.countryCode))
          .whereType<RadioCountry>()
          .fold<List<RadioCountry>>([], (list, country) {
            if (!list.any((item) => item.code == country.code)) {
              list.add(country);
            }
            return list;
          });

      setState(() {
        _stations = stations;
        _markerCountries = countries;
        _visibleCountries = countries;
        _isLoadingStations = false;
      });

      if (countries.isNotEmpty) {
        _moveToCountry(countries.first, zoom: 4.3);
      }
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _errorMessage = LocaleKeys.radio_map_error.tr();
        _isLoadingStations = false;
      });
    }
  }

  Future<void> _selectCountry(
    RadioCountry country, {
    bool moveMap = true,
    bool keepVisibleCountries = false,
  }) async {
    final token = ++_loadToken;
    if (moveMap) _moveToCountry(country);

    setState(() {
      _selectedCountry = country;
      _awayFromWorld = true;
      _isSearching = false;
      _isLoadingStations = true;
      _errorMessage = null;
      if (!keepVisibleCountries) _visibleCountries = [country];
    });

    try {
      final stations = await _stationsForCountry(country);
      if (!mounted || token != _loadToken) return;

      setState(() {
        _stations = stations;
        if (!keepVisibleCountries) {
          _markerCountries = stations.isEmpty ? const [] : [country];
        } else if (stations.isNotEmpty &&
            !_markerCountries.any((marker) => marker.code == country.code)) {
          _markerCountries = [..._markerCountries, country];
        }
        _isLoadingStations = false;
      });
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _errorMessage = LocaleKeys.radio_map_error.tr();
        _isLoadingStations = false;
      });
    }
  }

  void _moveToCountry(RadioCountry country, {double zoom = 5}) {
    _mapController.move(LatLng(country.latitude, country.longitude), zoom);
  }

  void _clearCountrySelection() {
    _searchController.clear();
    _searchDebounce?.cancel();
    _mapDebounce?.cancel();
    unawaited(_loadCountriesForCamera(_mapController.camera, force: true));
  }

  void _resetWorld(double zoom) {
    _searchController.clear();
    _selectedCountry = null;
    setState(() => _awayFromWorld = false);
    _mapController.move(_initialCenter, zoom);
    _loadCountriesForCamera(_mapController.camera, force: true);
  }

  RadioCountry? _findCountry(String query) {
    final normalized = _normalizeCountryQuery(query);
    if (normalized.isEmpty) return null;

    for (final country in _countryCatalog) {
      if (_normalizeCountryQuery(country.code) == normalized ||
          _normalizeCountryQuery(country.name) == normalized) {
        return country;
      }
    }

    for (final country in _countryCatalog) {
      if (_normalizeCountryQuery(country.name).contains(normalized)) {
        return country;
      }
    }

    return findRadioCountry(query);
  }

  RadioCountry? _findCountryByCode(String code) {
    final normalized = code.trim().toUpperCase();
    for (final country in _countryCatalog) {
      if (country.code == normalized) return country;
    }
    return findRadioCountryByCode(code);
  }

  Future<void> _toggleStation(List<RadioStation> stations, int index) async {
    final station = stations[index];
    final liveId = _stationPlaybackId(station);
    if (!station.isPlayable || _loadingStationId == liveId) return;
    if (liveId == _playingStationUuid && _playerState == PlayerState.playing) {
      await flowAudioHandler.pause();
      return;
    }

    if (liveId == _playingStationUuid && _playerState == PlayerState.paused) {
      await flowAudioHandler.play();
      return;
    }

    setState(() => _loadingStationId = liveId);
    _hideStations();
    try {
      await playRadioStation(
        context: context,
        ref: ref,
        station: station,
        queue: stations,
        index: index,
      );
    } finally {
      if (mounted && _loadingStationId == liveId) {
        setState(() => _loadingStationId = null);
      }
    }
  }

  /// Tocar una emisora abre su pantalla; si no era la que sonaba, empieza
  /// a sonar. El boton de reproducir de la fila solo reproduce o pausa.
  void _openStation(List<RadioStation> stations, int index) {
    final station = stations[index];
    if (!station.isPlayable) return;
    if (_stationPlaybackId(station) != _playingStationUuid) {
      unawaited(_toggleStation(stations, index));
    }
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const RadioPlayerPage()));
  }

  RadioStation? _activeStation(List<RadioStation> favoriteStations) {
    final id = _playingStationUuid;
    if (id == null || id.isEmpty) return null;

    for (final station in [
      ..._stations,
      for (final group in _countryStationCache.values) ...group,
      ...favoriteStations,
    ]) {
      if (_stationPlaybackId(station) == id) return station;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final favoriteStations = ref.watch(radioFavoritesControllerProvider);
    final queuedStation = ref.watch(radioQueueControllerProvider).current;
    final favoritesController = ref.read(
      radioFavoritesControllerProvider.notifier,
    );
    final page = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            colors.surfaceContainerLowest.withValues(alpha: 0.14),
            Colors.transparent,
            colors.primary.withValues(alpha: 0.22),
          ],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: LayoutBuilder(
          builder: (context, constraints) {
            final desktop = useFlowDesktopShell(context);
            final sideBySide = constraints.maxWidth >= (desktop ? 650 : 760);
            final panelWidth = (constraints.maxWidth * 0.36).clamp(
              320.0,
              460.0,
            );
            return Stack(
              fit: StackFit.expand,
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: const Alignment(0, 0.08),
                          radius: 1.05,
                          colors: [
                            colors.primary.withValues(
                              alpha: isDark ? 0.08 : 0.12,
                            ),
                            Colors.transparent,
                            colors.secondary.withValues(
                              alpha: isDark ? 0.02 : 0.06,
                            ),
                          ],
                          stops: const [0.0, 0.52, 1.0],
                        ),
                      ),
                    ),
                  ),
                ),
                _buildMap(context, wide: sideBySide),
                Positioned(
                  left: sideBySide ? null : 0,
                  right: sideBySide ? 16 : 0,
                  width: sideBySide ? panelWidth : null,
                  // En escritorio el panel arranca justo bajo el titulo y
                  // aprovecha casi toda la altura disponible.
                  top: sideBySide ? 72 : 0,
                  bottom: sideBySide ? 12 : 0,
                  child: Align(
                    alignment: Alignment.bottomCenter,
                    child: _StationsSheet(
                      stations: _stationsForSheet,
                      visibleCountries: _visibleCountries,
                      selectedCountry: _selectedCountry,
                      title: _sheetTitle,
                      activeStation:
                          queuedStation != null &&
                              _stationPlaybackId(queuedStation) ==
                                  _playingStationUuid
                          ? queuedStation
                          : _activeStation(favoriteStations),
                      favoriteStations: favoriteStations,
                      isLoading: _isLoadingStations,
                      errorMessage: _errorMessage,
                      isSearching: _isSearching,
                      sheetController: sideBySide ? null : _sheetController,
                      collapsed: sideBySide && !_desktopPanelExpanded,
                      onDesktopToggle: () => setState(() {
                        _desktopPanelExpanded = !_desktopPanelExpanded;
                      }),
                      initialChildSize: _sheetInitialChildSize,
                      minChildSize: _sheetMinChildSize,
                      maxChildSize: _sheetMaxChildSize,
                      onRetry: () => _loadCountriesForCamera(
                        _mapController.camera,
                        force: true,
                      ),
                      playingStationUuid: _playingStationUuid,
                      playerState: _playerState,
                      loadingStationId: _loadingStationId,
                      onStationTap: _toggleStation,
                      onStationOpen: _openStation,
                      onFavoriteToggle: (station) async {
                        final added = await favoritesController.toggle(station);
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              added
                                  ? LocaleKeys.radio_favorite_added.tr()
                                  : LocaleKeys.radio_favorite_removed.tr(),
                            ),
                          ),
                        );
                      },
                      onAddToPlaylist: (station) => showAddToRadioPlaylistFlow(
                        context: context,
                        ref: ref,
                        station: station,
                      ),
                      onCountrySelected: _openCountry,
                      onClearCountry: _clearCountrySelection,
                    ),
                  ),
                ),
                if (!sideBySide)
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: 12,
                    child: _StationsDock(
                      sheetController: _sheetController,
                      title: _sheetTitle,
                      country: _selectedCountry,
                      stationCount: _stationsForSheet.length,
                      isLoading: _isLoadingStations,
                      onOpen: () => _showStations(_sheetCountrySize),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
    return KeepScreenOnScope(child: page);
  }

  Widget _buildMap(BuildContext context, {required bool wide}) {
    final theme = Theme.of(context);
    final satellite = watchIssGlobeSatellite(context, ref);
    final largerGlobe = wide || useFlowDesktopShell(context);
    final initialZoom = largerGlobe ? _desktopInitialZoom : _initialZoom;
    final locationZoom = largerGlobe ? _desktopLocationZoom : _locationZoom;
    final resetLabel = LocaleKeys.radio_map_back_world.tr();
    final myCountry = _userCountry;
    final myCountryLabel = myCountry == null
        ? LocaleKeys.radio_map_my_country.tr()
        : '${radioCountryFlag(myCountry.code)} ${myCountry.name}';
    final VoidCallback? resetWorld = _isMapReady
        ? () => _resetWorld(initialZoom)
        : null;

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 12, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  LocaleKeys.radio_map_explorer.tr(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (!kIsWeb)
                wide
                    ? TextButton.icon(
                        onPressed: _isResolvingLocation
                            ? null
                            : _goToMyLocation,
                        icon: const Icon(
                          Icons.my_location_rounded,
                          color: _userLocationColor,
                        ),
                        label: Text(myCountryLabel),
                      )
                    : IconButton(
                        onPressed: _isResolvingLocation
                            ? null
                            : _goToMyLocation,
                        icon: const Icon(
                          Icons.my_location_rounded,
                          color: _userLocationColor,
                        ),
                        tooltip: myCountryLabel,
                      ),
              // Conserva su hueco para que el titulo no salte al aparecer.
              IgnorePointer(
                ignoring: !_awayFromWorld,
                child: AnimatedOpacity(
                  opacity: _awayFromWorld ? 1 : 0,
                  duration: const Duration(milliseconds: 200),
                  child: wide
                      ? TextButton.icon(
                          onPressed: resetWorld,
                          icon: const Icon(Icons.public_rounded),
                          label: Text(resetLabel),
                        )
                      : IconButton(
                          onPressed: resetWorld,
                          icon: const Icon(Icons.public_rounded),
                          tooltip: resetLabel,
                        ),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = math
                  .min(constraints.maxWidth - 24, constraints.maxHeight - 16)
                  .clamp(0.0, largerGlobe ? 720.0 : 620.0);

              return Center(
                child: SizedBox.square(
                  dimension: size,
                  // Las particulas de la esfera se convierten en el planeta.
                  child: PlanetMorphAnchor(
                    delay: ref.read(particleSphereEnabledProvider)
                        ? const Duration(milliseconds: 650)
                        : Duration.zero,
                    child: Stack(
                      children: [
                        // El mapa no se ve: es la camara que decide que
                        // paises cargar.
                        Positioned.fill(
                          child: Offstage(
                            child: _GlobeMap(
                              mapController: _mapController,
                              markers: const [],
                              onCountrySelected: _openCountry,
                              initialZoom: initialZoom,
                              onMapReady: () => _onMapReady(locationZoom),
                              onPositionChanged: _onPositionChanged,
                            ),
                          ),
                        ),
                        Positioned.fill(
                          child: ParticleGlobe(
                            countries: _globeCountries,
                            currentCountry: _selectedCountry,
                            focus: _globeFocus,
                            onCountrySelected: _openCountry,
                            onViewChanged: _onGlobeMoved,
                            userLocation: _userLocation,
                            satellite: satellite,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Esconde la lista de emisoras (en movil la baja hasta su cabecera).
  void _hideStations() {
    if (_desktopPanelExpanded) setState(() => _desktopPanelExpanded = false);
    if (_sheetController.isAttached &&
        _sheetController.size > _sheetMinChildSize) {
      unawaited(
        _sheetController.animateTo(
          _sheetMinChildSize,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        ),
      );
    }
  }

  /// Abre la lista de emisoras en movil hasta [size] si estaba mas baja.
  void _showStations(double size) {
    if (!_sheetController.isAttached || _sheetController.size >= size) return;
    unawaited(
      _sheetController.animateTo(
        size,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      ),
    );
  }

  void _openCountry(RadioCountry country) {
    _mapDebounce?.cancel();
    setState(() => _desktopPanelExpanded = true);
    _showStations(_sheetCountrySize);
    unawaited(
      _selectCountry(country, moveMap: false, keepVisibleCountries: true),
    );
  }

  List<RadioStation> get _stationsForSheet {
    final selected = _selectedCountry;
    if (selected == null) return _stations;
    return _countryStationCache[selected.code] ?? _stations;
  }

  /// Banderas del planeta: los paises conocidos y los que ya tienen
  /// emisoras cargadas.
  List<RadioCountry> get _globeCountries => {
    for (final country in [...radioCountries, ..._markerCountries])
      country.code: country,
  }.values.toList(growable: false);

  /// Al soltar el planeta, la camara oculta se mueve alli y carga los paises
  /// de alrededor.
  void _onGlobeMoved(GlobePoint view) {
    if (!_isMapReady) return;
    if (!_awayFromWorld) setState(() => _awayFromWorld = true);
    _mapController.move(
      LatLng(view.latitude.clamp(-80.0, 80.0), view.longitude),
      _mapController.camera.zoom,
    );
  }

  String get _sheetTitle {
    final selected = _selectedCountry;
    return selected?.name ?? LocaleKeys.radio_map_available.tr();
  }
}

/// La lista de emisoras cerrada: una capsula flotante con el pais y cuantas
/// emisoras tiene. Tocarla o deslizarla hacia arriba abre la lista.
class _StationsDock extends StatelessWidget {
  const _StationsDock({
    required this.sheetController,
    required this.title,
    required this.country,
    required this.stationCount,
    required this.isLoading,
    required this.onOpen,
  });

  final DraggableScrollableController sheetController;
  final String title;
  final RadioCountry? country;
  final int stationCount;
  final bool isLoading;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final subtitle = isLoading
        ? LocaleKeys.radio_map_loading.tr()
        : LocaleKeys.stations_count.tr(args: ['$stationCount']);
    final flag = country == null ? null : radioCountryFlag(country!.code);

    final dock = Material(
      color: colors.surfaceContainerHigh.withValues(alpha: 0.94),
      shape: StadiumBorder(side: BorderSide(color: colors.outlineVariant)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpen,
        child: GestureDetector(
          onVerticalDragEnd: (details) {
            if ((details.primaryVelocity ?? 0) < -120) onOpen();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: colors.primary.withValues(alpha: 0.16),
                  child: flag == null
                      ? Icon(Icons.public_rounded, color: colors.primary)
                      : Text(flag, style: const TextStyle(fontSize: 22)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: onOpen,
                  icon: const Icon(Icons.keyboard_arrow_up_rounded),
                  label: Text(LocaleKeys.radio_map_show_stations.tr()),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    // Se aparta mientras la lista esta abierta.
    return ListenableBuilder(
      listenable: sheetController,
      builder: (context, child) {
        final size = sheetController.isAttached ? sheetController.size : 0.0;
        final hidden = size > 0.02;
        return IgnorePointer(
          ignoring: hidden,
          child: AnimatedSlide(
            offset: hidden ? const Offset(0, 0.6) : Offset.zero,
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: AnimatedOpacity(
              opacity: hidden ? 0 : 1,
              duration: const Duration(milliseconds: 180),
              child: child,
            ),
          ),
        );
      },
      child: dock,
    );
  }
}

class _GlobeMap extends StatefulWidget {
  const _GlobeMap({
    required this.mapController,
    required this.markers,
    required this.onCountrySelected,
    required this.initialZoom,
    required this.onMapReady,
    required this.onPositionChanged,
  });

  final MapController mapController;
  final List<RadioCountryPin> markers;
  final ValueChanged<RadioCountry> onCountrySelected;
  final double initialZoom;
  final VoidCallback onMapReady;
  final void Function(MapCamera camera, bool hasGesture) onPositionChanged;

  @override
  State<_GlobeMap> createState() => _GlobeMapState();
}

/// Dibuja los paises con el mapa de Natural Earth incluido en la app, sin
/// depender de un proveedor de teselas en linea.
class _GlobeMapState extends State<_GlobeMap> {
  late final Future<List<_WorldPolygon>> _worldPolygons = _loadWorldPolygons();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final mapBackground = isDark
        ? const Color(0xFF071A1B)
        : const Color(0xFFEAF7F8);
    final landColor = isDark
        ? const Color(0xFF164B4D)
        : const Color(0xFFB5E1DE);
    final borderColor = colors.primary.withValues(alpha: isDark ? 0.38 : 0.5);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: colors.primary.withValues(alpha: isDark ? 0.28 : 0.2),
                  blurRadius: isDark ? 44 : 52,
                  spreadRadius: isDark ? 3 : 8,
                ),
                BoxShadow(
                  color: isDark
                      ? Colors.black.withValues(alpha: 0.75)
                      : colors.primary.withValues(alpha: 0.12),
                  blurRadius: isDark ? 34 : 42,
                  offset: const Offset(0, 18),
                ),
              ],
            ),
            child: ClipOval(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: RadialGradient(
                        center: const Alignment(-0.28, -0.24),
                        radius: 1.04,
                        colors: isDark
                            ? const [Color(0xFF0A1B1D), Color(0xFF041012)]
                            : const [Color(0xFFF8FEFF), Color(0xFFD9EFF1)],
                      ),
                    ),
                  ),
                  FlutterMap(
                    mapController: widget.mapController,
                    options: MapOptions(
                      initialCenter: _RadioMapExplorerPageState._initialCenter,
                      initialZoom: widget.initialZoom,
                      minZoom: 2,
                      maxZoom: 12,
                      backgroundColor: mapBackground,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      onMapReady: widget.onMapReady,
                      onPositionChanged: widget.onPositionChanged,
                    ),
                    children: [
                      FutureBuilder<List<_WorldPolygon>>(
                        future: _worldPolygons,
                        builder: (context, snapshot) {
                          final worldPolygons = snapshot.data;
                          if (worldPolygons == null) {
                            return const SizedBox.shrink();
                          }

                          return PolygonLayer<Object>(
                            polygonLabels: false,
                            drawInSingleWorld: true,
                            polygons: worldPolygons
                                .map(
                                  (polygon) => Polygon<Object>(
                                    points: polygon.points,
                                    holePointsList: polygon.holes.isEmpty
                                        ? null
                                        : polygon.holes,
                                    color: landColor,
                                    borderColor: borderColor,
                                    borderStrokeWidth: 0.55,
                                  ),
                                )
                                .toList(growable: false),
                          );
                        },
                      ),
                      RadioCountryMarkerLayer(
                        pins: widget.markers,
                        onSelected: widget.onCountrySelected,
                      ),
                    ],
                  ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 20,
                    child: IgnorePointer(
                      child: Center(
                        child: Text(
                          'Natural Earth',
                          style: TextStyle(
                            color: Colors.white70,
                            fontSize: 9,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ),
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: RadialGradient(
                          center: const Alignment(-0.35, -0.38),
                          radius: 0.88,
                          colors: isDark
                              ? [
                                  Colors.transparent,
                                  colors.primary.withValues(alpha: 0.03),
                                  Colors.black.withValues(alpha: 0.64),
                                ]
                              : [
                                  Colors.white.withValues(alpha: 0.05),
                                  colors.primary.withValues(alpha: 0.07),
                                  colors.primary.withValues(alpha: 0.16),
                                ],
                          stops: const [0.0, 0.58, 1.0],
                        ),
                      ),
                    ),
                  ),
                  if (!isDark)
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            center: const Alignment(-0.2, -0.2),
                            radius: 0.95,
                            colors: [
                              Colors.transparent,
                              colors.secondary.withValues(alpha: 0.03),
                              colors.primary.withValues(alpha: 0.12),
                            ],
                            stops: const [0.0, 0.68, 1.0],
                          ),
                        ),
                      ),
                    ),
                  IgnorePointer(
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: colors.primary.withValues(alpha: 0.42),
                          width: 1.3,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 14,
              child: CircularProgressIndicator.adaptive(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(colors.primary),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(color: colors.onSurface),
            ),
          ],
        ),
      ),
    );
  }
}

enum _QuickStationFilter {
  nearby,
  pop,
  salsa,
  reggaeton,
  news,
  sports,
  top,
  favorites,
}

enum _RegionFilter {
  centralAmerica,
  caribbean,
  southAmerica,
  northAmerica,
  europe,
}

const _quickStationFilterLabels = {
  _QuickStationFilter.nearby: 'Cerca de mí',
  _QuickStationFilter.pop: 'Pop',
  _QuickStationFilter.salsa: 'Salsa',
  _QuickStationFilter.reggaeton: 'Reggaetón',
  _QuickStationFilter.news: 'Noticias',
  _QuickStationFilter.sports: 'Deportes',
  _QuickStationFilter.top: 'Top 50',
  _QuickStationFilter.favorites: 'Favoritas',
};

const _quickStationFilterIcons = {
  _QuickStationFilter.nearby: Icons.near_me_rounded,
  _QuickStationFilter.pop: Icons.graphic_eq_rounded,
  _QuickStationFilter.salsa: Icons.music_note_rounded,
  _QuickStationFilter.reggaeton: Icons.headphones_rounded,
  _QuickStationFilter.news: Icons.newspaper_rounded,
  _QuickStationFilter.sports: Icons.sports_soccer_rounded,
  _QuickStationFilter.top: Icons.trending_up_rounded,
  _QuickStationFilter.favorites: Icons.favorite_rounded,
};

const _regionFilterLabels = {
  _RegionFilter.centralAmerica: 'Centroamérica',
  _RegionFilter.caribbean: 'Caribe',
  _RegionFilter.southAmerica: 'Sudamérica',
  _RegionFilter.northAmerica: 'Norteamérica',
  _RegionFilter.europe: 'Europa',
};

const _regionCountryCodes = {
  _RegionFilter.centralAmerica: {'BZ', 'CR', 'SV', 'GT', 'HN', 'NI', 'PA'},
  _RegionFilter.caribbean: {
    'AG',
    'AI',
    'AW',
    'BB',
    'BL',
    'BQ',
    'BS',
    'CU',
    'CW',
    'DM',
    'DO',
    'GD',
    'GP',
    'HT',
    'JM',
    'KN',
    'KY',
    'LC',
    'MF',
    'MQ',
    'MS',
    'PR',
    'SX',
    'TC',
    'TT',
    'VC',
    'VG',
    'VI',
  },
  _RegionFilter.southAmerica: {
    'AR',
    'BO',
    'BR',
    'CL',
    'CO',
    'EC',
    'FK',
    'GF',
    'GY',
    'PE',
    'PY',
    'SR',
    'UY',
    'VE',
  },
  _RegionFilter.northAmerica: {'BM', 'CA', 'GL', 'MX', 'PM', 'US'},
  _RegionFilter.europe: {
    'AD',
    'AL',
    'AT',
    'BA',
    'BE',
    'BG',
    'BY',
    'CH',
    'CY',
    'CZ',
    'DE',
    'DK',
    'EE',
    'ES',
    'FI',
    'FO',
    'FR',
    'GB',
    'GG',
    'GI',
    'GR',
    'HR',
    'HU',
    'IE',
    'IM',
    'IS',
    'IT',
    'JE',
    'LI',
    'LT',
    'LU',
    'LV',
    'MC',
    'MD',
    'ME',
    'MK',
    'MT',
    'NL',
    'NO',
    'PL',
    'PT',
    'RO',
    'RS',
    'SE',
    'SI',
    'SK',
    'SM',
    'UA',
    'VA',
  },
};

class _StationsSheet extends StatefulWidget {
  const _StationsSheet({
    required this.stations,
    required this.visibleCountries,
    required this.selectedCountry,
    required this.title,
    required this.activeStation,
    required this.favoriteStations,
    required this.isLoading,
    required this.errorMessage,
    required this.isSearching,
    required this.sheetController,
    required this.collapsed,
    required this.onDesktopToggle,
    required this.initialChildSize,
    required this.minChildSize,
    required this.maxChildSize,
    required this.onRetry,
    required this.playingStationUuid,
    required this.playerState,
    required this.loadingStationId,
    required this.onStationTap,
    required this.onStationOpen,
    required this.onFavoriteToggle,
    required this.onAddToPlaylist,
    required this.onCountrySelected,
    required this.onClearCountry,
  });

  final List<RadioStation> stations;
  final List<RadioCountry> visibleCountries;
  final RadioCountry? selectedCountry;
  final String title;
  final RadioStation? activeStation;
  final List<RadioStation> favoriteStations;
  final bool isLoading;
  final String? errorMessage;
  final bool isSearching;
  final DraggableScrollableController? sheetController;
  final bool collapsed;
  final VoidCallback onDesktopToggle;
  final double initialChildSize;
  final double minChildSize;
  final double maxChildSize;
  final VoidCallback onRetry;
  final String? playingStationUuid;
  final PlayerState playerState;
  final String? loadingStationId;
  final void Function(List<RadioStation> stations, int index) onStationTap;

  /// Abre la pantalla de la emisora (y la pone a sonar si hace falta).
  final void Function(List<RadioStation> stations, int index) onStationOpen;
  final ValueChanged<RadioStation> onFavoriteToggle;
  final ValueChanged<RadioStation> onAddToPlaylist;
  final ValueChanged<RadioCountry> onCountrySelected;
  final VoidCallback onClearCountry;

  @override
  State<_StationsSheet> createState() => _StationsSheetState();
}

class _StationsSheetState extends State<_StationsSheet> {
  _QuickStationFilter? _quickFilter;
  _RegionFilter? _regionFilter;

  final _desktopScroll = ScrollController();
  ScrollController? _panelScroll;
  bool _showFilters = false;
  bool _showDiscovery = false;

  @override
  void didUpdateWidget(covariant _StationsSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedCountry?.code == widget.selectedCountry?.code) return;

    _quickFilter = null;
    _regionFilter = null;
    _showFilters = false;
    _showDiscovery = false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final scroll = _panelScroll;
      if (mounted && scroll != null && scroll.hasClients) scroll.jumpTo(0);
    });
  }

  @override
  void dispose() {
    _desktopScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.sheetController;
    if (controller == null) {
      if (widget.collapsed) return _buildCollapsedPanel(context);
      return _buildPanel(context, _desktopScroll);
    }

    return DraggableScrollableSheet(
      controller: controller,
      initialChildSize: widget.initialChildSize,
      minChildSize: widget.minChildSize,
      maxChildSize: widget.maxChildSize,
      expand: false,
      snap: true,
      // Un punto intermedio entre escondida y abierta del todo.
      snapSizes: [(widget.minChildSize + widget.maxChildSize) / 2],
      builder: _buildPanel,
    );
  }

  Widget _buildCollapsedPanel(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final count = _filteredStations.length;

    return Material(
      color: colors.surface.withValues(alpha: 0.78),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: widget.onDesktopToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const Icon(Icons.radio_rounded),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
              ),
              if (!widget.isLoading && widget.errorMessage == null)
                Text(LocaleKeys.stations_count.tr(args: ['$count'])),
              const SizedBox(width: 8),
              const Icon(Icons.keyboard_arrow_up_rounded),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPanel(BuildContext context, ScrollController scrollController) {
    _panelScroll = scrollController;
    final colors = Theme.of(context).colorScheme;
    final stations = _filteredStations;
    final mobile = widget.sheetController != null;

    return SizedBox(
      width: double.infinity,
      child: Material(
        color: colors.surface.withValues(alpha: mobile ? 0.88 : 0.72),
        shape: RoundedRectangleBorder(
          borderRadius: mobile
              ? const BorderRadius.vertical(top: Radius.circular(22))
              : BorderRadius.circular(22),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: CustomScrollView(
          controller: scrollController,
          slivers: [
            PinnedHeaderSliver(
              child: ColoredBox(
                color: colors.surface.withValues(alpha: 0.90),
                child: _buildPanelTitle(context, stations.length),
              ),
            ),
            SliverToBoxAdapter(child: _buildPanelHeader(context)),
            if (widget.errorMessage case final message?)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _MapMessage(
                  icon: Icons.wifi_off_rounded,
                  message: message,
                  actionLabel: LocaleKeys.radio_map_retry.tr(),
                  onAction: widget.onRetry,
                ),
              )
            else if (!widget.isLoading && stations.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: _MapMessage(
                  icon: Icons.radio_rounded,
                  message: widget.isSearching || _hasFilters
                      ? LocaleKeys.no_radio_results.tr()
                      : LocaleKeys.radio_map_empty.tr(),
                ),
              )
            else if (!widget.isLoading)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
                sliver: SliverList.separated(
                  itemCount: stations.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      _buildStation(stations, index),
                ),
              ),
          ],
        ),
      ),
    );
  }

  bool get _hasFilters => _quickFilter != null || _regionFilter != null;

  Widget _buildPanelTitle(BuildContext context, int count) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final sheetController = widget.sheetController;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (sheetController != null)
            Center(
              child: Container(
                width: 32,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.outlineVariant,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (!widget.isLoading && widget.errorMessage == null)
                        Text(
                          LocaleKeys.stations_count.tr(args: ['$count']),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (sheetController == null)
                IconButton(
                  onPressed: widget.onDesktopToggle,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  tooltip: LocaleKeys.radio_map_collapse_stations.tr(),
                )
              else
                ListenableBuilder(
                  listenable: sheetController,
                  builder: (context, _) {
                    final isExpanded =
                        sheetController.isAttached &&
                        sheetController.size > widget.initialChildSize + 0.04;
                    return IconButton(
                      tooltip:
                          (isExpanded
                                  ? LocaleKeys.radio_map_collapse_stations
                                  : LocaleKeys.radio_map_expand_stations)
                              .tr(),
                      icon: Icon(
                        isExpanded
                            ? Icons.keyboard_arrow_down_rounded
                            : Icons.keyboard_arrow_up_rounded,
                      ),
                      onPressed: () {
                        if (!sheetController.isAttached) return;
                        unawaited(
                          sheetController.animateTo(
                            isExpanded
                                ? widget.minChildSize
                                : widget.maxChildSize,
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOutCubic,
                          ),
                        );
                      },
                    );
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildPanelHeader(BuildContext context) {
    final active = widget.activeStation;
    final showDiscoveryAction =
        !widget.isLoading &&
        widget.errorMessage == null &&
        widget.stations.isNotEmpty &&
        !_hasFilters &&
        !widget.isSearching;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Una sola fila: con la lista cerrada, una segunda linea quedaba
          // cortada por la barra de pestañas.
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              spacing: 8,
              children: [
                if (widget.visibleCountries.isNotEmpty) _buildCountryMenu(),
                FilterChip(
                  avatar: const Icon(Icons.tune_rounded, size: 16),
                  label: Text(LocaleKeys.radio_map_filters.tr()),
                  selected: _showFilters || _hasFilters,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    _showFilters = !_showFilters;
                    _showDiscovery = false;
                  }),
                ),
                if (showDiscoveryAction)
                  FilterChip(
                    label: Text(LocaleKeys.explore_genres.tr()),
                    selected: _showDiscovery,
                    showCheckmark: false,
                    onSelected: (value) => setState(() {
                      _showDiscovery = value;
                      _showFilters = false;
                    }),
                  ),
              ],
            ),
          ),
          if (widget.selectedCountry case final country?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: CountryHeadlines(country: country.code),
            ),
          if (_showFilters) ...[
            _QuickFiltersBar(
              selectedFilter: _quickFilter,
              onSelected: (filter) => setState(() {
                _quickFilter = _quickFilter == filter ? null : filter;
              }),
            ),
            const SizedBox(height: 8),
            _RegionFiltersBar(
              selectedFilter: _regionFilter,
              onSelected: (filter) => setState(() {
                _regionFilter = _regionFilter == filter ? null : filter;
              }),
            ),
          ],
          if (_showDiscovery && showDiscoveryAction)
            _DiscoverySections(
              stations: widget.stations,
              favoriteStations: widget.favoriteStations,
              onStationTap: widget.onStationOpen,
            ),
          if (active != null) ...[
            const SizedBox(height: 8),
            _NowPlayingStationCard(
              station: active,
              isPlaying: widget.playerState == PlayerState.playing,
              isLoading: widget.loadingStationId == _stationPlaybackId(active),
              onTap: () => _onActive(active, widget.onStationTap),
              onOpen: () => _onActive(active, widget.onStationOpen),
            ),
          ],
          if (widget.isLoading) ...[
            const SizedBox(height: 8),
            _StatusChip(label: LocaleKeys.radio_map_loading.tr()),
          ],
        ],
      ),
    );
  }

  Widget _buildCountryMenu() {
    final label = LocaleKeys.radio_map_choose_country.tr();
    final countries = widget.visibleCountries;
    final colors = Theme.of(context).colorScheme;
    return PopupMenuButton<String>(
      tooltip: label,
      color: colors.surfaceBright,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      position: PopupMenuPosition.under,
      onSelected: (code) {
        if (code.isEmpty) {
          widget.onClearCountry();
          return;
        }
        widget.onCountrySelected(
          countries.firstWhere((country) => country.code == code),
        );
      },
      itemBuilder: (context) => [
        if (widget.selectedCountry != null)
          PopupMenuItem(
            value: '',
            child: Text(LocaleKeys.radio_map_all_countries.tr()),
          ),
        for (final country in countries)
          PopupMenuItem(
            value: country.code,
            child: RadioCountryMenuLabel(
              country: country,
              selected: country.code == widget.selectedCountry?.code,
            ),
          ),
      ],
      child: Chip(
        avatar: const Icon(Icons.public_rounded, size: 16),
        label: Text(label),
      ),
    );
  }

  void _onActive(
    RadioStation active,
    void Function(List<RadioStation> stations, int index) action,
  ) {
    final queue = _filteredStations;
    final index = queue.indexOf(active);
    if (index >= 0) {
      action(queue, index);
    } else {
      action([active], 0);
    }
  }

  Widget _buildStation(List<RadioStation> stations, int index) {
    final station = stations[index];
    final id = _stationPlaybackId(station);
    final isActive = id == widget.playingStationUuid;
    return _MapStationTile(
      station: station,
      isActive: isActive,
      isPlaying: isActive && widget.playerState == PlayerState.playing,
      isLoading: id == widget.loadingStationId,
      isFavorite: _isFavorite(station),
      onTap: () => widget.onStationTap(stations, index),
      onOpen: () => widget.onStationOpen(stations, index),
      onFavoriteToggle: () => widget.onFavoriteToggle(station),
      onAddToPlaylist: () => widget.onAddToPlaylist(station),
    );
  }

  List<RadioStation> get _filteredStations {
    var stations = widget.stations;

    final regionFilter = _regionFilter;
    if (regionFilter != null) {
      final codes = _regionCountryCodes[regionFilter] ?? const <String>{};
      stations = stations
          .where((station) => codes.contains(station.countryCode))
          .toList(growable: false);
    }

    final quickFilter = _quickFilter;
    if (quickFilter == null) return stations;

    switch (quickFilter) {
      case _QuickStationFilter.nearby:
        final codes = <String>{
          if (widget.selectedCountry != null) widget.selectedCountry!.code,
          for (final country in widget.visibleCountries) country.code,
        };
        if (codes.isEmpty) return stations;
        return stations
            .where((station) => codes.contains(station.countryCode))
            .toList(growable: false);
      case _QuickStationFilter.pop:
        return _stationsWithTag(stations, const ['pop']);
      case _QuickStationFilter.salsa:
        return _stationsWithTag(stations, const ['salsa']);
      case _QuickStationFilter.reggaeton:
        return _stationsWithTag(stations, const ['reggaeton', 'reggaet']);
      case _QuickStationFilter.news:
        return _stationsWithTag(stations, const ['news', 'noticias', 'talk']);
      case _QuickStationFilter.sports:
        return _stationsWithTag(stations, const ['sport', 'deportes']);
      case _QuickStationFilter.top:
        return _topStations(stations, limit: 50);
      case _QuickStationFilter.favorites:
        final favoriteIds = widget.favoriteStations
            .map((station) => station.stationUuid)
            .where((id) => id.isNotEmpty)
            .toSet();
        return stations
            .where((station) => favoriteIds.contains(station.stationUuid))
            .toList(growable: false);
    }
  }

  bool _isFavorite(RadioStation station) {
    return widget.favoriteStations.any(
      (favorite) => favorite.stationUuid == station.stationUuid,
    );
  }
}

List<RadioStation> _stationsWithTag(
  List<RadioStation> stations,
  List<String> needles,
) {
  return stations
      .where((station) {
        final tags = _normalizeCountryQuery(station.tags);
        final name = _normalizeCountryQuery(station.name);
        return needles.any(
          (needle) => tags.contains(needle) || name.contains(needle),
        );
      })
      .toList(growable: false);
}

List<RadioStation> _topStations(List<RadioStation> stations, {int limit = 8}) {
  final sorted = [...stations]
    ..sort((a, b) {
      final byClicks = b.clickCount.compareTo(a.clickCount);
      if (byClicks != 0) return byClicks;
      return b.votes.compareTo(a.votes);
    });
  return sorted.take(limit).toList(growable: false);
}

List<RadioStation> _qualityStations(List<RadioStation> stations) {
  final sorted = [...stations]
    ..sort((a, b) {
      final byBitrate = b.bitrate.compareTo(a.bitrate);
      if (byBitrate != 0) return byBitrate;
      return b.clickCount.compareTo(a.clickCount);
    });
  return sorted.take(8).toList(growable: false);
}

List<RadioStation> _discoveryStations(List<RadioStation> stations) {
  final sorted = [...stations.where((station) => station.clickCount > 0)]
    ..sort((a, b) {
      final byClicks = a.clickCount.compareTo(b.clickCount);
      if (byClicks != 0) return byClicks;
      return b.votes.compareTo(a.votes);
    });
  return sorted.take(8).toList(growable: false);
}

List<RadioStation> _recommendedStations(List<RadioStation> stations) {
  final sorted = [...stations]
    ..sort((a, b) {
      final aScore = (a.votes * 3) + a.clickCount + (a.bitrate ~/ 16);
      final bScore = (b.votes * 3) + b.clickCount + (b.bitrate ~/ 16);
      return bScore.compareTo(aScore);
    });
  return sorted.take(8).toList(growable: false);
}

String _stationDetails(RadioStation station, {bool includeTags = true}) {
  final origin = station.country.isNotEmpty
      ? station.country
      : station.countryCode;
  final primaryTag = station.tags
      .split(',')
      .map((tag) => tag.trim())
      .where((tag) => tag.isNotEmpty)
      .take(1)
      .join();
  return [
    if (origin.isNotEmpty) origin,
    if (includeTags && primaryTag.isNotEmpty) primaryTag,
    if (station.codec.isNotEmpty) station.codec,
    if (station.bitrate > 0) '${station.bitrate} kbps',
  ].join(' · ');
}

class _QuickFiltersBar extends StatelessWidget {
  const _QuickFiltersBar({
    required this.selectedFilter,
    required this.onSelected,
  });

  final _QuickStationFilter? selectedFilter;
  final ValueChanged<_QuickStationFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.only(bottom: FlowDesktopTheme.horizontalScrollGap),
      child: Row(
        children: _QuickStationFilter.values
            .map((filter) {
              final selected = selectedFilter == filter;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  selected: selected,
                  showCheckmark: false,
                  avatar: Icon(
                    _quickStationFilterIcons[filter],
                    size: 18,
                    color: selected ? colors.onPrimary : colors.primary,
                  ),
                  label: Text(_quickStationFilterLabels[filter] ?? ''),
                  labelStyle: theme.textTheme.labelLarge?.copyWith(
                    color: selected ? colors.onPrimary : colors.onSurface,
                    fontWeight: FontWeight.w800,
                  ),
                  side: BorderSide(
                    color: selected ? colors.primary : colors.outlineVariant,
                  ),
                  backgroundColor: colors.surfaceContainerLowest.withValues(
                    alpha: 0.96,
                  ),
                  selectedColor: colors.primary,
                  onSelected: (_) => onSelected(filter),
                ),
              );
            })
            .toList(growable: false),
      ),
    );
  }
}

class _RegionFiltersBar extends StatelessWidget {
  const _RegionFiltersBar({
    required this.selectedFilter,
    required this.onSelected,
  });

  final _RegionFilter? selectedFilter;
  final ValueChanged<_RegionFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Explorar por región',
          style: theme.textTheme.labelLarge?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 8),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: EdgeInsets.only(
            bottom: FlowDesktopTheme.horizontalScrollGap,
          ),
          child: Row(
            children: _RegionFilter.values
                .map((filter) {
                  final selected = selectedFilter == filter;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: selected,
                      showCheckmark: false,
                      avatar: Icon(
                        Icons.public_rounded,
                        size: 17,
                        color: selected ? colors.onSecondary : colors.secondary,
                      ),
                      label: Text(_regionFilterLabels[filter] ?? ''),
                      labelStyle: theme.textTheme.labelMedium?.copyWith(
                        color: selected ? colors.onSecondary : colors.onSurface,
                        fontWeight: FontWeight.w800,
                      ),
                      side: BorderSide(
                        color: selected
                            ? colors.secondary
                            : colors.outlineVariant,
                      ),
                      backgroundColor: colors.surfaceContainerLowest.withValues(
                        alpha: 0.96,
                      ),
                      selectedColor: colors.secondary,
                      onSelected: (_) => onSelected(filter),
                    ),
                  );
                })
                .toList(growable: false),
          ),
        ),
      ],
    );
  }
}

class _NowPlayingStationCard extends StatelessWidget {
  const _NowPlayingStationCard({
    required this.station,
    required this.isPlaying,
    required this.isLoading,
    required this.onTap,
    required this.onOpen,
  });

  final RadioStation station;
  final bool isPlaying;
  final bool isLoading;

  /// Boton de reproducir o pausar.
  final VoidCallback onTap;

  /// Toque en la tarjeta: abre la pantalla de la emisora.
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Material(
      color: colors.primaryContainer.withValues(alpha: 0.52),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox.square(
                  dimension: 54,
                  child: station.artworkUrl.isEmpty
                      ? _RadioArtwork(colors: colors)
                      : Image.network(
                          station.artworkUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              _RadioArtwork(colors: colors),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Sonando ahora',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.primary,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      station.name.isEmpty
                          ? LocaleKeys.radio.tr()
                          : station.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _stationDetails(station),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              IconButton.filled(
                onPressed: onTap,
                icon: isLoading
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DiscoverySections extends StatelessWidget {
  const _DiscoverySections({
    required this.stations,
    required this.favoriteStations,
    required this.onStationTap,
  });

  final List<RadioStation> stations;
  final List<RadioStation> favoriteStations;
  final void Function(List<RadioStation> stations, int index) onStationTap;

  @override
  Widget build(BuildContext context) {
    final sections = [
      ('Más escuchadas', _topStations(stations)),
      ('Nuevas emisoras', _discoveryStations(stations)),
      ('Mejor calidad', _qualityStations(stations)),
      ('Recomendadas para ti', _recommendedStations(stations)),
      if (favoriteStations.isNotEmpty)
        ('Tus favoritas', favoriteStations.take(8).toList()),
    ].where((section) => section.$2.isNotEmpty).toList(growable: false);

    if (sections.isEmpty) return const SizedBox.shrink();

    return Column(
      children: [
        for (var i = 0; i < sections.length; i++) ...[
          if (i > 0) const SizedBox(height: 14),
          _DiscoveryStationRail(
            title: sections[i].$1,
            stations: sections[i].$2,
            onStationTap: onStationTap,
          ),
        ],
      ],
    );
  }
}

class _DiscoveryStationRail extends StatelessWidget {
  const _DiscoveryStationRail({
    required this.title,
    required this.stations,
    required this.onStationTap,
  });

  final String title;
  final List<RadioStation> stations;
  final void Function(List<RadioStation> stations, int index) onStationTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
            Text(
              '${stations.length}',
              style: theme.textTheme.labelMedium?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w900,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 128 + FlowDesktopTheme.horizontalScrollGap,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.only(
              bottom: FlowDesktopTheme.horizontalScrollGap,
            ),
            itemCount: stations.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final station = stations[index];
              return _DiscoveryStationCard(
                station: station,
                onTap: () => onStationTap(stations, index),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DiscoveryStationCard extends StatelessWidget {
  const _DiscoveryStationCard({required this.station, required this.onTap});

  final RadioStation station;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return SizedBox(
      width: 182,
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox.square(
                        dimension: 42,
                        child: station.artworkUrl.isEmpty
                            ? _RadioArtwork(colors: colors)
                            : Image.network(
                                station.artworkUrl,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) =>
                                    _RadioArtwork(colors: colors),
                              ),
                      ),
                    ),
                    const Spacer(),
                    Icon(Icons.play_circle_fill_rounded, color: colors.primary),
                  ],
                ),
                const Spacer(),
                Text(
                  station.name.isEmpty ? LocaleKeys.radio.tr() : station.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w900,
                    height: 1.05,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _stationDetails(station),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MapStationTile extends StatelessWidget {
  const _MapStationTile({
    required this.station,
    required this.isActive,
    required this.isPlaying,
    required this.isLoading,
    required this.isFavorite,
    required this.onTap,
    required this.onOpen,
    required this.onFavoriteToggle,
    required this.onAddToPlaylist,
  });

  final RadioStation station;
  final bool isActive;
  final bool isPlaying;
  final bool isLoading;
  final bool isFavorite;

  /// Boton de reproducir o pausar.
  final VoidCallback onTap;

  /// Toque en la fila: abre la pantalla de la emisora.
  final VoidCallback onOpen;
  final VoidCallback onFavoriteToggle;
  final VoidCallback onAddToPlaylist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final extras = theme.extension<FlowThemeExtras>();
    final details = _stationDetails(station);

    return Material(
      color: colors.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onOpen,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: isActive
                  ? colors.primary
                  : extras?.subtleStroke ?? colors.outlineVariant,
            ),
          ),
          padding: const EdgeInsets.fromLTRB(10, 10, 4, 10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox.square(
                  dimension: 42,
                  child: station.artworkUrl.isEmpty
                      ? _RadioArtwork(colors: colors)
                      : Image.network(
                          station.artworkUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) =>
                              _RadioArtwork(colors: colors),
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      station.name.isEmpty
                          ? LocaleKeys.radio.tr()
                          : station.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Text(radioCountryFlag(station.countryCode)),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                              height: 1.1,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (isPlaying ||
                        station.votes > 0 ||
                        station.clickCount > 0) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          if (isPlaying)
                            _TinyMetaChip(
                              icon: Icons.podcasts_rounded,
                              label: LocaleKeys.playing.tr(),
                            )
                          else ...[
                            if (station.votes > 0)
                              _TinyMetaChip(
                                icon: Icons.thumb_up_alt_rounded,
                                label: '${station.votes}',
                              ),
                            if (station.votes > 0 && station.clickCount > 0)
                              const SizedBox(width: 4),
                            if (station.clickCount > 0)
                              _TinyMetaChip(
                                icon: Icons.trending_up_rounded,
                                label: '${station.clickCount}',
                              ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IconButton.filled(
                onPressed: onTap,
                icon: isLoading
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Icon(
                        isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                      ),
                tooltip: isPlaying
                    ? LocaleKeys.pause.tr()
                    : LocaleKeys.play.tr(),
              ),
              PopupMenuButton<_StationAction>(
                icon: const Icon(Icons.more_vert_rounded),
                onSelected: (action) => switch (action) {
                  _StationAction.favorite => onFavoriteToggle(),
                  _StationAction.playlist => onAddToPlaylist(),
                },
                itemBuilder: (context) => [
                  PopupMenuItem(
                    value: _StationAction.favorite,
                    child: Text(
                      (isFavorite
                              ? LocaleKeys.remove_from_favorites
                              : LocaleKeys.add_to_favorites)
                          .tr(),
                    ),
                  ),
                  PopupMenuItem(
                    value: _StationAction.playlist,
                    child: Text(LocaleKeys.add_to_radio_playlist.tr()),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _StationAction { favorite, playlist }

class _TinyMetaChip extends StatelessWidget {
  const _TinyMetaChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Flexible(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: colors.onSurface.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: colors.primary),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RadioArtwork extends StatelessWidget {
  const _RadioArtwork({required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: colors.surfaceContainerHighest,
      alignment: Alignment.center,
      child: Icon(Icons.radio_rounded, color: colors.primary),
    );
  }
}

class _MapMessage extends StatelessWidget {
  const _MapMessage({
    required this.icon,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 42, color: colors.primary),
          const SizedBox(height: 12),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            FilledButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}
