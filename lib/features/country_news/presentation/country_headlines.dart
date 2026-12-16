import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/country_news/data/gdelt_news_repository.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

final gdeltNewsRepositoryProvider = Provider<GdeltNewsRepository>((ref) {
  final repository = GdeltNewsRepository();
  ref.onDispose(repository.close);
  return repository;
});

final countryHeadlinesProvider = FutureProvider.autoDispose
    .family<List<CountryHeadline>, ({String country, String language})>(
      (ref, query) => ref
          .watch(gdeltNewsRepositoryProvider)
          .headlines(query.country, languageCode: query.language),
    );

class CountryHeadlines extends ConsumerWidget {
  const CountryHeadlines({super.key, required this.country});

  final String country;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final headlines = ref
        .watch(
          countryHeadlinesProvider((
            country: country,
            language: Localizations.localeOf(context).languageCode,
          )),
        )
        .value;
    if (headlines == null || headlines.isEmpty) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                LocaleKeys.country_news_title.tr(),
                style: theme.textTheme.titleSmall,
              ),
              TextButton(
                onPressed: () => launchUrl(
                  Uri.https('www.gdeltproject.org'),
                  mode: LaunchMode.externalApplication,
                ),
                child: const Text('GDELT'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final headline in headlines)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: SizedBox(
                      width: 225,
                      child: Card(
                        margin: EdgeInsets.zero,
                        child: ListTile(
                          title: Text(
                            headline.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            headline.domain,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          onTap: () => launchUrl(
                            Uri.parse(headline.url),
                            mode: LaunchMode.externalApplication,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
