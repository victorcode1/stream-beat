import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/adaptive_layout.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/library/presentation/widgets/library_empty_card.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_song_tile.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Lista de canciones de la cuenta que se pide al abrirla: el historial de
/// YouTube Music o las canciones subidas.
class YouTubeMusicTracksPage extends ConsumerWidget {
  const YouTubeMusicTracksPage({
    super.key,
    required this.title,
    required this.icon,
    required this.provider,
  });

  final String title;
  final IconData icon;
  final FutureProvider<List<YouTubeSearchSuggestion>> provider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ref
          .watch(provider)
          .when(
            loading: () => const Center(
              child: CircularProgressIndicator.adaptive(strokeWidth: 2),
            ),
            error: (_, _) => YouTubeMusicLoadError(
              message: LocaleKeys.yt_account_load_error.tr(),
              retryLabel: LocaleKeys.retry.tr(),
              onRetry: () => ref.invalidate(provider),
            ),
            data: (songs) {
              if (songs.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.all(16),
                  child: LibraryEmptyCard(
                    icon: icon,
                    message: LocaleKeys.yt_list_empty.tr(),
                    colors: colors,
                    minHeight: 220,
                  ),
                );
              }
              final inset = flowSongListInset(MediaQuery.sizeOf(context).width);
              return RefreshIndicator(
                onRefresh: () => ref.refresh(provider.future),
                child: CustomScrollView(
                  slivers: [
                    const SliverToBoxAdapter(child: SizedBox(height: 12)),
                    YouTubeMusicSongSliver(
                      songs: songs,
                      padding: EdgeInsets.symmetric(horizontal: inset),
                    ),
                    SliverToBoxAdapter(
                      child: SizedBox(height: flowListBottomInset(context)),
                    ),
                  ],
                ),
              );
            },
          ),
    );
  }
}
