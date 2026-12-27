import 'dart:convert';

import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/search/data/repositories/youtube_suggestions_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_extension_client.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_parser.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_cookie.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Filtros de `search` de YouTube Music (los mismos de music.youtube.com).
const youtubeMusicSearchParams = {
  YouTubeMusicSearchFilter.songs: youtubeMusicSongsFilter,
  YouTubeMusicSearchFilter.videos: 'EgWKAQIQAWoKEAkQBRAKEAMQBA%3D%3D',
  YouTubeMusicSearchFilter.albums: 'EgWKAQIYAWoKEAkQBRAKEAMQBA%3D%3D',
  YouTubeMusicSearchFilter.artists: 'EgWKAQIgAWoKEAkQBRAKEAMQBA%3D%3D',
  YouTubeMusicSearchFilter.playlists: 'EgeKAQQoAEABagoQCRAFEAoQAxAE',
};

/// Catalogo publico de YouTube Music: funciona sin cuenta. Con [session]
/// las respuestas traen el estado de la cuenta (artista seguido, album
/// guardado); si la peticion con sesion falla se repite sin ella.
class YouTubeMusicCatalogRepository {
  YouTubeMusicCatalogRepository({
    http.Client? client,
    YouTubeSessionHeaders? session,
  }) : _client = client ?? createYouTubeClient(),
       _session = session;

  static const _parser = YouTubeMusicCatalogParser();
  static const _libraryParser = YouTubeMusicLibraryParser();
  static const _clientVersion = '1.20250101.01.00';
  static const _userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/136.0.0.0 Safari/537.36';

  /// Tope de paginas al leer una lista publica.
  static const _maxPages = 10;

  final http.Client _client;
  final YouTubeSessionHeaders? _session;

  Future<YouTubeMusicArtistPage> fetchArtist(String channelId) async {
    final data = await _post('browse', {'browseId': channelId});
    return _parser.parseArtist(data, channelId);
  }

  /// Id del canal del artista llamado [name]; null si no aparece.
  Future<String?> findArtistId(String name) async {
    final data = await _post('search', {
      'query': name,
      'params': youtubeMusicSearchParams[YouTubeMusicSearchFilter.artists],
    });
    return _parser.pickArtistId(data, name);
  }

  Future<YouTubeMusicAlbum> fetchAlbum(String browseId) async {
    final data = await _post('browse', {'browseId': browseId});
    return _parser.parseAlbum(data, browseId);
  }

  /// Todos los albumes de una fila del artista, tambien los de «Más».
  Future<List<YouTubeMusicAlbumCard>> fetchShelfAlbums(
    YouTubeMusicAlbumShelf shelf,
  ) async {
    final browseId = shelf.moreBrowseId;
    if (browseId == null) return shelf.albums;
    final albums = {for (final album in shelf.albums) album.browseId: album};
    void addAll(List<YouTubeMusicAlbumCard> page) {
      for (final album in page) {
        albums.putIfAbsent(album.browseId, () => album);
      }
    }

    var page = _parser.parseAlbumGrid(
      await _post('browse', {
        'browseId': browseId,
        'params': ?shelf.moreParams,
      }),
    );
    addAll(page.items);
    for (var i = 1; i < _maxPages; i++) {
      final token = page.continuation;
      if (token == null) break;
      page = _parser.parseAlbumGrid(
        await _post('browse', {'continuation': token}, token),
      );
      if (page.items.isEmpty) break;
      addAll(page.items);
    }
    return List.unmodifiable(albums.values);
  }

  Future<List<YouTubeMusicMoodSection>> fetchMoods() async {
    final data = await _post('browse', {
      'browseId': 'FEmusic_moods_and_genres',
    });
    return _parser.parseMoods(data);
  }

  Future<List<YouTubeMusicHomeShelf>> fetchMoodCategory(String params) async {
    final data = await _post('browse', {
      'browseId': 'FEmusic_moods_and_genres_category',
      'params': params,
    });
    return _parser.parseMoodCategory(data);
  }

