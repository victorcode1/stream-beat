import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/search/presentation/pages/list_search.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_catalog_providers.dart';
import 'package:flow_music/features/youtube_account/presentation/pages/youtube_music_album_page.dart';
import 'package:flow_music/features/youtube_account/presentation/pages/youtube_music_artist_page.dart';
import 'package:flow_music/features/youtube_account/presentation/pages/youtube_music_playlist_page.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_song_tile.dart';
import 'package:flow_music/shared/widgets/song_row.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Sugerencias de YouTube Music para lo que se esta escribiendo. Tocar una
/// la busca; la flecha la copia al campo para seguir escribiendo.
class SearchQuerySuggestions extends ConsumerWidget {
  const SearchQuerySuggestions({
    super.key,
    required this.query,
    required this.onSearch,
    required this.onFill,
    this.maxItems = 4,
  });

  final String query;
  final ValueChanged<String> onSearch;
  final ValueChanged<String> onFill;
  final int maxItems;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = query.trim();
    if (kIsWeb || text.isEmpty) return const SizedBox.shrink();
    final suggestions =
        ref.watch(youtubeMusicSearchSuggestionsProvider(text)).value ??
        const <String>[];
    final shown = suggestions
        .where((suggestion) => suggestion.toLowerCase() != text.toLowerCase())
        .take(maxItems)
        .toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final suggestion in shown)
          ListTile(
            dense: true,
            leading: const Icon(Icons.search_rounded),
            title: Text(
              suggestion,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            onTap: () => onSearch(suggestion),
            trailing: IconButton(
              tooltip: suggestion,
              icon: const Icon(Icons.north_west_rounded),
              onPressed: () => onFill(suggestion),
            ),
          ),
        const Divider(height: 1),
      ],
    );
  }
}

/// Resultados con filtros de YouTube Music: «Todo» es la busqueda de
/// siempre; los demas piden solo canciones, videos, albumes, artistas o
/// listas.
class FilteredSearchResults extends StatefulWidget {
  const FilteredSearchResults({
    super.key,
    required this.query,
    required this.onSelect,
    this.all,
  });

  final String query;

  /// Vista de «Todo»; por defecto la lista de resultados de siempre. En
  /// escritorio se pasa la vista a dos columnas.
  final Widget? all;

  /// Al elegir una cancion en «Todo» (cierra el buscador).
  final VoidCallback onSelect;

  @override
  State<FilteredSearchResults> createState() => _FilteredSearchResultsState();
}

class _FilteredSearchResultsState extends State<FilteredSearchResults> {
  YouTubeMusicSearchFilter? _filter;

  static String _label(YouTubeMusicSearchFilter? filter) => switch (filter) {
    null => LocaleKeys.search_filter_all.tr(),
    YouTubeMusicSearchFilter.songs => LocaleKeys.search_filter_songs.tr(),
    YouTubeMusicSearchFilter.videos => LocaleKeys.search_filter_videos.tr(),
    YouTubeMusicSearchFilter.albums => LocaleKeys.search_filter_albums.tr(),
    YouTubeMusicSearchFilter.artists => LocaleKeys.search_filter_artists.tr(),
    YouTubeMusicSearchFilter.playlists =>
      LocaleKeys.search_filter_playlists.tr(),
  };

  @override
  Widget build(BuildContext context) {
    final filter = _filter;
    final all =
        widget.all ??
        SuggestedListSearch(
          searchQuery: widget.query,
          onSelect: (_) => widget.onSelect(),
        );
    if (kIsWeb) return all;
    return Column(
      children: [
        SizedBox(
          height: 52,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            children: [
              for (final option in [null, ...YouTubeMusicSearchFilter.values])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(_label(option)),
                    selected: option == filter,
                    onSelected: (_) => setState(() => _filter = option),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: filter == null
              ? all
              : _FilteredList(query: widget.query, filter: filter),
        ),
      ],
    );
  }
}

class _FilteredList extends ConsumerWidget {
  const _FilteredList({required this.query, required this.filter});

  final String query;
  final YouTubeMusicSearchFilter filter;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = youtubeMusicFilteredSearchProvider((query, filter));
    return ref
        .watch(provider)
        .when(
          loading: () => const Center(
            child: CircularProgressIndicator.adaptive(strokeWidth: 2),
          ),
          error: (_, _) => YouTubeMusicLoadError(
            message: LocaleKeys.yt_load_error.tr(),
            retryLabel: LocaleKeys.retry.tr(),
            onRetry: () => ref.invalidate(provider),
          ),
          data: (results) {
            if (results.isEmpty) {
              return Center(child: Text(LocaleKeys.no_results.tr()));
            }
            final rows = _rows(context, results);
            return ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: rows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) => rows[index],
            );
          },
        );
  }

  List<Widget> _rows(BuildContext context, YouTubeMusicSearchResults results) {
    final colors = Theme.of(context).colorScheme;
    final chevron = Icon(
      Icons.chevron_right_rounded,
      color: colors.onSurfaceVariant,
    );
    const padding = EdgeInsets.symmetric(horizontal: 4, vertical: 6);
    return [
      for (var i = 0; i < results.songs.length; i++)
        YouTubeMusicSongTile(songs: results.songs, index: i),
      for (final album in results.albums)
        SongRow(
          title: album.title,
          subtitle: album.subtitle,
          artworkUrl: album.thumbnailUrl,
          padding: padding,
          trailing: chevron,
          onTap: () => openYouTubeMusicAlbum(context, album),
        ),
      for (final artist in results.artists)
        SongRow(
          title: artist.name,
          subtitle: artist.subtitle,
          artworkUrl: artist.thumbnailUrl,
          padding: padding,
          trailing: chevron,
          onTap: () => openYouTubeMusicArtist(
            context,
            name: artist.name,
            channelId: artist.id,
          ),
        ),
      for (final playlist in results.playlists)
        SongRow(
          title: playlist.title,
          subtitle: playlist.subtitle,
          artworkUrl: playlist.thumbnailUrl,
          padding: padding,
          trailing: chevron,
          onTap: () => Navigator.of(context, rootNavigator: true).push(
            MaterialPageRoute<void>(
              builder: (_) => YouTubeMusicPlaylistPage(playlist: playlist),
            ),
          ),
        ),
    ];
  }
}
