import 'dart:convert';

import 'package:flow_music/features/lyrics/domain/lyrics.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Busca letras: primero sincronizadas en LRCLIB (karaoke) y, si no hay,
/// la letra en texto de YouTube Music.
class LyricsRepository {
  LyricsRepository({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _timeout = Duration(seconds: 10);
  static const _userAgent = 'StreamBeat Music (lyrics)';
  static const _ytClientVersion = '1.20250101.01.00';

  Future<Lyrics?> fetch(LyricsQuery query) async {
    try {
      final fromLrclib = await _fetchLrclib(query);
      if (fromLrclib != null && fromLrclib.isSynced) return fromLrclib;
      final fromYouTube = await _fetchYouTubeMusic(query.videoId);
      return fromYouTube ?? fromLrclib;
    } catch (error) {
      debugPrint('Lyrics lookup failed for ${query.videoId}: $error');
      return null;
    }
  }

  Future<Lyrics?> _fetchLrclib(LyricsQuery query) async {
    if (query.title.isEmpty) return null;
    final byFields = await _lrclibSearch({
      'track_name': query.title,
      if (query.artist.isNotEmpty) 'artist_name': query.artist,
    });
    final candidates = byFields.isNotEmpty
        ? byFields
        : await _lrclibSearch({'q': '${query.artist} ${query.title}'.trim()});
    final best = pickBestLrclibMatch(candidates, query.duration);
    if (best == null) return null;
    final synced = best['syncedLyrics'];
    if (synced is String && synced.trim().isNotEmpty) {
      final lines = parseLrc(synced);
      if (lines.isNotEmpty) return Lyrics(lines: lines, source: 'LRCLIB');
    }
    final plain = best['plainLyrics'];
    if (plain is String && plain.trim().isNotEmpty) {
      return Lyrics(lines: parsePlainLyrics(plain), source: 'LRCLIB');
    }
    return null;
  }

  Future<List<Map<String, dynamic>>> _lrclibSearch(
    Map<String, String> params,
  ) async {
    final response = await _client
        .get(
          Uri.https('lrclib.net', '/api/search', params),
          headers: const {'User-Agent': _userAgent},
        )
        .timeout(_timeout);
    if (response.statusCode != 200) return const [];
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! List) return const [];
    return decoded.whereType<Map<String, dynamic>>().toList();
  }

  /// Letra de la pestaña «Letra» de YouTube Music (sin tiempos).
  Future<Lyrics?> _fetchYouTubeMusic(String videoId) async {
    if (videoId.isEmpty) return null;
    final next = await _ytPost('next', {'videoId': videoId});
    final browseId = findYouTubeLyricsBrowseId(next);
    if (browseId == null) return null;
    final browse = await _ytPost('browse', {'browseId': browseId});
    final text = findYouTubeLyricsText(browse);
    if (text == null || text.trim().isEmpty) return null;
    return Lyrics(lines: parsePlainLyrics(text), source: 'YouTube Music');
  }

  Future<Map<String, dynamic>> _ytPost(
    String endpoint,
    Map<String, Object> body,
  ) async {
    final response = await _client
        .post(
          Uri.https('music.youtube.com', '/youtubei/v1/$endpoint', {
            'prettyPrint': 'false',
          }),
          headers: const {
            'Content-Type': 'application/json',
            'Origin': 'https://music.youtube.com',
          },
          body: jsonEncode({
            'context': {
              'client': {
                'clientName': 'WEB_REMIX',
                'clientVersion': _ytClientVersion,
                'hl': 'es',
              },
            },
            ...body,
          }),
        )
        .timeout(_timeout);
    if (response.statusCode != 200) return const {};
    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    return decoded is Map<String, dynamic> ? decoded : const {};
  }
}

/// Elige el resultado de LRCLIB que mejor encaja: con letra sincronizada y
/// la duracion mas parecida a la del video.
@visibleForTesting
Map<String, dynamic>? pickBestLrclibMatch(
  List<Map<String, dynamic>> candidates,
  Duration? duration,
) {
  final withLyrics = candidates.where((candidate) {
    final synced = candidate['syncedLyrics'];
    final plain = candidate['plainLyrics'];
    return (synced is String && synced.isNotEmpty) ||
        (plain is String && plain.isNotEmpty);
  }).toList();
  if (withLyrics.isEmpty) return null;

  double score(Map<String, dynamic> candidate) {
    final synced = candidate['syncedLyrics'];
    var value = synced is String && synced.isNotEmpty ? 0.0 : 30.0;
    final seconds = candidate['duration'];
    if (duration != null && duration > Duration.zero && seconds is num) {
      value += (seconds - duration.inMilliseconds / 1000).abs();
    }
    return value;
  }

  withLyrics.sort((a, b) => score(a).compareTo(score(b)));
  final best = withLyrics.first;
  // Una duracion muy distinta suele ser otra version de la cancion.
  final seconds = best['duration'];
  if (duration != null &&
      duration > Duration.zero &&
      seconds is num &&
      (seconds - duration.inSeconds).abs() > 20) {
    return null;
  }
  return best;
}

@visibleForTesting
String? findYouTubeLyricsBrowseId(Map<String, dynamic> next) {
  final tabs = _path(next, const [
    'contents',
    'singleColumnMusicWatchNextResultsRenderer',
    'tabbedRenderer',
    'watchNextTabbedResultsRenderer',
    'tabs',
  ]);
  if (tabs is! List) return null;
  for (final tab in tabs) {
    final browseId = _path(tab, const [
      'tabRenderer',
      'endpoint',
      'browseEndpoint',
      'browseId',
    ]);
    if (browseId is String && browseId.startsWith('MPLYt')) return browseId;
  }
  return null;
}

@visibleForTesting
String? findYouTubeLyricsText(Map<String, dynamic> browse) {
  final sections = _path(browse, const [
    'contents',
    'sectionListRenderer',
    'contents',
  ]);
  if (sections is! List) return null;
  for (final section in sections) {
    final runs = _path(section, const [
      'musicDescriptionShelfRenderer',
      'description',
      'runs',
    ]);
    if (runs is List) {
      return runs
          .map((run) => run is Map ? run['text'] as String? ?? '' : '')
          .join();
    }
  }
  return null;
}

Object? _path(Object? node, List<String> keys) {
  var current = node;
  for (final key in keys) {
    if (current is! Map) return null;
    current = current[key];
  }
  return current;
}