  Future<List<YouTubeMusicAlbumCard>> fetchNewReleases() async {
    final data = await _post('browse', {
      'browseId': 'FEmusic_new_releases_albums',
    });
    return _parser.parseNewReleases(data);
  }

  /// Canciones de la pestaña «Relacionado» de [videoId].
  Future<List<YouTubeSearchSuggestion>> fetchRelated(String videoId) async {
    final next = await _post('next', {'videoId': videoId, 'isAudioOnly': true});
    final browseId = _parser.relatedBrowseId(next);
    if (browseId == null) return const [];
    final data = await _post('browse', {'browseId': browseId});
    return _parser.parseRelated(data, videoId);
  }

  /// Textos sugeridos mientras se escribe [input].
  Future<List<String>> fetchSearchSuggestions(String input) async {
    final query = input.trim();
    if (query.isEmpty) return const [];
    final data = await _post('music/get_search_suggestions', {'input': query});
    return _parser.parseSearchSuggestions(data);
  }

  Future<YouTubeMusicSearchResults> search(
    String query,
    YouTubeMusicSearchFilter filter,
  ) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return const YouTubeMusicSearchResults();
    final data = await _post('search', {
      'query': trimmed,
      'params': youtubeMusicSearchParams[filter],
    });
    return _parser.parseSearch(data, filter);
  }

  /// Canciones de una lista publica (`PL...`, `OLAK5uy...`, `RDCLAK...`).
  Future<List<YouTubeSearchSuggestion>> fetchPlaylistTracks(String id) async {
    final songs = <YouTubeSearchSuggestion>[];
    final seen = <String>{};
    void addAll(List<YouTubeSearchSuggestion> page) {
      for (final song in page) {
        if (seen.add(song.videoId)) songs.add(song);
      }
    }

    var page = _libraryParser.parseTracks(
      await _post('browse', {'browseId': 'VL$id'}),
    );
    addAll(page.items);
    for (var i = 1; i < _maxPages; i++) {
      final token = page.continuation;
      if (token == null) break;
      page = _libraryParser.parseTracks(
        await _post('browse', {'continuation': token}, token),
      );
      if (page.items.isEmpty) break;
      addAll(page.items);
    }
    return List.unmodifiable(songs);
  }

  Future<Object?> _post(
    String endpoint,
    Map<String, Object?> request, [
    String? continuation,
  ]) async {
    final session = _session;
    if (session != null) {
      try {
        return await _send(
          endpoint,
          request,
          continuation,
          session(YouTubeMusicCookie.origin),
        );
      } catch (error) {
        debugPrint('YouTube Music $endpoint with session failed: $error');
      }
    }
    return _send(endpoint, request, continuation, const {});
  }

  Future<Object?> _send(
    String endpoint,
    Map<String, Object?> request,
    String? continuation,
    Map<String, String> sessionHeaders,
  ) async {
    final uri = Uri.https('music.youtube.com', '/youtubei/v1/$endpoint', {
      'prettyPrint': 'false',
      if (continuation != null) ...{
        'ctoken': continuation,
        'continuation': continuation,
        'type': 'next',
      },
    });
    final response = await _client.post(
      uri,
      headers: {
        'content-type': 'application/json',
        'accept-language': 'es-419,es;q=0.9,en;q=0.8',
        'user-agent': _userAgent,
        ...sessionHeaders,
      },
      body: jsonEncode({
        'context': {
          'client': {
            'clientName': 'WEB_REMIX',
            'clientVersion': _clientVersion,
            'hl': 'es',
          },
        },
        ...request,
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw http.ClientException(
        'Unexpected status code: ${response.statusCode}',
        uri,
      );
    }
    return jsonDecode(utf8.decode(response.bodyBytes));
  }
}
