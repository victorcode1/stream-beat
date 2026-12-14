import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/core/utils/search_text_normalizer.dart';
import 'package:flow_music/features/library/presentation/widgets/library_empty_card.dart';
import 'package:flow_music/features/library/presentation/widgets/library_section_header.dart';
import 'package:flow_music/features/song_recognition/data/recognized_songs_repository.dart';
import 'package:flow_music/features/song_recognition/presentation/controllers/recognized_songs_controller.dart';
import 'package:flow_music/features/song_recognition/presentation/widgets/song_recognition_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Abre la cancion en Apple Music; sin enlace, copia "Titulo - Artista"
/// para buscarla en otra app.
Future<void> openRecognizedSong(
  BuildContext context,
  RecognizedSongEntry entry,
) async {
  final song = entry.song;
  if (song.appleMusicUrl.isNotEmpty) {
    await openRecognizedSongLink(song);
    return;
  }
  await copyRecognizedSong(context, entry);
}

Future<void> copyRecognizedSong(
  BuildContext context,
  RecognizedSongEntry entry,
) async {
  final song = entry.song;
  final text = [song.title, song.artist].where((s) => s.isNotEmpty).join(' - ');
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(content: Text(LocaleKeys.recognized_song_copied.tr())),
  );
}

List<RecognizedSongEntry> filterRecognizedSongs(
  List<RecognizedSongEntry> entries,
  String query,
) {
  if (query.trim().isEmpty) return entries;
  return entries
      .where(
        (entry) =>
            searchTextContains(entry.song.title, query) ||
            searchTextContains(entry.song.artist, query) ||
            searchTextContains(entry.stationName, query),
      )
      .toList(growable: false);
}

/// Seccion "Canciones encontradas" de la Biblioteca: las ultimas y un
/// acceso a la lista completa.
class RecognizedSongsSection extends ConsumerWidget {
  const RecognizedSongsSection({
    super.key,
    required this.index,
    this.query = '',
  });

  static const previewCount = 5;

  final int index;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final entries = filterRecognizedSongs(
      ref.watch(recognizedSongsControllerProvider),
      query,
    );
    final isFiltering = query.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LibrarySectionHeader(
          title: LocaleKeys.recognized_songs.tr(),
          index: index,
          trailing: entries.length > previewCount
              ? TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const RecognizedSongsPage(),
                    ),
                  ),
                  child: Text(LocaleKeys.see_all.tr()),
                )
              : null,
        ),
        const SizedBox(height: 12),
        if (entries.isEmpty)
          LibraryEmptyCard(
            icon: Icons.graphic_eq_rounded,
            message:
                (isFiltering
                        ? LocaleKeys.no_results
                        : LocaleKeys.no_recognized_songs)
                    .tr(),
            colors: colors,
          )
        else
          for (final entry in entries.take(previewCount))
            RecognizedSongTile(entry: entry),
      ],
    );
  }
}

/// Lista completa de canciones reconocidas.
class RecognizedSongsPage extends ConsumerWidget {
  const RecognizedSongsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(recognizedSongsControllerProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(LocaleKeys.recognized_songs.tr()),
        actions: [
          if (entries.isNotEmpty)
            IconButton(
              tooltip: LocaleKeys.clear.tr(),
              icon: const Icon(Icons.delete_sweep_rounded),
              onPressed: () => _confirmClear(context, ref),
            ),
        ],
      ),
      body: entries.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  LocaleKeys.no_recognized_songs.tr(),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: entries.length,
              itemBuilder: (context, index) =>
                  RecognizedSongTile(entry: entries[index]),
            ),
    );
  }

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(LocaleKeys.clear_recognized_songs_confirm.tr()),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(LocaleKeys.cancel.tr()),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(LocaleKeys.delete.tr()),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(recognizedSongsControllerProvider.notifier).clear();
    }
  }
}

/// Fila de una cancion reconocida: tocarla la abre en Apple Music.
class RecognizedSongTile extends ConsumerWidget {
  const RecognizedSongTile({super.key, required this.entry});

  final RecognizedSongEntry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final song = entry.song;
    final where = entry.stationName.isEmpty
        ? LocaleKeys.recognized_with_microphone.tr()
        : LocaleKeys.recognized_on_station.tr(args: [entry.stationName]);
    final when = DateFormat.MMMd(
      context.locale.toString(),
    ).add_jm().format(entry.recognizedAt);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openRecognizedSong(context, entry),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                _Cover(url: song.artworkUrl),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        song.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        song.artist,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$when · $where',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<_Action>(
                  icon: const Icon(Icons.more_vert_rounded),
                  onSelected: (action) => switch (action) {
                    _Action.open => openRecognizedSongLink(song),
                    _Action.copy => copyRecognizedSong(context, entry),
                    _Action.delete =>
                      ref
                          .read(recognizedSongsControllerProvider.notifier)
                          .remove(entry),
                  },
                  itemBuilder: (context) => [
                    if (song.appleMusicUrl.isNotEmpty)
                      PopupMenuItem(
                        value: _Action.open,
                        child: Text(
                          LocaleKeys.recognize_song_open_apple_music.tr(),
                        ),
                      ),
                    PopupMenuItem(
                      value: _Action.copy,
                      child: Text(LocaleKeys.recognized_song_copy.tr()),
                    ),
                    PopupMenuItem(
                      value: _Action.delete,
                      child: Text(LocaleKeys.delete.tr()),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _Action { open, copy, delete }

class _Cover extends StatelessWidget {
  const _Cover({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: colors.surfaceContainerHighest,
      child: Icon(Icons.graphic_eq_rounded, color: colors.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox.square(
        dimension: 56,
        child: url.isEmpty
            ? placeholder
            : Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
              ),
      ),
    );
  }
}
