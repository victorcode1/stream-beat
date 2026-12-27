import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/features/search/data/search_history_repository.dart';

/// Resultados guardados de las busquedas.
///
/// Solo llegan a disco los de las busquedas del historial; los demas (lo que
/// se va escribiendo, las categorias del Inicio) viven en memoria mientras la
/// app esta abierta. Asi, borrar el historial borra todo rastro.
class SearchResultsCache {
  const SearchResultsCache(this._cache);

  static const _version = 1;
  static const _allSearchesTag = 'search';
  static const _history = SearchHistoryRepository();

  final JsonCache _cache;

  /// [kind] distingue las busquedas del mismo texto (modo o filtro).
  /// [privateTag] separa las pedidas con la sesion de una cuenta.
  static CacheKey key(
    String query, {
    required String kind,
    String? privateTag,
  }) {
    return CacheKey(
      'search|$kind|${_normalize(query)}',
      version: _version,
      tags: {_allSearchesTag, _queryTag(query)},
      privateTag: privateTag,
    );
  }

  static bool isRecent(String query) => _history.contains(query);

  /// [query] entro al historial: sus resultados pasan a disco.
  Future<void> keep(String query) => _cache.persistTag(_queryTag(query));

  Future<void> forget(String query) => _cache.removeTag(_queryTag(query));

  Future<void> forgetAll() => _cache.removeTag(_allSearchesTag);

  static String _normalize(String query) =>
      normalizeSearchQuery(query).toLowerCase();

  static String _queryTag(String query) =>
      'search:${sha1.convert(utf8.encode(_normalize(query)))}';
}
