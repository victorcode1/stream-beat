import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/core/cache/saved_first.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/search/data/repositories/youtube_suggestions_repository.dart';
import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart';
import 'package:flow_music/features/youtube_account/data/extension/youtube_extension.dart';
import 'package:flow_music/features/youtube_account/data/youtube_account_cache.dart';
import 'package:flow_music/features/youtube_account/data/youtube_library_store.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_cookie.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_saved_catalog.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_sync.dart';
import 'package:flow_music/features/youtube_account/youtube_account_feature.dart';
import 'package:flutter/foundation.dart';
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final youtubeMusicAccountControllerProvider =
    NotifierProvider<YouTubeMusicAccountController, YouTubeMusicCookie?>(
      YouTubeMusicAccountController.new,
    );

/// Repositorio de la sesion actual; null mientras no haya cuenta conectada.
final youtubeMusicAccountRepositoryProvider =
    Provider<YouTubeMusicAccountRepository?>((ref) {
      final cookie = ref.watch(youtubeMusicAccountControllerProvider);
      return cookie == null ? null : YouTubeMusicAccountRepository(cookie);
    });

/// Encabezados de la sesion para las busquedas; null sin cuenta.
final youtubeSessionHeadersProvider = Provider<YouTubeSessionHeaders?>((ref) {
  final cookie = ref.watch(youtubeMusicAccountControllerProvider);
  if (cookie == null) return null;
  return (origin) => cookie.sessionHeaders(origin, DateTime.now());
});

/// Nombre y foto de la cuenta conectada; null sin cuenta.
final youtubeMusicAccountInfoProvider =
    FutureProvider<YouTubeMusicAccountInfo?>((ref) async {
      final repository = ref.watch(youtubeMusicAccountRepositoryProvider);
      return repository?.fetchAccount();
    });

/// Apartado «YouTube» de la Biblioteca: las listas de la cuenta guardadas en
/// el dispositivo en la ultima sincronizacion.
final youtubeLibraryProvider =
    NotifierProvider<YouTubeLibraryController, List<SavedYouTubePlaylist>>(
      YouTubeLibraryController.new,
    );

class YouTubeLibraryController extends Notifier<List<SavedYouTubePlaylist>> {
  static const _store = YouTubeLibraryStore();

  @override
  List<SavedYouTubePlaylist> build() => _store.readAll();

  Future<void> replaceAll(List<SavedYouTubePlaylist> playlists) async {
    await _store.replaceAll(playlists);
    state = List.unmodifiable(playlists);
  }

  /// Pone primero una lista recien creada en la cuenta.
  Future<void> addPlaylist(SavedYouTubePlaylist saved) {
    return replaceAll([saved, ...state]);
  }

  /// Quita de la copia local una cancion de una lista.
  Future<void> removeTrack(String playlistId, String videoId) {
    return replaceAll([
      for (final saved in state)
        if (saved.playlist.id == playlistId)
          SavedYouTubePlaylist(
            playlist: saved.playlist,
            tracks: [
              for (final track in saved.tracks)
                if (track.videoId != videoId) track,
            ],
          )
        else
          saved,
    ]);
  }

  /// Refleja en la copia local el nuevo nombre de una lista.
  Future<void> renamePlaylist(String playlistId, String title) {
    return replaceAll([
      for (final saved in state)
        if (saved.playlist.id == playlistId)
          SavedYouTubePlaylist(
            playlist: YouTubeMusicPlaylist(
              id: saved.playlist.id,
              title: title,
              subtitle: saved.playlist.subtitle,
              thumbnailUrl: saved.playlist.thumbnailUrl,
            ),
            tracks: saved.tracks,
          )
        else
          saved,
    ]);
  }

  /// Quita de la copia local una lista borrada en la cuenta.
  Future<void> removePlaylist(String playlistId) {
    return replaceAll([
      for (final saved in state)
        if (saved.playlist.id != playlistId) saved,
    ]);
  }

  /// Refleja en la copia local una cancion agregada en la cuenta.
  Future<void> addTrack(String playlistId, YouTubeSearchSuggestion song) async {
    final index = state.indexWhere((saved) => saved.playlist.id == playlistId);
    if (index == -1) return;

    final saved = state[index];
    if (saved.tracks.any((track) => track.videoId == song.videoId)) return;
    final playlists = [...state];
    playlists[index] = SavedYouTubePlaylist(
      playlist: saved.playlist,
      tracks: List.unmodifiable([...saved.tracks, song]),
    );
    await replaceAll(playlists);
  }

  Future<void> removeLikedTrack(String videoId) async {
    final index = state.indexWhere(
      (saved) =>
          saved.playlist.id == youtubeLikedPlaylistId &&
          saved.tracks.any((song) => song.videoId == videoId),
    );
    if (index == -1) return;

    final saved = state[index];
    final playlists = [...state];
    playlists[index] = SavedYouTubePlaylist(
      playlist: saved.playlist,
      tracks: List.unmodifiable(
        saved.tracks.where((song) => song.videoId != videoId),
      ),
    );
    await replaceAll(playlists);
  }

  Future<void> clear() async {
    await _store.clear();
    ref.invalidate(youtubeLastSyncProvider);
    state = const [];
  }
}

