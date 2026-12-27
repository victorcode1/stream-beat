import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/favorites/presentation/controllers/favorites_controller.dart';
import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/song/presentation/controllers/song_loading_provider.dart';
import 'package:flow_music/shared/widgets/song_row.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class ArtistSongTile extends ConsumerWidget {
  const ArtistSongTile({
    super.key,
    required this.song,
    required this.isCurrent,
    required this.isPlaying,
    required this.onTap,
    this.onPlayPressed,
    this.onLongPress,
  });

  final YouTubeSearchSuggestion song;
  final bool isCurrent;
  final bool isPlaying;
  final VoidCallback onTap;

  /// Accion del boton redondo; sin ella hace lo mismo que la fila.
  final VoidCallback? onPlayPressed;

  /// Mantener presionado (o clic derecho): opciones de la cancion.
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isLoading = isCurrent && ref.watch(songLoadingProvider);
    final background = theme.brightness == Brightness.dark
        ? colors.scrim.withValues(alpha: 0.32)
        : colors.surface.withValues(alpha: 0.72);
    return Semantics(
      button: true,
      selected: isCurrent,
      child: Material(
        color: isCurrent
            ? Color.alphaBlend(
                colors.primary.withValues(alpha: 0.12),
                background,
              )
            : background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isCurrent
                ? colors.primary.withValues(alpha: 0.6)
                : colors.outline.withValues(alpha: 0.1),
            width: isCurrent ? 1.5 : 1,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: SongRow(
          title: song.displayText,
          subtitle: song.channelTitle,
          artworkUrl: song.thumbnailUrl,
          duration: song.duration,
          isCurrent: isCurrent,
          isPlaying: isPlaying,
          isFavorite: ref
              .watch(favoriteVideoIdsProvider)
              .contains(song.videoId),
          padding: const EdgeInsets.all(14),
          onTap: onTap,
          onLongPress: onLongPress,
          trailing: IconButton.filled(
            onPressed: onPlayPressed ?? onTap,
            icon: isLoading
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: colors.onPrimary,
                    ),
                  )
                : Icon(
                    isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
            tooltip: switch ((isLoading, isPlaying)) {
              (true, _) => LocaleKeys.loading.tr(),
              (_, true) => LocaleKeys.pause.tr(),
              _ => LocaleKeys.play.tr(),
            },
          ),
        ),
      ),
    );
  }
}
