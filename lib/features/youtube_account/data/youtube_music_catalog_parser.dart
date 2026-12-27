import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/search/data/repositories/youtube_music_search_parser.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_json.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';

/// Lee las paginas publicas del catalogo de YouTube Music: artistas,
/// albumes, estados de animo, novedades, relacionados y busqueda filtrada.
class YouTubeMusicCatalogParser {
  const YouTubeMusicCatalogParser();

  static const _trackParser = YouTubeMusicSearchParser();
  static const _libraryParser = YouTubeMusicLibraryParser();
  static const _maxResults = 1 << 20;

  /// Pagina de artista (`browse` con un id `UC...`).
  YouTubeMusicArtistPage parseArtist(Object? data, String id) {
    final header =
        ytFirst(data, 'musicImmersiveHeaderRenderer') ??
        ytFirst(data, 'musicVisualHeaderRenderer') ??
        const {};
    final button = ytFirst(header, 'subscribeButtonRenderer');
    final channelId = button?['channelId'];
    final subscribed = button?['subscribed'];

    final topSongs = <YouTubeSearchSuggestion>[];
    final albumShelves = <YouTubeMusicAlbumShelf>[];
    final similar = <YouTubeMusicArtist>[];
    String? songsPlaylistId;
    for (final section in _sections(data)) {
      final shelf = section['musicShelfRenderer'];
      if (shelf is Map && topSongs.isEmpty) {
        topSongs.addAll(
          _trackParser.parseSuggestions(shelf, limit: _maxResults),
        );
        final more = ytBrowseId(shelf['bottomEndpoint']);
        if (more != null && more.startsWith('VL')) {
          songsPlaylistId = more.substring(2);
        }
        continue;
      }
      final carousel = section['musicCarouselShelfRenderer'];
      if (carousel is! Map) continue;
      final shelfHeader = ytPath(carousel, const [
        'header',
        'musicCarouselShelfBasicHeaderRenderer',
      ]);
      final title = ytText(ytPath(shelfHeader, const ['title']));
      final cards = ytCollect(carousel['contents'], 'musicTwoRowItemRenderer');
      final albums = [for (final card in cards) ?_albumCard(card)];
      if (albums.isNotEmpty) {
        final more = ytPath(shelfHeader, const [
          'moreContentButton',
          'buttonRenderer',
          'navigationEndpoint',
        ]);
        final params = ytPath(more, const ['browseEndpoint', 'params']);
        albumShelves.add(
          YouTubeMusicAlbumShelf(
            title: title,
            albums: albums,
            moreBrowseId: ytBrowseId(more),
            moreParams: params is String ? params : null,
          ),
        );
        continue;
      }
      final artists = [for (final card in cards) ?_artistCard(card)];
      if (artists.isNotEmpty && similar.isEmpty) similar.addAll(artists);
    }

    return YouTubeMusicArtistPage(
      id: id,
      name: ytText(header['title']),
      description: ytText(header['description']),
      thumbnailUrl: ytThumbnail(header['thumbnail']),
      subscriberText: ytText(
        button?['longSubscriberCountText'] ?? button?['subscriberCountText'],
      ),
      topSongs: List.unmodifiable(topSongs),
      songsPlaylistId: songsPlaylistId,
      albumShelves: List.unmodifiable(albumShelves),
      similarArtists: List.unmodifiable(similar),
      subscriptionChannelId: channelId is String && channelId.isNotEmpty
          ? channelId
          : null,
      subscribed: subscribed is bool && channelId is String ? subscribed : null,
    );
  }

  /// Pagina de album (`browse` con un id `MPREb...`).
  YouTubeMusicAlbum parseAlbum(Object? data, String browseId) {
    final header =
        ytFirst(data, 'musicResponsiveHeaderRenderer') ??
        ytFirst(data, 'musicDetailHeaderRenderer') ??
        const {};
    final artistRuns = ytRuns(header['straplineTextOne']);
    final artist = ytText(header['straplineTextOne']);
    final artistId = artistRuns
        .map((run) => ytBrowseId(run['navigationEndpoint']))
        .whereType<String>()
        .where((id) => id.startsWith('UC'))
        .firstOrNull;
    final subtitle = [
      ytText(header['subtitle']),
      ytText(header['secondSubtitle']),
    ].where((part) => part.isNotEmpty).join(' • ');
    final toggle = ytFirst(header['buttons'], 'toggleButtonRenderer');
    final saved = toggle?['isToggled'];
    // Sin cuenta el boton de guardar abre «Iniciar sesión».
    final canSave = ytFirst(toggle, 'signInEndpoint') == null;

    final tracks = [
      for (final song in _trackParser.parseSuggestions(
        ytFirst(data, 'musicShelfRenderer'),
        limit: _maxResults,
      ))
        song.channelTitle.isEmpty
            ? YouTubeSearchSuggestion(
                videoId: song.videoId,
                displayText: song.displayText,
                channelTitle: artist,
                thumbnailUrl: song.thumbnailUrl,
                duration: song.duration,
              )
            : song,
    ];

    return YouTubeMusicAlbum(
      browseId: browseId,
      title: ytText(header['title']),
      artist: artist,
      artistId: artistId,
      subtitle: subtitle,
      thumbnailUrl: ytThumbnail(header['thumbnail']),
      tracks: List.unmodifiable(tracks),
      playlistId: ytPlayPlaylistId(header['buttons']) ?? _tracksPlaylist(data),
      saved: saved is bool && canSave ? saved : null,
    );
  }