/// Hora de la ultima sincronizacion correcta, para «Ultima vez: ...».
final youtubeLastSyncProvider =
    NotifierProvider<YouTubeLastSyncController, DateTime?>(
      YouTubeLastSyncController.new,
    );

class YouTubeLastSyncController extends Notifier<DateTime?> {
  static const _store = YouTubeLibraryStore();

  @override
  DateTime? build() => _store.readSyncedAt();

  Future<void> markSynced(DateTime time) async {
    await _store.writeSyncedAt(time);
    state = time;
  }
}

/// Artistas a los que la cuenta esta suscrita; vacio sin cuenta.
final youtubeSubscribedArtistsProvider =
    FutureProvider<List<YouTubeMusicArtist>>((ref) async {
      final repository = ref.watch(youtubeMusicAccountRepositoryProvider);
      if (repository == null) return const [];
      return repository.fetchSubscribedArtists();
    });

/// Numero de artistas a los que la cuenta esta suscrita; null sin cuenta.
final youtubeSubscribedArtistsCountProvider = FutureProvider<int?>((ref) async {
  if (ref.watch(youtubeMusicAccountRepositoryProvider) == null) return null;
  return (await ref.watch(youtubeSubscribedArtistsProvider.future)).length;
});

final youtubeMusicPlaylistTracksProvider =
    FutureProvider.family<List<YouTubeSearchSuggestion>, String>((
      ref,
      playlistId,
    ) async {
      final repository = ref.watch(youtubeMusicAccountRepositoryProvider);
      // Sin cuenta, las listas publicas (estados de animo, busqueda) se
      // leen del catalogo.
      if (repository == null) {
        return YouTubeMusicCatalogRepository().fetchPlaylistTracks(playlistId);
      }
      return repository.fetchPlaylistTracks(playlistId);
    });

/// Cuenta de YouTube Music conectada con la cookie del navegador.
///
/// La cookie se guarda en la caja de ajustes del dispositivo, sin cifrar: es
/// una prueba interna y no debe llegar a la version de las tiendas.
class YouTubeMusicAccountController extends Notifier<YouTubeMusicCookie?> {
  static const _cookieKey = 'youtube_music_cookie';
  static const _extensionKey = 'youtube_music_extension';

  Box get _box => Hive.box(settingsBoxName);

  @override
  YouTubeMusicCookie? build() {
    // Con la cuenta apagada al compilar, ninguna peticion lleva sesion.
    if (!youtubeAccountAvailable) return null;
    if (kIsWeb) {
      final connected = _box.get(_extensionKey) == true;
      return connected && youtubeExtensionInstalled
          ? YouTubeMusicCookie.extensionSession
          : null;
    }
    final raw = _box.get(_cookieKey);
    return raw is String ? YouTubeMusicCookie.tryParse(raw) : null;
  }

  /// Comprueba la cookie contra YouTube antes de guardarla. Devuelve false si
  /// no trae la cookie de sesion; lanza si YouTube la rechaza.
  Future<bool> connect(String raw) async {
    final cookie = YouTubeMusicCookie.tryParse(raw);
    if (cookie == null) return false;
    await YouTubeMusicAccountRepository(cookie).fetchPlaylists();
    await _changeSession(cookie, () => _box.put(_cookieKey, cookie.header));
    return true;
  }

  /// Conecta la sesion que la extension encontro en el navegador. Lanza si
  /// YouTube la rechaza.
  Future<void> connectExtension() async {
    const session = YouTubeMusicCookie.extensionSession;
    await YouTubeMusicAccountRepository(session).fetchPlaylists();
    await _changeSession(session, () => _box.put(_extensionKey, true));
  }

  /// Cierra la sesion y borra la copia local de la cuenta: otra cuenta no
  /// debe ver las listas de esta.
  Future<void> disconnect() async {
    await _changeSession(null, () async {
      await _box.deleteAll([_cookieKey, _extensionKey]);
      await ref.read(youtubeLibraryProvider.notifier).clear();
    });
  }

  /// Cambia de sesion sin dejar nada de la anterior en la cache.
  Future<void> _changeSession(
    YouTubeMusicCookie? session,
    Future<void> Function() persist,
  ) async {
    final cache = ref.read(jsonCacheProvider);
    // Antes, por si la app se cierra a mitad del cambio.
    await cache.removeTag(youtubeAccountCacheTag);
    await persist();
    // Otra vez, junto con el cambio de estado: lo que se haya pedido mientras
    // tanto con la sesion anterior ya no podra guardarse.
    final forgotten = cache.removeTag(youtubeAccountCacheTag);
    state = session;
    await forgotten;
  }
}

/// Filas del Inicio de la cuenta; vacio sin cuenta. Primero salen las
/// guardadas y se renuevan detras. Si falla (sesion vencida, sin red) el
/// Inicio sigue con lo guardado o solo con sus secciones propias.
final youtubeMusicHomeProvider = FutureProvider<List<YouTubeMusicHomeShelf>>((
  ref,
) {
  final repository = ref.watch(youtubeMusicAccountRepositoryProvider);
  if (repository == null) return const [];
  final saved = YouTubeMusicSavedCatalog(
    ref.watch(jsonCacheProvider),
    isSignedIn: true,
  );
  return ref.savedFirst(saved.home(repository.fetchHome));
});
