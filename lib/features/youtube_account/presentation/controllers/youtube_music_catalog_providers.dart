import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Catalogo publico de YouTube Music, con la sesion si hay cuenta.
final youtubeMusicCatalogProvider = Provider<YouTubeMusicCatalogRepository>((
  ref,
) {
  return YouTubeMusicCatalogRepository(
    session: ref.watch(youtubeSessionHeadersProvider),
  );
});

/// Id del canal de un artista a partir de su nombre; null si no aparece.
final youtubeMusicArtistIdProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, name) {
      return ref.watch(youtubeMusicCatalogProvider).findArtistId(name);
    });

final youtubeMusicArtistProvider = FutureProvider.autoDispose
    .family<YouTubeMusicArtistPage, String>((ref, channelId) {
      return ref.watch(youtubeMusicCatalogProvider).fetchArtist(channelId);
    });

final youtubeMusicAlbumProvider = FutureProvider.autoDispose
    .family<YouTubeMusicAlbum, String>((ref, browseId) {
      return ref.watch(youtubeMusicCatalogProvider).fetchAlbum(browseId);
    });

final youtubeMusicMoodsProvider = FutureProvider<List<YouTubeMusicMoodSection>>(
  (ref) {
    return ref.watch(youtubeMusicCatalogProvider).fetchMoods();
  },
);

final youtubeMusicMoodCategoryProvider = FutureProvider.autoDispose
    .family<List<YouTubeMusicHomeShelf>, String>((ref, params) {
      return ref.watch(youtubeMusicCatalogProvider).fetchMoodCategory(params);
    });

final youtubeMusicNewReleasesProvider =
    FutureProvider<List<YouTubeMusicAlbumCard>>((ref) {
      return ref.watch(youtubeMusicCatalogProvider).fetchNewReleases();
    });

/// «Más como esta»: la pestaña «Relacionado» de una cancion.
final youtubeMusicRelatedProvider = FutureProvider.autoDispose
    .family<List<YouTubeSearchSuggestion>, String>((ref, videoId) {
      return ref.watch(youtubeMusicCatalogProvider).fetchRelated(videoId);
    });

/// Textos sugeridos mientras se escribe; vacio si falla.
final youtubeMusicSearchSuggestionsProvider = FutureProvider.autoDispose
    .family<List<String>, String>((ref, input) async {
      try {
        return await ref
            .watch(youtubeMusicCatalogProvider)
            .fetchSearchSuggestions(input);
      } catch (_) {
        return const [];
      }
    });

/// Busqueda con un filtro de YouTube Music.
final youtubeMusicFilteredSearchProvider = FutureProvider.autoDispose
    .family<YouTubeMusicSearchResults, (String, YouTubeMusicSearchFilter)>((
      ref,
      request,
    ) {
      final (query, filter) = request;
      return ref.watch(youtubeMusicCatalogProvider).search(query, filter);
    });

/// Historial de la cuenta en YouTube Music; vacio sin cuenta.
final youtubeMusicHistoryProvider =
    FutureProvider.autoDispose<List<YouTubeSearchSuggestion>>((ref) async {
      final repository = ref.watch(youtubeMusicAccountRepositoryProvider);
      if (repository == null) return const [];
      return repository.fetchHistory();
    });

/// Canciones que la cuenta subio a YouTube Music; vacio sin cuenta.
final youtubeMusicUploadsProvider =
    FutureProvider.autoDispose<List<YouTubeSearchSuggestion>>((ref) async {
      final repository = ref.watch(youtubeMusicAccountRepositoryProvider);
      if (repository == null) return const [];
      return repository.fetchUploads();
    });
