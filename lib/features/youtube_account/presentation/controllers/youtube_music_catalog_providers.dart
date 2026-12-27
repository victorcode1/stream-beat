import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/core/cache/saved_first.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/youtube_account/data/artist_discography.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_saved_catalog.dart';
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

/// Paginas guardadas del catalogo, separadas por cuenta.
final youtubeMusicSavedCatalogProvider = Provider<YouTubeMusicSavedCatalog>((
  ref,
) {
  return YouTubeMusicSavedCatalog(
    ref.watch(jsonCacheProvider),
    isSignedIn: ref.watch(youtubeSessionHeadersProvider) != null,
  );
});

/// Canciones de toda la discografia de un artista, para su cola.
final artistDiscographyProvider = Provider<ArtistDiscography>((ref) {
  return ArtistDiscography(ref.watch(youtubeMusicCatalogProvider));
});

/// Id del canal de un artista a partir de su nombre; null si no aparece.
final youtubeMusicArtistIdProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, name) {
      final catalog = ref.watch(youtubeMusicCatalogProvider);
      final saved = ref.watch(youtubeMusicSavedCatalogProvider);
      return ref.savedFirst(
        saved.artistId(name, () => catalog.findArtistId(name)),
      );
    });

final youtubeMusicArtistProvider = FutureProvider.autoDispose
    .family<YouTubeMusicArtistPage, String>((ref, channelId) {
      final catalog = ref.watch(youtubeMusicCatalogProvider);
      final saved = ref.watch(youtubeMusicSavedCatalogProvider);
      return ref.savedFirst(
        saved.artist(channelId, () => catalog.fetchArtist(channelId)),
      );
    });

final youtubeMusicAlbumProvider = FutureProvider.autoDispose
    .family<YouTubeMusicAlbum, String>((ref, browseId) {
      final catalog = ref.watch(youtubeMusicCatalogProvider);
      final saved = ref.watch(youtubeMusicSavedCatalogProvider);
      return ref.savedFirst(
        saved.album(browseId, () => catalog.fetchAlbum(browseId)),
      );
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
      final catalog = ref.watch(youtubeMusicCatalogProvider);
      final saved = ref.watch(youtubeMusicSavedCatalogProvider);
      return ref.savedFirst(
        saved.search(query, filter, () => catalog.search(query, filter)),
      );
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
