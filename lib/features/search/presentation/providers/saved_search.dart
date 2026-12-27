import 'dart:async';

import 'package:flow_music/core/cache/saved_first.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion_json.dart';
import 'package:flow_music/features/search/data/repositories/youtube_suggestions_repository.dart';
import 'package:flow_music/features/search/data/search_results_cache.dart';
import 'package:flow_music/features/settings/presentation/controllers/default_playback_mode_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/youtube_account/data/youtube_account_cache.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

typedef SongSearch =
    Future<List<YouTubeSearchSuggestion>> Function(
      String query, {
      required bool includeMusic,
      YouTubeSessionHeaders? session,
      void Function()? onPartial,
    });

/// La peticion de la busqueda principal.
final songSearchProvider = Provider<SongSearch>((ref) => searchSongsAndVideos);

extension SavedSearch on Ref {
  /// Busqueda principal: primero los resultados guardados de [search] y la
  /// renovacion detras.
  FutureOr<List<YouTubeSearchSuggestion>> searchSavedFirst(String search) {
    final query = search.trim();
    final playbackMode = watch(defaultPlaybackModeControllerProvider);
    if (query.isEmpty) return const [];
    final session = watch(youtubeSessionHeadersProvider);
    final request = watch(songSearchProvider);
    final includeMusic = playbackMode == PlaybackMode.audio;
    var isPartial = false;
    return savedFirst(
      SavedSource(
        key: SearchResultsCache.key(
          query,
          kind: includeMusic ? 'music' : 'video',
          privateTag: session == null ? null : youtubeAccountCacheTag,
        ),
        fetch: () {
          isPartial = false;
          return request(
            query,
            includeMusic: includeMusic,
            session: session,
            onPartial: () => isPartial = true,
          );
        },
        encode: suggestionsToJson,
        decode: suggestionsFromJson,
        canReplace: (results, saved) =>
            results.isNotEmpty &&
            !(isPartial && results.length < (saved?.length ?? 0)),
        shouldPersist: () => SearchResultsCache.isRecent(query),
      ),
    );
  }
}
