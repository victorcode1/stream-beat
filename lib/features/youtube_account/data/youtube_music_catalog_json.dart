import 'package:flow_music/core/cache/storable_url.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion_json.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';

// Formato propio de la cache. Leer lanza si los datos no tienen la forma
// esperada. Al cambiarlo hay que subir la version en
// `youtube_music_saved_catalog.dart`.

typedef _Json = Map<String, dynamic>;

List<T> _listFromJson<T>(Object? json, T Function(Object? item) read) =>
    List.unmodifiable((json as List).map(read));

Map<String, Object?> _albumCardToJson(YouTubeMusicAlbumCard card) => {
  'id': card.browseId,
  'title': card.title,
  'subtitle': card.subtitle,
  'image': storableArtworkUrl(card.thumbnailUrl),
  'playlist': card.playlistId,
};

YouTubeMusicAlbumCard _albumCardFromJson(Object? json) {
  final data = json as _Json;
  return YouTubeMusicAlbumCard(
    browseId: data['id'] as String,
    title: data['title'] as String,
    subtitle: data['subtitle'] as String,
    thumbnailUrl: data['image'] as String? ?? '',
    playlistId: data['playlist'] as String?,
  );
}

Map<String, Object?> _artistToJson(YouTubeMusicArtist artist) => {
  'id': artist.id,
  'name': artist.name,
  'subtitle': artist.subtitle,
  'image': storableArtworkUrl(artist.thumbnailUrl),
};

YouTubeMusicArtist _artistFromJson(Object? json) {
  final data = json as _Json;
  return YouTubeMusicArtist(
    id: data['id'] as String,
    name: data['name'] as String,
    subtitle: data['subtitle'] as String,
    thumbnailUrl: data['image'] as String? ?? '',
  );
}

Map<String, Object?> _playlistToJson(YouTubeMusicPlaylist playlist) => {
  'id': playlist.id,
  'title': playlist.title,
  'subtitle': playlist.subtitle,
  'image': storableArtworkUrl(playlist.thumbnailUrl),
};

YouTubeMusicPlaylist _playlistFromJson(Object? json) {
  final data = json as _Json;
  return YouTubeMusicPlaylist(
    id: data['id'] as String,
    title: data['title'] as String,
    subtitle: data['subtitle'] as String,
    thumbnailUrl: data['image'] as String? ?? '',
  );
}

Map<String, Object?> _albumShelfToJson(YouTubeMusicAlbumShelf shelf) => {
  'title': shelf.title,
  'albums': [for (final album in shelf.albums) _albumCardToJson(album)],
  'moreId': shelf.moreBrowseId,
  'moreParams': shelf.moreParams,
};

YouTubeMusicAlbumShelf _albumShelfFromJson(Object? json) {
  final data = json as _Json;
  return YouTubeMusicAlbumShelf(
    title: data['title'] as String,
    albums: _listFromJson(data['albums'], _albumCardFromJson),
    moreBrowseId: data['moreId'] as String?,
    moreParams: data['moreParams'] as String?,
  );
}

Map<String, Object?> artistPageToJson(YouTubeMusicArtistPage page) => {
  'id': page.id,
  'name': page.name,
  'description': page.description,
  'image': storableArtworkUrl(page.thumbnailUrl),
  'subscribers': page.subscriberText,
  'songs': suggestionsToJson(page.topSongs),
  'songsPlaylist': page.songsPlaylistId,
  'shelves': [for (final shelf in page.albumShelves) _albumShelfToJson(shelf)],
  'similar': [for (final artist in page.similarArtists) _artistToJson(artist)],
  'channel': page.subscriptionChannelId,
  'subscribed': page.subscribed,
};

YouTubeMusicArtistPage artistPageFromJson(Object? json) {
  final data = json as _Json;
  return YouTubeMusicArtistPage(
    id: data['id'] as String,
    name: data['name'] as String,
    description: data['description'] as String,
    thumbnailUrl: data['image'] as String? ?? '',
    subscriberText: data['subscribers'] as String,
    topSongs: suggestionsFromJson(data['songs']),
    songsPlaylistId: data['songsPlaylist'] as String?,
    albumShelves: _listFromJson(data['shelves'], _albumShelfFromJson),
    similarArtists: _listFromJson(data['similar'], _artistFromJson),
    subscriptionChannelId: data['channel'] as String?,
    subscribed: data['subscribed'] as bool?,
  );
}

Map<String, Object?> albumToJson(YouTubeMusicAlbum album) => {
  'id': album.browseId,
  'title': album.title,
  'artist': album.artist,
  'artistId': album.artistId,
  'subtitle': album.subtitle,
  'image': storableArtworkUrl(album.thumbnailUrl),
  'songs': suggestionsToJson(album.tracks),
  'playlist': album.playlistId,
  'saved': album.saved,
};

YouTubeMusicAlbum albumFromJson(Object? json) {
  final data = json as _Json;
  return YouTubeMusicAlbum(
    browseId: data['id'] as String,
    title: data['title'] as String,
    artist: data['artist'] as String,
    artistId: data['artistId'] as String?,
    subtitle: data['subtitle'] as String,
    thumbnailUrl: data['image'] as String? ?? '',
    tracks: suggestionsFromJson(data['songs']),
    playlistId: data['playlist'] as String?,
    saved: data['saved'] as bool?,
  );
}

Map<String, Object?> searchResultsToJson(YouTubeMusicSearchResults results) => {
  'songs': suggestionsToJson(results.songs),
  'albums': [for (final album in results.albums) _albumCardToJson(album)],
  'artists': [for (final artist in results.artists) _artistToJson(artist)],
  'playlists': [for (final list in results.playlists) _playlistToJson(list)],
};

YouTubeMusicSearchResults searchResultsFromJson(Object? json) {
  final data = json as _Json;
  return YouTubeMusicSearchResults(
    songs: suggestionsFromJson(data['songs']),
    albums: _listFromJson(data['albums'], _albumCardFromJson),
    artists: _listFromJson(data['artists'], _artistFromJson),
    playlists: _listFromJson(data['playlists'], _playlistFromJson),
  );
}

List<Object?> homeShelvesToJson(List<YouTubeMusicHomeShelf> shelves) => [
  for (final shelf in shelves)
    {
      'title': shelf.title,
      'items': [for (final item in shelf.items) _homeItemToJson(item)],
    },
];

List<YouTubeMusicHomeShelf> homeShelvesFromJson(Object? json) =>
    _listFromJson(json, (shelf) {
      final data = shelf as _Json;
      return YouTubeMusicHomeShelf(
        title: data['title'] as String,
        items: _listFromJson(data['items'], _homeItemFromJson),
      );
    });

Map<String, Object?> _homeItemToJson(YouTubeMusicHomeItem item) {
  final song = item.song;
  return song != null
      ? {'song': suggestionToJson(song)}
      : {'playlist': _playlistToJson(item.playlist!)};
}

YouTubeMusicHomeItem _homeItemFromJson(Object? json) {
  final data = json as _Json;
  final song = data['song'];
  return song != null
      ? YouTubeMusicHomeItem.song(suggestionFromJson(song))
      : YouTubeMusicHomeItem.playlist(_playlistFromJson(data['playlist']));
}
