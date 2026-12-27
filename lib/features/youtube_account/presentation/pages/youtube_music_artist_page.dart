import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/adaptive_layout.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/autoplay/presentation/controllers/autoplay_queue_controller.dart';
import 'package:flow_music/features/home/presentation/widgets/home_mobile_sections.dart';
import 'package:flow_music/features/search/presentation/pages/list_search.dart';
import 'package:flow_music/features/song/presentation/controllers/artist_playback_controller.dart';
import 'package:flow_music/features/song/presentation/widgets/modern_player_hero.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_catalog_providers.dart';
import 'package:flow_music/features/youtube_account/presentation/pages/youtube_music_album_page.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_song_tile.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Abre la pagina del artista. Con solo el [name] busca primero su canal.
Future<void> openYouTubeMusicArtist(
  BuildContext context, {
  required String name,
  String? channelId,
}) {
  return Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          YouTubeMusicArtistScreen(name: name, channelId: channelId),
    ),
  );
}

/// Pagina de un artista: canciones populares, albumes, sencillos, artistas
/// parecidos y el boton para seguirlo en la cuenta.
///
/// Si YouTube Music no encuentra el canal, muestra la busqueda de sus
/// canciones como antes.
class YouTubeMusicArtistScreen extends ConsumerWidget {
  const YouTubeMusicArtistScreen({
    super.key,
    required this.name,
    this.channelId,
  });

  final String name;
  final String? channelId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = channelId;
    if (id != null) return _ArtistBody(channelId: id, name: name);
    return ref
        .watch(youtubeMusicArtistIdProvider(name))
        .when(
          loading: () => _LoadingScaffold(title: name),
          error: (_, _) => _SearchFallback(name: name),
          data: (found) => found == null
              ? _SearchFallback(name: name)
              : _ArtistBody(channelId: found, name: name),
        );
  }
}

class _LoadingScaffold extends StatelessWidget {
  const _LoadingScaffold({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: const Center(
        child: CircularProgressIndicator.adaptive(strokeWidth: 2),
      ),
    );
  }
}

/// Canciones del artista sacadas de una busqueda, como la hoja anterior.
class _SearchFallback extends StatelessWidget {
  const _SearchFallback({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(name)),
      body: SuggestedListSearch(
        searchQuery: name,
        playInPlace: true,
        onSelect: (_) =>
            Navigator.of(context).popUntil((route) => route.isFirst),
      ),
    );
  }
}

class _ArtistBody extends ConsumerWidget {
  const _ArtistBody({required this.channelId, required this.name});

  final String channelId;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = youtubeMusicArtistProvider(channelId);
    return ref
        .watch(provider)
        .when(
          loading: () => _LoadingScaffold(title: name),
          error: (_, _) => Scaffold(
            appBar: AppBar(title: Text(name)),
            body: YouTubeMusicLoadError(
              message: LocaleKeys.yt_load_error.tr(),
              retryLabel: LocaleKeys.retry.tr(),
              onRetry: () => ref.invalidate(provider),
            ),
          ),
          data: (artist) => _ArtistView(artist: artist),
        );
  }
}

class _ArtistView extends ConsumerWidget {
  const _ArtistView({required this.artist});

  final YouTubeMusicArtistPage artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final songs = artist.topSongs;
    var section = 0;
    Widget header(String title) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
        child: HomeSectionHeader(title: title, index: section++),
      ),
    );

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 280,
            flexibleSpace: FlexibleSpaceBar(
              title: Text(
                artist.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              background: _ArtistBanner(url: artist.thumbnailUrl),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
              child: Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (songs.isNotEmpty) ...[
                    FilledButton.icon(
                      onPressed: () => _play(ref, shuffle: false),
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(LocaleKeys.play.tr()),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _play(ref, shuffle: true),
                      icon: const Icon(Icons.shuffle_rounded),
                      label: Text(LocaleKeys.shuffle.tr()),
                    ),
                  ],
                  _FollowButton(artist: artist),
                  if (artist.subscriberText.isNotEmpty)
                    Text(
                      artist.subscriberText,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (songs.isNotEmpty) ...[
            header(LocaleKeys.yt_artist_top_songs.tr()),
            YouTubeMusicSongSliver(
              songs: songs,
              continuation: _discography(ref),
            ),
          ],
          for (final shelf in artist.albumShelves) ...[
            header(shelf.title),
            SliverToBoxAdapter(
              child: YouTubeMusicAlbumRow(albums: shelf.albums),
            ),
          ],
          if (artist.similarArtists.isNotEmpty) ...[
            header(LocaleKeys.yt_artist_similar.tr()),
            SliverToBoxAdapter(
              child: YouTubeMusicArtistRow(artists: artist.similarArtists),
            ),
          ],
          if (artist.description.isNotEmpty) ...[
            header(LocaleKeys.yt_artist_about.tr()),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(
                  artist.description,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: SizedBox(height: flowListBottomInset(context) + 16),
          ),
        ],
      ),
    );
  }

  /// El resto de canciones del artista, que entra en la cola tras las
  /// populares.
  CollectionContinuation _discography(WidgetRef ref) {
    return CollectionContinuation(
      id: artist.id,
      songs: () => ref.read(artistDiscographyProvider).songsAfterTop(artist),
    );
  }

  void _play(WidgetRef ref, {required bool shuffle}) {
    final playback = ref.read(artistPlaybackControllerProvider);
    final continuation = _discography(ref);
    unawaited(
      shuffle
          ? playback.playShuffled(artist.topSongs, continuation: continuation)
          : playback.play(
              artist.topSongs,
              0,
              isPlaying: false,
              continuation: continuation,
            ),
    );
  }
}

