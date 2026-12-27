import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';

/// Tarjeta de un album, sencillo o EP.
class YouTubeMusicAlbumCard {
  const YouTubeMusicAlbumCard({
    required this.browseId,
    required this.title,
    required this.subtitle,
    required this.thumbnailUrl,
    this.playlistId,
  });

  /// Id de la pagina del album (`MPREb...`).
  final String browseId;
  final String title;

  /// Año, tipo o artista, tal como lo da YouTube.
  final String subtitle;
  final String thumbnailUrl;

  /// Lista con las canciones (`OLAK5uy...`), si la tarjeta la trae.
  final String? playlistId;
}

/// Fila de albumes de la pagina de un artista («Álbumes», «Sencillos»).
class YouTubeMusicAlbumShelf {
  const YouTubeMusicAlbumShelf({
    required this.title,
    required this.albums,
    this.moreBrowseId,
    this.moreParams,
  });

  final String title;

  /// Los primeros de la fila; el resto se pide con [moreBrowseId].
  final List<YouTubeMusicAlbumCard> albums;

  /// Pagina del boton «Más» de la fila; null si ya se ven todos.
  final String? moreBrowseId;
  final String? moreParams;
}

/// Pagina de un artista de YouTube Music.
class YouTubeMusicArtistPage {
  const YouTubeMusicArtistPage({
    required this.id,
    required this.name,
    required this.description,
    required this.thumbnailUrl,
    required this.subscriberText,
    required this.topSongs,
    required this.albumShelves,
    required this.similarArtists,
    this.songsPlaylistId,
    this.subscriptionChannelId,
    this.subscribed,
  });

  final String id;
  final String name;
  final String description;
  final String thumbnailUrl;

  /// «5,67 K suscriptores»; puede venir vacio.
  final String subscriberText;
  final List<YouTubeSearchSuggestion> topSongs;

  /// Lista completa de las canciones mas escuchadas; [topSongs] solo trae las
  /// primeras.
  final String? songsPlaylistId;
  final List<YouTubeMusicAlbumShelf> albumShelves;
  final List<YouTubeMusicArtist> similarArtists;

  /// Canal al que se suscribe el boton; no siempre es [id].
  final String? subscriptionChannelId;

  /// Si la cuenta conectada lo sigue; null sin cuenta o sin boton.
  final bool? subscribed;
}

/// Pagina de un album con sus canciones en orden.
class YouTubeMusicAlbum {
  const YouTubeMusicAlbum({
    required this.browseId,
    required this.title,
    required this.artist,
    required this.subtitle,
    required this.thumbnailUrl,
    required this.tracks,
    this.artistId,
    this.playlistId,
    this.saved,
  });

  final String browseId;
  final String title;
  final String artist;
  final String? artistId;

  /// «Álbum • 2018 • 7 canciones • 25 minutos».
  final String subtitle;
  final String thumbnailUrl;
  final List<YouTubeSearchSuggestion> tracks;

  /// Lista del album (`OLAK5uy...`); se usa para guardarlo en la cuenta.
  final String? playlistId;

  /// Si esta en la biblioteca de la cuenta; null sin cuenta.
  final bool? saved;
}

/// Boton de «Estados de ánimo y géneros».
class YouTubeMusicMood {
  const YouTubeMusicMood({
    required this.title,
    required this.params,
    this.color,
  });

  final String title;

  /// Parametro de `FEmusic_moods_and_genres_category`.
  final String params;

  /// Color ARGB de la franja del boton, si viene.
  final int? color;
}

/// Grupo de estados de ánimo o de géneros.
class YouTubeMusicMoodSection {
  const YouTubeMusicMoodSection({required this.title, required this.moods});

  final String title;
  final List<YouTubeMusicMood> moods;
}

/// Que busca el filtro de la busqueda.
enum YouTubeMusicSearchFilter { songs, videos, albums, artists, playlists }

/// Resultados de una busqueda filtrada: solo se llena la lista del filtro.
class YouTubeMusicSearchResults {
  const YouTubeMusicSearchResults({
    this.songs = const [],
    this.albums = const [],
    this.artists = const [],
    this.playlists = const [],
  });

  final List<YouTubeSearchSuggestion> songs;
  final List<YouTubeMusicAlbumCard> albums;
  final List<YouTubeMusicArtist> artists;
  final List<YouTubeMusicPlaylist> playlists;

  bool get isEmpty =>
      songs.isEmpty && albums.isEmpty && artists.isEmpty && playlists.isEmpty;
}
