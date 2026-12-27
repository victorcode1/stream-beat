import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/images/artwork_image.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/youtube_account/presentation/pages/youtube_music_artist_page.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Artistas a los que la cuenta esta suscrita en YouTube Music. Tocar uno
/// abre sus canciones, como el nombre del artista en el reproductor.
class YouTubeMusicArtistsPage extends ConsumerWidget {
  const YouTubeMusicArtistsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final artists = ref.watch(youtubeSubscribedArtistsProvider);

    return Scaffold(
      appBar: AppBar(title: Text(LocaleKeys.yt_account_stat_artists.tr())),
      body: artists.when(
        loading: () => const Center(
          child: CircularProgressIndicator.adaptive(strokeWidth: 2),
        ),
        error: (_, _) => _LoadError(
          onRetry: () => ref.invalidate(youtubeSubscribedArtistsProvider),
        ),
        data: (list) {
          if (list.isEmpty) {
            return Center(child: Text(LocaleKeys.no_results.tr()));
          }
          return RefreshIndicator(
            onRefresh: () =>
                ref.refresh(youtubeSubscribedArtistsProvider.future),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 100),
              itemCount: list.length,
              itemBuilder: (context, index) => _ArtistTile(artist: list[index]),
            ),
          );
        },
      ),
    );
  }
}

class _ArtistTile extends StatelessWidget {
  const _ArtistTile({required this.artist});

  final YouTubeMusicArtist artist;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final hasPhoto = artist.thumbnailUrl.isNotEmpty;

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      leading: CircleAvatar(
        radius: 26,
        backgroundColor: colors.surfaceContainerHighest,
        foregroundImage: hasPhoto ? artworkProvider(artist.thumbnailUrl) : null,
        child: Icon(Icons.person_rounded, color: colors.onSurfaceVariant),
      ),
      title: Text(
        artist.name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: artist.subtitle.isEmpty
          ? null
          : Text(artist.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: colors.onSurfaceVariant,
      ),
      onTap: artist.name.isEmpty
          ? null
          : () => openYouTubeMusicArtist(
              context,
              name: artist.name,
              channelId: artist.id,
            ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(LocaleKeys.yt_account_load_error.tr()),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: onRetry,
            child: Text(LocaleKeys.retry.tr()),
          ),
        ],
      ),
    );
  }
}
