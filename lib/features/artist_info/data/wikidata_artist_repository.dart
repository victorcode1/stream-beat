import 'dart:async';
import 'dart:convert';

import 'package:flow_music/core/network/open_data_headers.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Foto del artista en Wikimedia Commons, con lo necesario para citarla.
@immutable
class ArtistPhoto {
  const ArtistPhoto({
    required this.thumbnailUrl,
    required this.pageUrl,
    this.author = '',
    this.license = '',
  });

  final String thumbnailUrl;

  /// Pagina del archivo en Commons (autor y licencia completos).
  final String pageUrl;
  final String author;
  final String license;

  /// "Autor · Licencia", lo que se muestra bajo la ficha.
  String get credit =>
      [author, license].where((part) => part.isNotEmpty).join(' · ');
}

/// Ficha corta de un artista o grupo segun Wikidata (datos CC0).
@immutable
class ArtistInfo {
  const ArtistInfo({
    required this.id,
    required this.name,
    this.description = '',
    this.isGroup = false,
    this.startYear,
    this.genres = const [],
    this.origin = '',
    this.wikipediaUrl = '',
    this.photo,
  });

  /// Identificador de Wikidata (`Q19810390`).
  final String id;
  final String name;
  final String description;

  /// Grupo o banda; si no, una persona.
  final bool isGroup;

  /// Ano de nacimiento (persona) o de formacion (grupo).
  final int? startYear;
  final List<String> genres;

  /// Pais de la persona o de origen del grupo.
  final String origin;
  final String wikipediaUrl;
  final ArtistPhoto? photo;

  String get wikidataUrl => 'https://www.wikidata.org/wiki/$id';
}

/// Busca la ficha de un artista en Wikidata y su foto en Commons.
///
/// Solo acepta elementos que son claramente musicos: los que tienen un
/// identificador de MusicBrainz (P434) o son un grupo musical. Asi "Rosalía"
/// no acaba en un barrio o un barco con el mismo nombre.
class WikidataArtistRepository {
  WikidataArtistRepository({http.Client? client})
    : _client = client ?? http.Client();

  static const _wikidataApi = 'https://www.wikidata.org/w/api.php';
  static const _commonsApi = 'https://commons.wikimedia.org/w/api.php';

  /// Grupo musical, banda de rock, conjunto musical y duo.
  static const _groupTypes = {'Q215380', 'Q5741069', 'Q2088357', 'Q9212979'};

  final http.Client _client;
  final _cache = <String, Future<ArtistInfo?>>{};

  void close() => _client.close();

  /// Ficha de [artist] en [languageCode] (`es`, `en`, `pt`). `null` si no hay
  /// un musico con ese nombre. Se guarda por sesion.
  Future<ArtistInfo?> lookup(String artist, {required String languageCode}) {
    final names = artistNameCandidates(artist);
    if (names.isEmpty) return Future.value();
    final key = '$languageCode|${names.first.toLowerCase()}';
    return _cache[key] ??= _lookup(names, languageCode).catchError((
      Object error,
    ) {
      // Un fallo de red no se queda guardado: se reintenta la proxima vez.
      _cache.remove(key);
      throw error;
    });
  }

  Future<ArtistInfo?> _lookup(List<String> names, String language) async {
    for (final name in names) {
      final info = await _lookupName(name, language);
      if (info != null) return info;
    }
    return null;
  }

  Future<ArtistInfo?> _lookupName(String name, String language) async {
    final search = await _getJson(_wikidataApi, {
      'action': 'wbsearchentities',
      'search': name,
      'language': 'en',
      'uselang': language,
      'type': 'item',
      'limit': '7',
    });
    final ids = [
      for (final hit in search['search'] as List? ?? const [])
        if (hit is Map && hit['id'] is String) hit['id'] as String,
    ];
    if (ids.isEmpty) return null;

    final entities = await _entities(ids, language, withClaims: true);
    for (final id in ids) {
      final entity = entities[id];
      if (entity is! Map<String, dynamic>) continue;
      final claims = entity['claims'] as Map<String, dynamic>? ?? const {};
      final types = _itemIds(claims, 'P31');
      final isGroup = types.any(_groupTypes.contains);
      if (!types.contains('Q5') && !isGroup) continue;
      return _buildInfo(id, entity, claims, isGroup, language);
    }
    return null;
  }

  Future<ArtistInfo> _buildInfo(
    String id,
    Map<String, dynamic> entity,
    Map<String, dynamic> claims,
    bool isGroup,
    String language,
  ) async {
    final genreIds = _itemIds(claims, 'P136').take(3).toList();
    final originId = isGroup
        ? (_itemIds(claims, 'P495').firstOrNull ??
              _itemIds(claims, 'P17').firstOrNull)
        : _itemIds(claims, 'P27').firstOrNull;
    final photoFile = _stringValues(claims, 'P18').firstOrNull;

    final labelsFuture = _labels([...genreIds, ?originId], language);
    final photoFuture = photoFile == null
        ? Future<ArtistPhoto?>.value()
        : _photo(photoFile);
    final labels = await labelsFuture.catchError((_) => <String, String>{});
    final photo = await photoFuture.catchError((_) => null);

    final sitelinks = entity['sitelinks'] as Map? ?? const {};
    String wikipedia(String site) =>
        (sitelinks[site] as Map?)?['url'] as String? ?? '';
    final yearClaim = isGroup ? 'P571' : 'P569';

    return ArtistInfo(
      id: id,
      name: _text(entity['labels'], language),
      description: _text(entity['descriptions'], language),
      isGroup: isGroup,
      startYear: _year(claims, yearClaim),
      genres: [
        for (final genre in genreIds)
          if (labels[genre]?.isNotEmpty ?? false) labels[genre]!,
      ],
      origin: originId == null ? '' : labels[originId] ?? '',
      wikipediaUrl: wikipedia('${language}wiki').isNotEmpty
          ? wikipedia('${language}wiki')
          : wikipedia('enwiki'),
      photo: photo,
    );
  }

