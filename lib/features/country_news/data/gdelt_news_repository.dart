import 'dart:async';
import 'dart:convert';

import 'package:flow_music/core/network/open_data_headers.dart';
import 'package:flow_music/features/country_news/data/iso_to_fips.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Un titular publicado por un medio del pais.
@immutable
class CountryHeadline {
  const CountryHeadline({
    required this.title,
    required this.url,
    required this.domain,
    this.seenAt,
  });

  final String title;
  final String url;

  /// Medio que lo publico (por ejemplo `critica.com.pa`).
  final String domain;

  /// Cuando lo vio GDELT (UTC).
  final DateTime? seenAt;
}

/// Titulares recientes de los medios de un pais, desde la API DOC 2.0 de
/// GDELT.
///
/// GDELT admite una consulta cada 5 segundos por IP y responde 429 si se
/// pasa: las consultas se encolan con [minInterval] entre ellas, se
/// reintenta una vez tras un 429 y cada pais se guarda [cacheFor].
class GdeltNewsRepository {
  GdeltNewsRepository({
    http.Client? client,
    DateTime Function()? now,
    Future<void> Function(Duration)? wait,
    this.minInterval = const Duration(seconds: 6),
    this.cacheFor = const Duration(minutes: 10),
  }) : _client = client ?? http.Client(),
       _now = now ?? DateTime.now,
       _wait = wait ?? Future<void>.delayed;

  static const _endpoint = 'https://api.gdeltproject.org/api/v2/doc/doc';
  static const maxHeadlines = 5;

  final http.Client _client;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _wait;
  final Duration minInterval;
  final Duration cacheFor;

  final _cache = <String, ({DateTime at, List<CountryHeadline> items})>{};
  final _pending = <String, Future<List<CountryHeadline>>>{};
  Future<void> _queue = Future.value();
  DateTime? _lastRequest;

  void close() => _client.close();

  Future<List<CountryHeadline>> headlines(
    String isoCountryCode, {
    required String languageCode,
  }) {
    final language = switch (languageCode) {
      'es' => 'spanish',
      'pt' => 'portuguese',
      _ => 'english',
    };
    final code = isoCountryCode.trim().toUpperCase();
    if (code.length != 2 || isoWithoutFips.contains(code)) {
      return Future.value(const []);
    }
    final key = '$code:$language';
    final cached = _cache[key];
    if (cached != null && _now().difference(cached.at) < cacheFor) {
      return Future.value(cached.items);
    }
    return _pending[key] ??= _fetch(code, language, key).whenComplete(() {
      _pending.remove(key);
    });
  }

  Future<List<CountryHeadline>> _fetch(
    String code,
    String language,
    String key,
  ) async {
    final uri = Uri.parse(_endpoint).replace(
      queryParameters: {
        'query': 'sourcecountry:${fipsForIso(code)} sourcelang:$language',
        'mode': 'artlist',
        'format': 'json',
        'sort': 'datedesc',
        'timespan': '3d',
        'maxrecords': '$maxHeadlines',
      },
    );
    var items = const <CountryHeadline>[];
    try {
      final response = await _throttled(uri);
      if (response.statusCode == 200) {
        items = parseGdeltHeadlines(response.body);
      }
    } on Exception {
      // An unavailable news service should not affect country selection.
    }
    _cache[key] = (at: _now(), items: items);
    return items;
  }

  /// Respeta [minInterval] entre consultas, aunque lleguen varias a la vez.
  Future<http.Response> _throttled(Uri uri) {
    final turn = _queue.then((_) async {
      final last = _lastRequest;
      if (last != null) {
        final elapsed = _now().difference(last);
        if (elapsed < minInterval) await _wait(minInterval - elapsed);
      }
      _lastRequest = _now();
      return _client
          .get(uri, headers: openDataHeaders())
          .timeout(const Duration(seconds: 12));
    });
    _queue = turn.then((_) {}, onError: (_) {});
    return turn;
  }
}

/// Lee la respuesta de GDELT: quita duplicados y titulares vacios, y arregla
/// los espacios que deja su extractor (`"Betis :  Ha sido"`).
List<CountryHeadline> parseGdeltHeadlines(String body) {
  if (body.trim().isEmpty) return const [];
  final Object? data;
  try {
    data = jsonDecode(body);
  } on FormatException {
    return const [];
  }
  final articles = data is Map ? data['articles'] : null;
  if (articles is! List) return const [];

  final seen = <String>{};
  final headlines = <CountryHeadline>[];
  for (final article in articles) {
    if (article is! Map) continue;
    final title = _cleanTitle(article['title']);
    final rawUrl = article['url'];
    final url = rawUrl is String ? Uri.tryParse(rawUrl) : null;
    if (title.isEmpty ||
        url == null ||
        url.host.isEmpty ||
        (url.scheme != 'https' && url.scheme != 'http')) {
      continue;
    }
    if (!seen.add(title.toLowerCase())) continue;
    headlines.add(
      CountryHeadline(
        title: title,
        url: url.toString(),
        domain: url.host,
        seenAt: _parseSeenDate(article['seendate']),
      ),
    );
    if (headlines.length == GdeltNewsRepository.maxHeadlines) break;
  }
  return headlines;
}

String _cleanTitle(Object? raw) {
  if (raw is! String) return '';
  return raw
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(RegExp(r'\s+([:;,.!?])'), (m) => m.group(1)!)
      .trim();
}

/// `20261216T073000Z` → DateTime UTC.
DateTime? _parseSeenDate(Object? raw) {
  if (raw is! String) return null;
  final match = RegExp(
    r'^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$',
  ).firstMatch(raw);
  if (match == null) return null;
  final parts = [for (var i = 1; i <= 6; i++) int.parse(match.group(i)!)];
  return DateTime.utc(
    parts[0],
    parts[1],
    parts[2],
    parts[3],
    parts[4],
    parts[5],
  );
}