class _ArtistBanner extends StatelessWidget {
  const _ArtistBanner({required this.url});

  final String url;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fallback = ColoredBox(color: colors.surfaceContainerHighest);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (url.isEmpty)
          fallback
        else
          PlayerArtworkImage(url: url, fallback: fallback),
        // Degradado para que el nombre se lea sobre cualquier foto.
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Colors.transparent,
                colors.surface.withValues(alpha: 0.85),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Seguir o dejar de seguir al artista; solo con cuenta conectada.
class _FollowButton extends ConsumerStatefulWidget {
  const _FollowButton({required this.artist});

  final YouTubeMusicArtistPage artist;

  @override
  ConsumerState<_FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<_FollowButton> {
  bool? _subscribed;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final repository = ref.watch(youtubeMusicAccountRepositoryProvider);
    final channelId = widget.artist.subscriptionChannelId;
    final subscribed = _subscribed ?? widget.artist.subscribed;
    if (repository == null || channelId == null || subscribed == null) {
      return const SizedBox.shrink();
    }
    final onPressed = _busy
        ? null
        : () => _toggle(repository, channelId, subscribed);
    return subscribed
        ? FilledButton.tonalIcon(
            onPressed: onPressed,
            icon: const Icon(Icons.check_rounded),
            label: Text(LocaleKeys.yt_artist_following.tr()),
          )
        : OutlinedButton.icon(
            onPressed: onPressed,
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: Text(LocaleKeys.yt_artist_follow.tr()),
          );
  }

  Future<void> _toggle(
    YouTubeMusicAccountRepository repository,
    String channelId,
    bool subscribed,
  ) async {
    final saved = ref.read(youtubeMusicSavedCatalogProvider);
    final artistId = widget.artist.id;
    setState(() {
      _busy = true;
      _subscribed = !subscribed;
    });
    try {
      if (subscribed) {
        await repository.unsubscribe(channelId);
      } else {
        await repository.subscribe(channelId);
      }
      unawaited(saved.setSubscribed(artistId, !subscribed));
      ref.invalidate(youtubeSubscribedArtistsProvider);
    } catch (_) {
      if (!mounted) return;
      setState(() => _subscribed = subscribed);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(LocaleKeys.yt_artist_follow_failed.tr())),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }
}

/// Fila horizontal de albumes que abren su pagina.
class YouTubeMusicAlbumRow extends StatelessWidget {
  const YouTubeMusicAlbumRow({super.key, required this.albums});

  final List<YouTubeMusicAlbumCard> albums;

  @override
  Widget build(BuildContext context) {
    return HomeCoverRow<YouTubeMusicAlbumCard>(
      items: albums,
      size: 148,
      title: (album) => album.title,
      subtitle: (album) => album.subtitle,
      artwork: (album) => album.thumbnailUrl,
      onTap: (album) => openYouTubeMusicAlbum(context, album),
    );
  }
}

/// Fila horizontal de artistas que abren su pagina.
class YouTubeMusicArtistRow extends StatelessWidget {
  const YouTubeMusicArtistRow({super.key, required this.artists});

  final List<YouTubeMusicArtist> artists;

  @override
  Widget build(BuildContext context) {
    return HomeCoverRow<YouTubeMusicArtist>(
      items: artists,
      size: 132,
      title: (artist) => artist.name,
      subtitle: (artist) => artist.subtitle,
      artwork: (artist) => artist.thumbnailUrl,
      onTap: (artist) => openYouTubeMusicArtist(
        context,
        name: artist.name,
        channelId: artist.id,
      ),
    );
  }
}