  /// Grupos de `FEmusic_moods_and_genres`.
  List<YouTubeMusicMoodSection> parseMoods(Object? data) {
    final sections = <YouTubeMusicMoodSection>[];
    for (final grid in ytCollect(data, 'gridRenderer')) {
      final title = ytText(
        ytPath(grid, const ['header', 'gridHeaderRenderer', 'title']),
      );
      final moods = <YouTubeMusicMood>[];
      for (final button in ytCollect(
        grid['items'],
        'musicNavigationButtonRenderer',
      )) {
        final params = ytPath(button, const [
          'clickCommand',
          'browseEndpoint',
          'params',
        ]);
        final color = ytPath(button, const ['solid', 'leftStripeColor']);
        final name = ytText(button['buttonText']);
        if (params is! String || name.isEmpty) continue;
        moods.add(
          YouTubeMusicMood(
            title: name,
            params: params,
            color: color is int ? color : null,
          ),
        );
      }
      if (moods.isNotEmpty) {
        sections.add(
          YouTubeMusicMoodSection(
            title: title,
            moods: List.unmodifiable(moods),
          ),
        );
      }
    }
    return List.unmodifiable(sections);
  }

  /// Filas de listas de un estado de animo o genero.
  List<YouTubeMusicHomeShelf> parseMoodCategory(Object? data) {
    return _libraryParser.parseHome(data).items;
  }

  /// Albumes de `FEmusic_new_releases_albums`.
  List<YouTubeMusicAlbumCard> parseNewReleases(Object? data) {
    final albums = <YouTubeMusicAlbumCard>[];
    final seen = <String>{};
    for (final card in ytCollect(data, 'musicTwoRowItemRenderer')) {
      final album = _albumCard(card);
      if (album != null && seen.add(album.browseId)) albums.add(album);
    }
    return List.unmodifiable(albums);
  }

  /// Pagina de «Más» de una fila de albumes, o una continuacion suya.
  YouTubeMusicPage<YouTubeMusicAlbumCard> parseAlbumGrid(Object? data) {
    final token =
        ytFirst(data, 'nextContinuationData')?['continuation'] ??
        ytFirst(data, 'continuationCommand')?['token'];
    return YouTubeMusicPage(
      parseNewReleases(data),
      token is String && token.isNotEmpty ? token : null,
    );
  }

  /// `browseId` de la pestaña «Relacionado» de la respuesta de `next`.
  String? relatedBrowseId(Object? data) {
    for (final tab in ytCollect(data, 'tabRenderer')) {
      final endpoint = tab['endpoint'];
      final pageType = ytPath(endpoint, const [
        'browseEndpoint',
        'browseEndpointContextSupportedConfigs',
        'browseEndpointContextMusicConfig',
        'pageType',
      ]);
      if (pageType == 'MUSIC_PAGE_TYPE_TRACK_RELATED') {
        return ytBrowseId(endpoint);
      }
    }
    return null;
  }

  /// Canciones de la pestaña «Relacionado», sin repetidas.
  List<YouTubeSearchSuggestion> parseRelated(Object? data, String videoId) {
    final songs = <YouTubeSearchSuggestion>[];
    final seen = <String>{videoId};
    for (final shelf in _libraryParser.parseHome(data).items) {
      for (final song in shelf.songs) {
        if (seen.add(song.videoId)) songs.add(song);
      }
    }
    return List.unmodifiable(songs);
  }

  /// Textos sugeridos de `music/get_search_suggestions`.
  List<String> parseSearchSuggestions(Object? data, {int limit = 8}) {
    final suggestions = <String>[];
    for (final item in ytCollect(data, 'searchSuggestionRenderer')) {
      final text = ytText(item['suggestion']);
      if (text.isNotEmpty && !suggestions.contains(text)) {
        suggestions.add(text);
      }
      if (suggestions.length >= limit) break;
    }
    return List.unmodifiable(suggestions);
  }

  /// Resultados de `search` con el filtro [filter].
  YouTubeMusicSearchResults parseSearch(
    Object? data,
    YouTubeMusicSearchFilter filter,
  ) {
    switch (filter) {
      case YouTubeMusicSearchFilter.songs:
      case YouTubeMusicSearchFilter.videos:
        return YouTubeMusicSearchResults(
          songs: _trackParser.parseSuggestions(data, limit: 40),
        );
      case YouTubeMusicSearchFilter.albums:
        return YouTubeMusicSearchResults(
          albums: [for (final row in _rows(data)) ?_albumRow(row)],
        );
      case YouTubeMusicSearchFilter.artists:
        return YouTubeMusicSearchResults(
          artists: [for (final row in _rows(data)) ?_artistRow(row)],
        );
      case YouTubeMusicSearchFilter.playlists:
        return YouTubeMusicSearchResults(
          playlists: [for (final row in _rows(data)) ?_playlistRow(row)],
        );
    }
  }

