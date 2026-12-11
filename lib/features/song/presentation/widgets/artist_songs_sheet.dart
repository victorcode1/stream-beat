import 'package:flow_music/features/search/presentation/pages/list_search.dart';
import 'package:flow_music/features/youtube_account/presentation/pages/youtube_music_artist_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Abre la pagina del artista de YouTube Music. En web (sin acceso a esa
/// API) muestra la hoja con sus canciones de una busqueda.
Future<void> showArtistSongs(BuildContext context, String artist) async {
  final query = artist.trim();
  if (query.isEmpty) return;
  if (!kIsWeb) return openYouTubeMusicArtist(context, name: query);
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => SizedBox(
      height: MediaQuery.sizeOf(sheetContext).height * 0.85,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    query,
                    style: Theme.of(sheetContext).textTheme.titleLarge,
                  ),
                ),
                CloseButton(onPressed: () => Navigator.of(sheetContext).pop()),
              ],
            ),
          ),
          Expanded(
            // Al elegir otra cancion se cierra la hoja (y la pagina de un
            // archivo descargado, si se abrio desde ahi) para ver la vista de
            // la cancion que empieza a sonar.
            child: SuggestedListSearch(
              searchQuery: query,
              playInPlace: true,
              onSelect: (_) =>
                  Navigator.of(sheetContext).popUntil((route) => route.isFirst),
            ),
          ),
        ],
      ),
    ),
  );
}
