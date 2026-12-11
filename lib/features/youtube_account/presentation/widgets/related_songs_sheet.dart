import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_catalog_providers.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_song_tile.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// «Más como esta»: canciones relacionadas con [videoId] (la pestaña
/// «Relacionado» de YouTube Music). Tocar una la reproduce con el resto de la
/// lista en cola.
Future<void> showRelatedSongs(BuildContext context, String videoId) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (sheetContext) => SizedBox(
      height: MediaQuery.sizeOf(sheetContext).height * 0.85,
      child: _RelatedSongs(videoId: videoId),
    ),
  );
}

class _RelatedSongs extends ConsumerWidget {
  const _RelatedSongs({required this.videoId});

  final String videoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = youtubeMusicRelatedProvider(videoId);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  LocaleKeys.yt_more_like_this.tr(),
                  style: theme.textTheme.titleLarge,
                ),
              ),
              CloseButton(onPressed: () => Navigator.of(context).pop()),
            ],
          ),
        ),
        Expanded(
          child: ref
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
                data: (songs) => songs.isEmpty
                    ? Center(
                        child: Text(LocaleKeys.yt_more_like_this_empty.tr()),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: songs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 12),
                        itemBuilder: (context, index) => YouTubeMusicSongTile(
                          songs: songs,
                          index: index,
                          playInPlace: true,
                          onOpened: () => Navigator.of(context).pop(),
                        ),
                      ),
              ),
        ),
      ],
    );
  }
}
