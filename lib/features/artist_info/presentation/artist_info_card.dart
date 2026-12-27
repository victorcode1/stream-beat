import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/images/artwork_image.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/artist_info/data/wikidata_artist_repository.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

final wikidataArtistRepositoryProvider = Provider<WikidataArtistRepository>((
  ref,
) {
  final repository = WikidataArtistRepository();
  ref.onDispose(repository.close);
  return repository;
});

/// Ficha del artista para (nombre, idioma).
final artistInfoProvider = FutureProvider.autoDispose
    .family<ArtistInfo?, ({String artist, String language})>(
      (ref, query) => ref
          .watch(wikidataArtistRepositoryProvider)
          .lookup(query.artist, languageCode: query.language),
    );

/// Quien es el artista de la cancion encontrada: foto, descripcion y enlace
/// a Wikipedia. Si Wikidata no lo conoce o falla la red, no ocupa sitio.
class ArtistInfoCard extends ConsumerWidget {
  const ArtistInfoCard({super.key, required this.artist});

  final String artist;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = (
      artist: artist,
      language: Localizations.localeOf(context).languageCode,
    );
    final info = ref.watch(artistInfoProvider(query)).value;
    return AnimatedSize(
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: info == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.only(top: 18),
              child: _ArtistInfoBody(info: info),
            ),
    );
  }
}

class _ArtistInfoBody extends StatelessWidget {
  const _ArtistInfoBody({required this.info});

  final ArtistInfo info;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final facts = [
      if (info.startYear != null)
        (info.isGroup
                ? LocaleKeys.artist_info_since
                : LocaleKeys.artist_info_born)
            .tr(args: ['${info.startYear}']),
      if (info.origin.isNotEmpty) info.origin,
      if (info.genres.isNotEmpty) info.genres.join(', '),
    ];
    final photo = info.photo;
    final small = theme.textTheme.labelSmall?.copyWith(
      color: colors.onSurfaceVariant,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (photo != null) ...[
                  ClipOval(
                    child: ArtworkImage(
                      photo.thumbnailUrl,
                      width: 52,
                      height: 52,
                      fit: BoxFit.cover,
                      alignment: Alignment.topCenter,
                      errorBuilder: (_, _, _) =>
                          const SizedBox.square(dimension: 52),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        info.name,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (info.description.isNotEmpty)
                        Text(
                          info.description,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      if (facts.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          facts.join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(LocaleKeys.artist_info_source.tr(), style: small),
                if (info.wikipediaUrl.isNotEmpty)
                  TextButton(
                    onPressed: () => _open(info.wikipediaUrl),
                    child: Text(LocaleKeys.artist_info_wikipedia.tr()),
                  ),
              ],
            ),
            if (photo != null)
              TextButton(
                onPressed: () => _open(photo.pageUrl),
                child: Text(
                  LocaleKeys.artist_info_photo.tr(args: [photo.credit]),
                  style: small,
                ),
              ),
          ],
        ),
      ),
    );
  }

  static Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}
