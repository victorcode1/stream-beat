import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_repository.dart';
import 'package:flutter/foundation.dart';

/// Reune las canciones de un artista: las mas escuchadas y despues las de sus
/// albumes, sencillos y EP, sin repetir.
///
/// Solo pide listas de canciones, pocas a la vez. Una lista que falla se
/// omite; las que cargaron se recuerdan para no volver a pedirlas.
class ArtistDiscography {
  ArtistDiscography(
    this._catalog, {
    this.requestTimeout = const Duration(seconds: 20),
  });

  static const _parallelAlbums = 3;
  static const _maxRemembered = 200;

  final YouTubeMusicCatalogRepository _catalog;
  final Duration requestTimeout;
  final Map<String, List<Object>> _remembered = {};

  /// Todo lo que sigue a `artist.topSongs`, por tandas.
  ///
  /// Emite tambien las tandas vacias: cancelar la suscripcion detiene las
  /// peticiones en la siguiente emision. Si alguna lista fallo, termina con un
  /// [IncompleteDiscography]: pedirla de nuevo trae solo lo que falto.
  Stream<List<YouTubeSearchSuggestion>> songsAfterTop(
    YouTubeMusicArtistPage artist,
  ) async* {
    final known = _KnownSongs()..takeNew(artist.topSongs);
    var isComplete = true;
    List<T>? checked<T>(List<T>? loaded) {
      if (loaded == null) isComplete = false;
      return loaded;
    }

    final playlistId = artist.songsPlaylistId;
    if (playlistId != null) {
      final popular = await _load(
        playlistId,
        () => _catalog.fetchPlaylistTracks(playlistId),
      );
      yield known.takeNew(checked(popular) ?? const []);
    }

    final (albums, hasAllAlbums) = await _albumsOf(artist);
    if (!hasAllAlbums) isComplete = false;
    yield const [];

    // La lista de mas escuchadas ya suele traer casi todos los sencillos:
    // solo se abren los que aportan algo.
    bool isMissing(YouTubeMusicAlbumCard album) =>
        !_isSingle(album) || !known.hasTitle(album.title);
    var pending = albums.where(isMissing).toList();
    while (pending.isNotEmpty) {
      final loaded = await Future.wait([
        for (final album in pending.take(_parallelAlbums))
          _load(album.browseId, () => _tracksOf(album.browseId)),
      ]);
      yield [
        for (final tracks in loaded)
          ...known.takeNew(checked(tracks) ?? const []),
      ];
      pending = pending.skip(_parallelAlbums).where(isMissing).toList();
    }
    if (!isComplete) throw const IncompleteDiscography();
  }

  /// Albumes del artista, y si se cargaron todas sus listas.
  Future<(List<YouTubeMusicAlbumCard>, bool)> _albumsOf(
    YouTubeMusicArtistPage artist,
  ) async {
    final shelves = await Future.wait([
      for (final shelf in artist.albumShelves)
        _load(
          '${shelf.moreBrowseId}|${shelf.moreParams}|'
          '${shelf.albums.firstOrNull?.browseId}',
          () => _catalog.fetchShelfAlbums(shelf),
        ).then((albums) => (albums ?? shelf.albums, albums != null)),
    ]);
    final seen = <String>{};
    return (
      [
        for (final (albums, _) in shelves)
          for (final album in albums)
            if (seen.add(album.browseId)) album,
      ],
      shelves.every((shelf) => shelf.$2),
    );
  }

  Future<List<YouTubeSearchSuggestion>> _tracksOf(String browseId) async =>
      (await _catalog.fetchAlbum(browseId)).tracks;

  /// Lista guardada o recien pedida; null si falla.
  Future<List<T>?> _load<T extends Object>(
    String key,
    Future<List<T>> Function() request,
  ) async {
    final remembered = _remembered[key];
    if (remembered is List<T>) return remembered;
    try {
      final loaded = await request().timeout(requestTimeout);
      if (_remembered.length >= _maxRemembered) _remembered.clear();
      return _remembered[key] = loaded;
    } catch (error) {
      debugPrint('Artist discography skipped $key: $error');
      return null;
    }
  }

  /// YouTube pone el tipo al principio: «Single • 2026».
  static bool _isSingle(YouTubeMusicAlbumCard album) => RegExp(
    r'^(single|sencillo)\b',
    caseSensitive: false,
  ).hasMatch(album.subtitle);
}

/// Alguna lista del artista no cargo (p. ej. sin red).
class IncompleteDiscography implements Exception {
  const IncompleteDiscography();

  @override
  String toString() => 'Some lists of the artist could not be loaded';
}

/// Canciones ya entregadas. La misma cancion aparece con otro id en la lista
/// de mas escuchadas (el video) y en el album (el audio).
class _KnownSongs {
  static const _sameSongTolerance = Duration(seconds: 60);

  final Set<String> _ids = {};
  final Map<String, List<Duration?>> _durations = {};

  bool hasTitle(String title) => _durations.containsKey(_titleKey(title));

  List<YouTubeSearchSuggestion> takeNew(List<YouTubeSearchSuggestion> songs) {
    return [
      for (final song in songs)
        if (_take(song)) song,
    ];
  }

  bool _take(YouTubeSearchSuggestion song) {
    if (song.videoId.isEmpty || !_ids.add(song.videoId)) return false;
    final key = _titleKey(song.displayText);
    if (key.isEmpty) return true;
    final durations = _durations.putIfAbsent(key, () => []);
    if (durations.any((other) => _isClose(other, song.duration))) return false;
    durations.add(song.duration);
    return true;
  }

  /// Dos «Intro» de albumes distintos comparten titulo pero no duracion.
  static bool _isClose(Duration? a, Duration? b) =>
      a == null || b == null || (a - b).abs() <= _sameSongTolerance;

  static final _credits = RegExp(
    r'[(\[]\s*(?:'
    r'(?:con|feat|ft|featuring|with|prod)\b|'
    r'(?:official|oficial|music video|v[ií]deo|audio|lyrics?|letra|visualizer|'
    r'bonus track)\b(?![^)\]]*\b(?:remix|live|vivo|versi[oó]n)\b)'
    r')[^)\]]*[)\]]',
    caseSensitive: false,
  );
  static final _trailingFeature = RegExp(
    r'\s(?:feat|ft)\.?\s.*$',
    caseSensitive: false,
  );
  static final _symbols = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  /// Titulo sin invitados ni «(Video Oficial)». Conserva «Remix», «En Vivo»
  /// o «Deluxe»: son grabaciones distintas.
  static String _titleKey(String title) => title
      .replaceAll(_credits, ' ')
      .replaceAll(_trailingFeature, ' ')
      .toLowerCase()
      .replaceAll(_symbols, ' ')
      .trim();
}