  /// Id del primer artista de una busqueda de artistas; prefiere el que se
  /// llama exactamente [name].
  String? pickArtistId(Object? data, String name) {
    final artists = parseSearch(data, YouTubeMusicSearchFilter.artists).artists;
    final wanted = name.trim().toLowerCase();
    return (artists
                .where((artist) => artist.name.toLowerCase() == wanted)
                .firstOrNull ??
            artists.firstOrNull)
        ?.id;
  }

  Iterable<Map<Object?, Object?>> _sections(Object? data) sync* {
    final list = ytFirst(data, 'sectionListRenderer')?['contents'];
    if (list is! List) return;
    yield* list.whereType<Map<Object?, Object?>>();
  }

  Iterable<Map<Object?, Object?>> _rows(Object? data) {
    return ytCollect(data, 'musicResponsiveListItemRenderer');
  }

  String? _tracksPlaylist(Object? data) {
    for (final watch in ytCollect(
      ytFirst(data, 'musicShelfRenderer'),
      'watchEndpoint',
    )) {
      final id = watch['playlistId'];
      if (id is String && id.isNotEmpty) return id;
    }
    return null;
  }

  YouTubeMusicAlbumCard? _albumCard(Map<Object?, Object?> card) {
    final browseId =
        ytBrowseId(card['navigationEndpoint']) ??
        ytBrowseId(ytRuns(card['title']).firstOrNull?['navigationEndpoint']);
    final title = ytText(card['title']);
    if (browseId == null || !browseId.startsWith('MPRE') || title.isEmpty) {
      return null;
    }
    return YouTubeMusicAlbumCard(
      browseId: browseId,
      title: title,
      subtitle: ytText(card['subtitle']),
      thumbnailUrl: ytThumbnail(card['thumbnailRenderer']),
      playlistId: ytPlayPlaylistId(card['thumbnailOverlay']),
    );
  }

  YouTubeMusicArtist? _artistCard(Map<Object?, Object?> card) {
    final id = ytBrowseId(card['navigationEndpoint']);
    final name = ytText(card['title']);
    if (id == null || !id.startsWith('UC') || name.isEmpty) return null;
    return YouTubeMusicArtist(
      id: id,
      name: name,
      subtitle: ytText(card['subtitle']),
      thumbnailUrl: ytThumbnail(card['thumbnailRenderer']),
    );
  }

  /// Texto de la columna [index] de una fila de resultados.
  String _column(Map<Object?, Object?> row, int index) {
    final columns = row['flexColumns'];
    if (columns is! List || columns.length <= index) return '';
    return ytText(
      ytPath(columns[index], const [
        'musicResponsiveListItemFlexColumnRenderer',
        'text',
      ]),
    );
  }

  /// La segunda columna empieza con el tipo («Álbum • Bad Bunny • 2022»);
  /// el filtro ya lo dice.
  String _detail(Map<Object?, Object?> row) {
    final parts = _column(row, 1).split(' • ');
    return (parts.length > 1 ? parts.skip(1) : parts).join(' • ');
  }

  YouTubeMusicAlbumCard? _albumRow(Map<Object?, Object?> row) {
    final browseId = ytBrowseId(row['navigationEndpoint']);
    final title = _column(row, 0);
    if (browseId == null || !browseId.startsWith('MPRE') || title.isEmpty) {
      return null;
    }
    return YouTubeMusicAlbumCard(
      browseId: browseId,
      title: title,
      subtitle: _detail(row),
      thumbnailUrl: ytThumbnail(row['thumbnail']),
      playlistId: ytPlayPlaylistId(row['overlay']),
    );
  }

  YouTubeMusicArtist? _artistRow(Map<Object?, Object?> row) {
    final id = ytBrowseId(row['navigationEndpoint']);
    final name = _column(row, 0);
    if (id == null || !id.startsWith('UC') || name.isEmpty) return null;
    return YouTubeMusicArtist(
      id: id,
      name: name,
      subtitle: _detail(row),
      thumbnailUrl: ytThumbnail(row['thumbnail']),
    );
  }

  YouTubeMusicPlaylist? _playlistRow(Map<Object?, Object?> row) {
    final browseId = ytBrowseId(row['navigationEndpoint']);
    final title = _column(row, 0);
    if (browseId == null || !browseId.startsWith('VL') || title.isEmpty) {
      return null;
    }
    return YouTubeMusicPlaylist(
      id: browseId.substring(2),
      title: title,
      subtitle: _column(row, 1),
      thumbnailUrl: ytThumbnail(row['thumbnail']),
    );
  }
}
