import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/adaptive_layout.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/home/presentation/widgets/home_mobile_sections.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_library_parser.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_catalog_providers.dart';
import 'package:flow_music/features/youtube_account/presentation/pages/youtube_music_artist_page.dart';
import 'package:flow_music/features/youtube_account/presentation/pages/youtube_music_playlist_page.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_song_tile.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Novedades y estados de animo como secciones del Inicio movil. Mientras
/// carga o si falla no ocupa espacio.
class YouTubeMusicExploreShelves extends ConsumerWidget {
  const YouTubeMusicExploreShelves({super.key, required this.firstIndex});

  /// Posicion del primer encabezado, para seguir la secuencia de colores.
  final int firstIndex;

  /// Botones de estados de animo que caben en la fila del Inicio.
  static const _moodsOnHome = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final releases = ref.watch(youtubeMusicNewReleasesProvider).value;
    final moods = ref.watch(youtubeMusicMoodsProvider).value;
    final firstMoods = [
      for (final section in moods ?? const <YouTubeMusicMoodSection>[])
        ...section.moods,
    ].take(_moodsOnHome).toList();
    if ((releases == null || releases.isEmpty) && firstMoods.isEmpty) {
      return const SliverToBoxAdapter(child: SizedBox.shrink());
    }

    final seeAll = TextButton(
      onPressed: () => Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => const YouTubeMusicExplorePage(),
        ),
      ),
      child: Text(LocaleKeys.see_all.tr()),
    );
    return SliverMainAxisGroup(
      slivers: [
        if (releases != null && releases.isNotEmpty) ...[
          _header(LocaleKeys.yt_new_releases.tr(), firstIndex, seeAll),
          SliverToBoxAdapter(child: YouTubeMusicAlbumRow(albums: releases)),
        ],
        if (firstMoods.isNotEmpty) ...[
          _header(LocaleKeys.yt_moods_genres.tr(), firstIndex + 1, seeAll),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 48,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: firstMoods.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) =>
                    YouTubeMusicMoodChip(mood: firstMoods[index]),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _header(String title, int index, Widget trailing) {
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
        child: HomeSectionHeader(
          title: title,
          index: index,
          trailing: trailing,
        ),
      ),
    );
  }
}

/// Boton de un estado de animo o genero, con la franja de color de YouTube.
class YouTubeMusicMoodChip extends StatelessWidget {
  const YouTubeMusicMoodChip({super.key, required this.mood});

  final YouTubeMusicMood mood;

  @override
  Widget build(BuildContext context) {
    final color = mood.color;
    return ActionChip(
      avatar: color == null
          ? null
          : Container(
              width: 4,
              height: 20,
              decoration: BoxDecoration(
                color: Color(color),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
      label: Text(mood.title),
      onPressed: () => Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => YouTubeMusicMoodPage(mood: mood),
        ),
      ),
    );
  }
}

/// «Explorar»: todas las novedades y todos los estados de animo y generos.
class YouTubeMusicExplorePage extends ConsumerWidget {
  const YouTubeMusicExplorePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final releases = ref.watch(youtubeMusicNewReleasesProvider);
    final moods = ref.watch(youtubeMusicMoodsProvider);
    if (releases.isLoading && moods.isLoading) {
      return Scaffold(
        appBar: AppBar(title: Text(LocaleKeys.yt_explore_title.tr())),
        body: const Center(
          child: CircularProgressIndicator.adaptive(strokeWidth: 2),
        ),
      );
    }
    if (releases.hasError && moods.hasError) {
      return Scaffold(
        appBar: AppBar(title: Text(LocaleKeys.yt_explore_title.tr())),
        body: YouTubeMusicLoadError(
          message: LocaleKeys.yt_load_error.tr(),
          retryLabel: LocaleKeys.retry.tr(),
          onRetry: () {
            ref.invalidate(youtubeMusicNewReleasesProvider);
            ref.invalidate(youtubeMusicMoodsProvider);
          },
        ),
      );
    }

    final albums = releases.value ?? const <YouTubeMusicAlbumCard>[];
    var section = 0;
    Widget header(String title) => SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 28, 20, 12),
        child: HomeSectionHeader(title: title, index: section++),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(LocaleKeys.yt_explore_title.tr())),
      body: CustomScrollView(
        slivers: [
          if (albums.isNotEmpty) ...[
            header(LocaleKeys.yt_new_releases.tr()),
            SliverToBoxAdapter(child: YouTubeMusicAlbumRow(albums: albums)),
          ],
          for (final group
              in moods.value ?? const <YouTubeMusicMoodSection>[]) ...[
            header(group.title),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final mood in group.moods)
                      YouTubeMusicMoodChip(mood: mood),
                  ],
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
}

/// Listas oficiales de un estado de animo o genero.
class YouTubeMusicMoodPage extends ConsumerWidget {
  const YouTubeMusicMoodPage({super.key, required this.mood});

  final YouTubeMusicMood mood;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = youtubeMusicMoodCategoryProvider(mood.params);
    return Scaffold(
      appBar: AppBar(title: Text(mood.title)),
      body: ref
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
            data: (shelves) => CustomScrollView(
              slivers: [
                for (final (index, shelf) in shelves.indexed) ...[
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                      child: HomeSectionHeader(
                        title: shelf.title,
                        index: index,
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: HomeCoverRow<YouTubeMusicHomeItem>(
                      items: shelf.items,
                      size: 148,
                      title: (item) => item.title,
                      subtitle: (item) => item.subtitle,
                      artwork: (item) => item.thumbnailUrl,
                      onTap: (item) => _open(context, item),
                    ),
                  ),
                ],
                SliverToBoxAdapter(
                  child: SizedBox(height: flowListBottomInset(context) + 16),
                ),
              ],
            ),
          ),
    );
  }

  void _open(BuildContext context, YouTubeMusicHomeItem item) {
    final playlist = item.playlist;
    if (playlist == null) return;
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => YouTubeMusicPlaylistPage(playlist: playlist),
      ),
    );
  }
}
