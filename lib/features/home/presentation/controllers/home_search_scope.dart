import 'package:flow_music/core/utils/locale_keys.g.dart';

enum HomeSearchScope {
  music(LocaleKeys.search_music),
  favorites(LocaleKeys.search_favorites),
  library(LocaleKeys.search_library),
  radio(LocaleKeys.search_radio);

  const HomeSearchScope(this.hintKey);

  final String hintKey;

  static HomeSearchScope? forPath(String path) => switch (path) {
    '/favorites' => favorites,
    '/library' => library,
    '/radio' || '/radio-map' => radio,
    '/settings' => null,
    _ => music,
  };
}
