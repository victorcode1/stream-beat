import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/library/data/downloaded_audio.dart';
import 'package:flow_music/features/playlists/data/playlist.dart';
import 'package:flow_music/features/playlists/presentation/controllers/playlists_controller.dart';
import 'package:flow_music/features/youtube_account/data/youtube_library_store.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_playlist_actions.dart';
import 'package:flow_music/shared/widgets/playlist_picker_tile.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Destino elegido en la hoja «Agregar a lista».
sealed class _PlaylistChoice {
  const _PlaylistChoice();
}

class _LocalPlaylist extends _PlaylistChoice {
  const _LocalPlaylist(this.id);

  final String? id;
}

class _YouTubePlaylist extends _PlaylistChoice {
  const _YouTubePlaylist(this.id);

  final String? id;
}

Future<Playlist?> showCreatePlaylistFlow({
  required BuildContext context,
  required WidgetRef ref,
  DownloadedAudio? firstAudio,
}) async {
  final name = await _askPlaylistName(context);
  if (name == null || name.trim().isEmpty) return null;

  final controller = ref.read(playlistsControllerProvider.notifier);
  final playlist = await controller.create(name);
  if (firstAudio != null) {
    await controller.addItem(playlist.id, firstAudio);
  }
  if (!context.mounted) return playlist;

  _showPlaylistSnackBar(
    context,
    firstAudio == null
        ? LocaleKeys.playlist_created.tr()
        : LocaleKeys.playlist_added.tr(),
  );
  return playlist;
}

Future<void> showAddToPlaylistFlow({
  required BuildContext context,
  required WidgetRef ref,
  required DownloadedAudio audio,
}) async {
  final playlists = ref.read(playlistsControllerProvider);
  final youtube = canAddToYouTubePlaylist(ref, audio);
  if (playlists.isEmpty && !youtube) {
    await showCreatePlaylistFlow(context: context, ref: ref, firstAudio: audio);
    return;
  }

  final choice = await showModalBottomSheet<_PlaylistChoice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => _AddToPlaylistSheet(
      playlists: playlists,
      youtubePlaylists: youtube ? editableYouTubePlaylists(ref) : null,
    ),
  );
  if (!context.mounted || choice == null) return;

  switch (choice) {
    case _LocalPlaylist(id: null):
      await showCreatePlaylistFlow(
        context: context,
        ref: ref,
        firstAudio: audio,
      );
    case _LocalPlaylist(:final id?):
      await ref.read(playlistsControllerProvider.notifier).addItem(id, audio);
      if (!context.mounted) return;
      _showPlaylistSnackBar(context, LocaleKeys.playlist_added.tr());
    case _YouTubePlaylist(id: null):
      final name = (await _askPlaylistName(context))?.trim() ?? '';
      if (!context.mounted || name.isEmpty) return;
      await createYouTubePlaylist(
        context: context,
        ref: ref,
        name: name,
        audio: audio,
      );
    case _YouTubePlaylist(:final id?):
      await addToYouTubePlaylist(
        context: context,
        ref: ref,
        playlistId: id,
        audio: audio,
      );
  }
}

Future<String?> _askPlaylistName(BuildContext context) async {
  return showDialog<String>(
    context: context,
    builder: (context) => const _PlaylistNameDialog(),
  );
}

/// Pide el nuevo nombre de una lista, con el actual ya escrito. Devuelve
/// null si se cancela o el nombre no cambia.
Future<String?> askNewPlaylistName(BuildContext context, String current) async {
  final name = await showDialog<String>(
    context: context,
    builder: (context) => _PlaylistNameDialog(initialName: current),
  );
  final trimmed = name?.trim() ?? '';
  return trimmed.isEmpty || trimmed == current.trim() ? null : trimmed;
}

class _PlaylistNameDialog extends StatefulWidget {
  const _PlaylistNameDialog({this.initialName});

  /// Nombre actual al renombrar; null al crear.
  final String? initialName;

  @override
  State<_PlaylistNameDialog> createState() => _PlaylistNameDialogState();
}

class _PlaylistNameDialogState extends State<_PlaylistNameDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialName ?? '';
    // Al renombrar, el nombre llega seleccionado para reemplazarlo de una.
    _controller = TextEditingController(text: initial)
      ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(_controller.text);
  }

  @override
  Widget build(BuildContext context) {
    final renaming = widget.initialName != null;
    final action = renaming
        ? LocaleKeys.rename_playlist.tr()
        : LocaleKeys.create_playlist.tr();
    return AlertDialog(
      title: Text(action),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          labelText: LocaleKeys.playlist_name.tr(),
          prefixIcon: const Icon(Icons.queue_music_rounded),
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(onPressed: _submit, child: Text(action)),
      ],
    );
  }
}

class _AddToPlaylistSheet extends StatelessWidget {
  const _AddToPlaylistSheet({required this.playlists, this.youtubePlaylists});

  final List<Playlist> playlists;

  /// Listas de la cuenta de YouTube Music; null sin cuenta conectada.
  final List<SavedYouTubePlaylist>? youtubePlaylists;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final youtubePlaylists = this.youtubePlaylists;

    Widget tile({
      required IconData icon,
      required String title,
      String? subtitle,
      required _PlaylistChoice choice,
    }) {
      return PlaylistPickerTile(
        icon: icon,
        title: title,
        subtitle: subtitle,
        onTap: () => Navigator.of(context).pop(choice),
      );
    }

    Widget header(String text) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(0, 16, 0, 10),
        child: Text(
          text,
          style: theme.textTheme.titleSmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w700,
          ),
        ),
      );
    }

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          children: [
            Text(
              LocaleKeys.add_to_playlist.tr(),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            if (youtubePlaylists != null)
              header(LocaleKeys.playlists.tr())
            else
              const SizedBox(height: 16),
            tile(
              icon: Icons.add_rounded,
              title: LocaleKeys.new_playlist.tr(),
              choice: const _LocalPlaylist(null),
            ),
            for (final playlist in playlists)
              tile(
                icon: Icons.queue_music_rounded,
                title: playlist.name,
                subtitle: songCountLabel(playlist.itemCount),
                choice: _LocalPlaylist(playlist.id),
              ),
            if (youtubePlaylists != null) ...[
              header(LocaleKeys.yt_account_title.tr()),
              tile(
                icon: Icons.add_rounded,
                title: LocaleKeys.new_playlist.tr(),
                choice: const _YouTubePlaylist(null),
              ),
              for (final saved in youtubePlaylists)
                tile(
                  icon: Icons.smart_display_rounded,
                  title: saved.playlist.title,
                  subtitle: songCountLabel(saved.tracks.length),
                  choice: _YouTubePlaylist(saved.playlist.id),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

String songCountLabel(int count) {
  if (count == 1) return LocaleKeys.one_song_count.tr();
  return LocaleKeys.songs_count.tr(args: [count.toString()]);
}

void _showPlaylistSnackBar(BuildContext context, String message) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  messenger?.hideCurrentSnackBar();
  messenger?.showSnackBar(
    SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
  );
}
