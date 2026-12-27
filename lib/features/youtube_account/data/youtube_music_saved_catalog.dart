import 'dart:convert';

import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/core/cache/saved_first.dart';
import 'package:flow_music/features/search/data/search_history_repository.dart';
import 'package:flow_music/features/search/data/search_results_cache.dart';
import 'package:flow_music/features/youtube_account/data/youtube_account_cache.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_json.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';

/// Como se guarda cada pagina de YouTube Music.
///
/// Con la cuenta conectada las respuestas traen su estado (artista seguido,
/// album guardado), asi que van al grupo de la cuenta y se borran con ella.
class YouTubeMusicSavedCatalog {
  const YouTubeMusicSavedCatalog(this._cache, {required bool isSignedIn})
    : _privateTag = isSignedIn ? youtubeAccountCacheTag : null;

  static const _version = 1;

  final JsonCache _cache;
  final String? _privateTag;

  SavedSource<String?> artistId(
    String name,
    Future<String?> Function() fetch,
  ) => SavedSource(
    key: _key('artist-id|${normalizeSearchQuery(name).toLowerCase()}'),
    fetch: fetch,
    encode: (id) => id,
    decode: (json) => json as String,
    canReplace: (id, _) => id != null,
  );

  SavedSource<YouTubeMusicArtistPage> artist(
    String channelId,
    Future<YouTubeMusicArtistPage> Function() fetch,
  ) => SavedSource(
    key: _artistKey(channelId),
    fetch: fetch,
    encode: artistPageToJson,
    decode: artistPageFromJson,
    canReplace: (page, _) =>
        page.topSongs.isNotEmpty || page.albumShelves.isNotEmpty,
  );

  SavedSource<YouTubeMusicAlbum> album(
    String browseId,
    Future<YouTubeMusicAlbum> Function() fetch,
  ) => SavedSource(
    key: _albumKey(browseId),
    fetch: fetch,
    encode: albumToJson,
    decode: albumFromJson,
    canReplace: (album, _) => album.tracks.isNotEmpty,
  );

  SavedSource<YouTubeMusicSearchResults> search(
    String query,
    YouTubeMusicSearchFilter filter,
    Future<YouTubeMusicSearchResults> Function() fetch,
  ) => SavedSource(
    key: SearchResultsCache.key(
      query,
      kind: 'filter-${filter.name}',
      privateTag: _privateTag,
    ),
    fetch: fetch,
    encode: searchResultsToJson,
    decode: searchResultsFromJson,
    canReplace: (results, _) => !results.isEmpty,
    shouldPersist: () => SearchResultsCache.isRecent(query),
  );

  /// Sin nada guardado sale vacio en vez de «cargando»: el Inicio no reserva
  /// sitio para estas filas, y al cambiar de cuenta no quedan las anteriores.
  SavedSource<List<YouTubeMusicHomeShelf>> home(
    Future<List<YouTubeMusicHomeShelf>> Function() fetch,
  ) => SavedSource(
    key: _key('home'),
    fetch: fetch,
    encode: homeShelvesToJson,
    decode: homeShelvesFromJson,
    canReplace: (shelves, _) => shelves.isNotEmpty,
    placeholder: const [],
  );

  /// Refleja en la copia guardada que se siguio o se dejo de seguir.
  Future<void> setSubscribed(String channelId, bool subscribed) =>
      _update(_artistKey(channelId), {'subscribed': subscribed});

  /// Refleja en la copia guardada que el album entro o salio de la biblioteca.
  Future<void> setAlbumSaved(String browseId, bool saved) =>
      _update(_albumKey(browseId), {'saved': saved});

  Future<void> _update(CacheKey key, Map<String, Object?> changes) async {
    final entry = _cache.read(key);
    if (entry == null) return;
    try {
      final data = jsonDecode(entry.json) as Map<String, dynamic>;
      await _cache.write(_cache.begin(key), jsonEncode({...data, ...changes}));
    } catch (_) {
      await _cache.remove(key);
    }
  }

  CacheKey _artistKey(String channelId) => _key('artist|$channelId');

  CacheKey _albumKey(String browseId) => _key('album|$browseId');

  CacheKey _key(String name) =>
      CacheKey(name, version: _version, privateTag: _privateTag);
}
