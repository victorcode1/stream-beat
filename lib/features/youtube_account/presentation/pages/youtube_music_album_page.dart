import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/adaptive_layout.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/home/presentation/widgets/home_mobile_sections.dart';
import 'package:flow_music/features/offline/presentation/widgets/offline_collection_button.dart';
import 'package:flow_music/features/song/presentation/controllers/artist_playback_controller.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_catalog_providers.dart';
import 'package:flow_music/features/youtube_account/presentation/pages/youtube_music_artist_page.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_song_tile.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

Future<void> openYouTubeMusicAlbum(
  BuildContext context,
  YouTubeMusicAlbumCard album,
) {
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => YouTubeMusicAlbumScreen(card: album),
    ),
  );
}

/// Pagina de un album: sus canciones en orden, reproducirlo entero y
/// guardarlo en la biblioteca de la cuenta.
class YouTubeMusicAlbumScreen extends ConsumerWidget {
  const YouTubeMusicAlbumScreen({super.key, required this.card});

  final YouTubeMusicAlbumCard card;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = youtubeMusicAlbumProvider(card.browseId);
    return ref
        .watch(provider)
        .when(
          loading: () => Scaffold(
            appBar: AppBar(title: Text(card.title)),
            body: const Center(
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
          ),
          error: (_, _) => Scaffold(
            appBar: AppBar(title: Text(card.title)),
            body: YouTubeMusicLoadError(
              message: LocaleKeys.yt_load_error.tr(),
              retryLabel: LocaleKeys.retry.tr(),
              onRetry: () => ref.invalidate(provider),
            ),
          ),
          data: (album) => _AlbumView(album: album),
        );
  }
}

class _AlbumView extends ConsumerWidget {
  const _AlbumView({required this.album});

  final YouTubeMusicAlbum album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tracks = album.tracks;
    final artistId = album.artistId;
    return Scaffold(
      appBar: AppBar(
        title: Text(album.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (tracks.isNotEmpty)
            OfflineCollectionButton(
              collectionId: 'album:${album.browseId}',
              videoIds: [for (final song in tracks) song.videoId],
            ),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
              child: Column(
                children: [
                  HomeArtwork(url: album.thumbnailUrl, size: 200),
                  const SizedBox(height: 16),
                  Text(
                    album.title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (album.artist.isNotEmpty)
                    TextButton(
                      onPressed: artistId == null
                          ? null
                          : () => openYouTubeMusicArtist(
                              context,
                              name: album.artist,
                              channelId: artistId,
                            ),
                      child: Text(album.artist, textAlign: TextAlign.center),
                    ),
                  if (album.subtitle.isNotEmpty)
                    Text(
                      album.subtitle,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: [
                      if (tracks.isNotEmpty)
                        FilledButton.icon(
                          onPressed: () => unawaited(
                            ref
                                .read(artistPlaybackControllerProvider)
                                .play(tracks, 0, isPlaying: false),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded),
                          label: Text(LocaleKeys.play.tr()),
                        ),
                      _SaveAlbumButton(album: album),
                    ],
                  ),
                ],
              ),
            ),
          ),
          if (tracks.isEmpty)
            SliverToBoxAdapter(
              child: Center(child: Text(LocaleKeys.yt_list_empty.tr())),
            )
          else
            YouTubeMusicSongSliver(songs: tracks),
          SliverToBoxAdapter(
            child: SizedBox(height: flowListBottomInset(context) + 16),
          ),
        ],
      ),
    );
  }
}

/// Guardar o quitar el album de la biblioteca; solo con cuenta conectada.
class _SaveAlbumButton extends ConsumerStatefulWidget {
  const _SaveAlbumButton({required this.album});

  final YouTubeMusicAlbum album;

  @override
  ConsumerState<_SaveAlbumButton> createState() => _SaveAlbumButtonState();
}

class _SaveAlbumButtonState extends ConsumerState<_SaveAlbumButton> {
  bool? _saved;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final repository = ref.watch(youtubeMusicAccountRepositoryProvider);
    final playlistId = widget.album.playlistId;
    final saved = _saved ?? widget.album.saved;
    if (repository == null || playlistId == null || saved == null) {
      return const SizedBox.shrink();
    }
    final onPressed = _busy
        ? null
        : () => _toggle(repository, playlistId, saved);
    return saved
        ? FilledButton.tonalIcon(
            onPressed: onPressed,
            icon: const Icon(Icons.library_add_check_rounded),
            label: Text(LocaleKeys.yt_album_saved.tr()),
          )
        : OutlinedButton.icon(
            onPressed: onPressed,
            icon: const Icon(Icons.library_add_rounded),
            label: Text(LocaleKeys.yt_album_save.tr()),
          );
  }

  Future<void> _toggle(
    YouTubeMusicAccountRepository repository,
    String playlistId,
    bool saved,
  ) async {
    final catalog = ref.read(youtubeMusicSavedCatalogProvider);
    final browseId = widget.album.browseId;
    setState(() {
      _busy = true;
      _saved = !saved;
    });
    try {
      if (saved) {
        await repository.removeAlbum(playlistId);
      } else {
        await repository.saveAlbum(playlistId);
      }
      unawaited(catalog.setAlbumSaved(browseId, !saved));
    } catch (_) {
      if (!mounted) return;
      setState(() => _saved = saved);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(LocaleKeys.yt_album_save_failed.tr())),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}
