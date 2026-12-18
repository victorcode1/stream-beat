import 'dart:convert';

import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/data/models/radio_tag.dart';
import 'package:http/http.dart' as http;

class RadioBrowserRepository {
  RadioBrowserRepository({http.Client? client})
    : _client = client ?? http.Client();

  static const _serverDiscoveryUrl =
      'https://all.api.radio-browser.info/json/servers';

  /// Espejos publicos conocidos. Radio Browser es comunitario y sus
  /// servidores caen por separado (503/502), asi que se prueban en orden.
  static const _knownHosts = [
    'fi1.api.radio-browser.info',
    'de1.api.radio-browser.info',
    'de2.api.radio-browser.info',
  ];
  static const _discoveryTimeout = Duration(seconds: 4);
  static const _requestTimeout = Duration(seconds: 8);
  static const _maximumServersPerRequest = 3;

  final http.Client _client;
  List<String>? _hosts;
  Future<List<String>>? _hostsFuture;
  String? _preferredHost;

  Future<List<RadioStation>> topStations({int limit = 30}) async {
    return _getStations('/json/stations/topclick/$limit', {
      'hidebroken': 'true',
      'order': 'clickcount',
      'reverse': 'true',
    });
  }

  Future<List<RadioStation>> searchStations({
    String name = '',
    String tag = '',
    String countryCode = '',
    int limit = 30,
  }) async {
    return _getStations('/json/stations/search', {
      if (name.trim().isNotEmpty) 'name': name.trim(),
      if (tag.trim().isNotEmpty) 'tag': tag.trim(),
      if (countryCode.trim().isNotEmpty)
        'countrycode': countryCode.trim().toUpperCase(),
      'hidebroken': 'true',
      'order': 'clickcount',
      'reverse': 'true',
      'limit': '$limit',
    });
  }

  /// La emisora con ese UUID, o `null` si Radio Browser ya no la tiene.
  Future<RadioStation?> stationByUuid(String uuid) async {
    final id = uuid.trim();
    if (id.isEmpty) return null;
    final stations = await _getStations(
      '/json/stations/byuuid/${Uri.encodeComponent(id)}',
      const {},
    );
    return stations.firstOrNull;
  }

  Future<List<RadioTag>> topTags({int limit = 16}) async {
    final data = await _getList('/json/tags', {
      'order': 'stationcount',
      'reverse': 'true',
      'limit': '$limit',
    });
    return data
        .map(RadioTag.fromJson)
        .where((tag) => tag.name.isNotEmpty)
        .toList();
  }

  Future<String> countClickAndResolveUrl(RadioStation station) async {
    if (station.stationUuid.isEmpty || station.isCustomStation) {
      return station.streamUrl;
    }

    try {
      final response = await _get('/json/url/${station.stationUuid}');

      final data = jsonDecode(response.body);
      if (data is Map<String, dynamic>) {
        final resolvedUrl = data['url'] as String? ?? '';
        return resolvedUrl.isNotEmpty ? resolvedUrl : station.streamUrl;
      }
    } catch (_) {
      return station.streamUrl;
    }

    return station.streamUrl;
  }

  Future<String?> resolveArtworkUrl(RadioStation station) async {
    final artworkUrl = station.artworkUrl;
    if (artworkUrl.isEmpty) return null;

    try {
      final uri = Uri.parse(artworkUrl);
      final response = await _client.head(uri, headers: _imageHeaders);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return artworkUrl;
      }

      // Algunos servidores no permiten HEAD aunque la imagen sí se pueda
      // descargar. En esos casos confirmamos con GET antes de conservar la URL.
      if (response.statusCode == 403 || response.statusCode == 405) {
        final getResponse = await _client.get(
          uri,
          headers: {..._imageHeaders, 'Range': 'bytes=0-0'},
        );
        if (getResponse.statusCode >= 200 && getResponse.statusCode < 300) {
          return artworkUrl;
        }
      }
    } catch (_) {
      return null;
    }

    return null;
  }

  Future<List<RadioStation>> _getStations(
    String path,
    Map<String, String> queryParameters,
  ) async {
    final data = await _getList(path, queryParameters);
    return data
        .map(RadioStation.fromJson)
        .where((station) => station.isPlayable)
        .toList();
  }

  Future<List<Map<String, dynamic>>> _getList(
    String path, [
    Map<String, String>? queryParameters,
  ]) async {
    final response = await _get(path, queryParameters);
    final data = jsonDecode(response.body);
    if (data is! List) {
      throw const RadioBrowserException('Radio Browser returned invalid data');
    }

    return data.whereType<Map<String, dynamic>>().toList();
  }

  /// Hace la peticion en el espejo activo y, si falla (caido, 5xx o sin
  /// respuesta), pasa al siguiente y lo recuerda para las proximas.
  Future<http.Response> _get(
    String path, [
    Map<String, String>? queryParameters,
  ]) async {
    final hosts = await _resolveHosts();
    final preferred = _preferredHost;
    final discovered = <String>{?preferred, ...hosts};
    final orderedHosts = <String>{
      ...discovered.take(_maximumServersPerRequest - 1),
      ..._knownHosts,
    }.take(_maximumServersPerRequest);
    Object? lastError;
    for (final host in orderedHosts) {
      final uri = Uri.https(host, path, queryParameters);
      try {
        final response = await _client
            .get(uri, headers: _headers)
            .timeout(_requestTimeout);
        if (response.statusCode >= 200 && response.statusCode < 300) {
          _preferredHost = host;
          return response;
        }
        lastError = RadioBrowserException(
          'Radio Browser request failed with ${response.statusCode}',
        );
      } catch (error) {
        lastError = error;
      }
    }
    if (identical(_hosts, hosts) && _preferredHost == preferred) {
      _hosts = null;
      _preferredHost = null;
    }
    if (lastError is RadioBrowserException) throw lastError;
    throw RadioBrowserException('Radio Browser unreachable: $lastError');
  }

  Future<List<String>> _resolveHosts() {
    final cached = _hosts;
    if (cached != null) return Future.value(cached);
    return _hostsFuture ??= _discoverHosts();
  }

  Future<List<String>> _discoverHosts() async {
    final discovered = <String>[];
    try {
      final response = await _client
          .get(Uri.parse(_serverDiscoveryUrl), headers: _headers)
          .timeout(_discoveryTimeout);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final data = jsonDecode(response.body);
        if (data is List) {
          for (final item in data) {
            if (item is! Map<String, dynamic>) continue;
            final host = item['name'] as String?;
            if (host != null && host.isNotEmpty) discovered.add(host);
          }
        }
      }
    } catch (_) {
      // Sin descubrimiento: bastan los espejos conocidos.
    }

    final result = discovered.toList(growable: false);
    _hosts = result;
    _hostsFuture = null;
    return result;
  }

  Map<String, String> get _headers => const {
    'Accept': 'application/json',
    'User-Agent': 'StreamBeat/0.1.0 (flow-music)',
  };

  Map<String, String> get _imageHeaders => const {
    'Accept': 'image/*,*/*;q=0.8',
    'User-Agent': 'StreamBeat/0.1.0 (flow-music)',
  };
}

class RadioBrowserException implements Exception {
  const RadioBrowserException(this.message);

  final String message;

  @override
  String toString() => message;
}