  Future<Map<String, dynamic>> _entities(
    List<String> ids,
    String language, {
    required bool withClaims,
  }) async {
    final data = await _getJson(_wikidataApi, {
      'action': 'wbgetentities',
      'ids': ids.join('|'),
      'props': withClaims
          ? 'labels|descriptions|claims|sitelinks/urls'
          : 'labels',
      'languages': language == 'en' ? 'en' : '$language|en',
      'languagefallback': '1',
      if (withClaims) 'sitefilter': '${language}wiki|enwiki',
    });
    return data['entities'] as Map<String, dynamic>? ?? const {};
  }

  Future<Map<String, String>> _labels(List<String> ids, String language) async {
    if (ids.isEmpty) return const {};
    final entities = await _entities(ids, language, withClaims: false);
    return {
      for (final MapEntry(:key, :value) in entities.entries)
        key: _text((value as Map?)?['labels'], language),
    };
  }

  Future<ArtistPhoto?> _photo(String fileName) async {
    final data = await _getJson(_commonsApi, {
      'action': 'query',
      'titles': 'File:$fileName',
      'prop': 'imageinfo',
      'iiprop': 'url|extmetadata',
      'iiurlwidth': '300',
      'iiextmetadatafilter': 'Artist|LicenseShortName',
    });
    final pages = (data['query'] as Map?)?['pages'] as Map? ?? const {};
    for (final page in pages.values) {
      final info = ((page as Map?)?['imageinfo'] as List?)?.firstOrNull;
      if (info is! Map) continue;
      final thumb = info['thumburl'] as String? ?? '';
      if (thumb.isEmpty) continue;
      final meta = info['extmetadata'] as Map? ?? const {};
      String metaValue(String key) =>
          stripHtml((meta[key] as Map?)?['value'] as String? ?? '');
      final pageUrl = info['descriptionurl'] as String? ?? '';
      final author = metaValue('Artist');
      final license = metaValue('LicenseShortName');
      if (pageUrl.isEmpty || author.isEmpty || license.isEmpty) continue;
      return ArtistPhoto(
        thumbnailUrl: thumb,
        pageUrl: pageUrl,
        author: author,
        license: license,
      );
    }
    return null;
  }

  Future<Map<String, dynamic>> _getJson(
    String endpoint,
    Map<String, String> query,
  ) async {
    final uri = Uri.parse(
      endpoint,
    ).replace(queryParameters: {...query, 'format': 'json', 'origin': '*'});
    final response = await _client
        .get(uri, headers: openDataHeaders(wikimedia: true))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      throw http.ClientException('Wikimedia ${response.statusCode}', uri);
    }
    final data = jsonDecode(response.body);
    return data is Map<String, dynamic> ? data : const {};
  }

  static String _text(Object? values, String language) {
    if (values is! Map) return '';
    final value = values[language] ?? values['en'] ?? values['mul'];
    return value is Map ? (value['value'] as String? ?? '').trim() : '';
  }

  static Iterable<Object?> _values(Map<String, dynamic> claims, String id) =>
      (claims[id] as List? ?? const []).map(
        (claim) =>
            (((claim as Map?)?['mainsnak'] as Map?)?['datavalue']
                as Map?)?['value'],
      );

  static List<String> _itemIds(Map<String, dynamic> claims, String id) => [
    for (final value in _values(claims, id))
      if (value is Map && value['id'] is String) value['id'] as String,
  ];

  static List<String> _stringValues(Map<String, dynamic> claims, String id) =>
      _values(claims, id).whereType<String>().toList();

  /// `+1991-12-02T00:00:00Z` → 1991.
  static int? _year(Map<String, dynamic> claims, String id) {
    for (final value in _values(claims, id)) {
      final time = value is Map ? value['time'] : null;
      final match = time is String
          ? RegExp(r'^\+(\d{4})-').firstMatch(time)
          : null;
      if (match != null) return int.parse(match.group(1)!);
    }
    return null;
  }
}

/// Nombres a buscar para lo que reconocio Shazam: primero tal cual y luego
/// el artista principal ("Bad Bunny & Jhay Cortez" → "Bad Bunny").
List<String> artistNameCandidates(String raw) {
  final full = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (full.isEmpty) return const [];
  final main = full
      .split(
        RegExp(
          r'\s*(?:,|&|\+|\bfeat\.?|\bft\.?|\bfeaturing\b|\bx\b|\bwith\b)\s*',
          caseSensitive: false,
        ),
      )
      .first
      .trim();
  return {full, if (main.isNotEmpty) main}.toList(growable: false);
}

/// Quita etiquetas HTML y entidades basicas del autor de Commons.
String stripHtml(String html) => html
    .replaceAll(RegExp(r'<[^>]*>'), ' ')
    .replaceAll('&amp;', '&')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&nbsp;', ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
