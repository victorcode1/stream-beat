import 'package:flow_music/features/lyrics/data/lyrics_repository.dart';
import 'package:flow_music/features/lyrics/data/lyrics_translator.dart';
import 'package:flow_music/features/lyrics/domain/lyrics.dart';
import 'package:flow_music/features/settings/presentation/controllers/theme_mode_controller.dart'
    show settingsBoxName;
import 'package:hive_ce_flutter/hive_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final lyricsRepositoryProvider = Provider<LyricsRepository>(
  (ref) => LyricsRepository(),
);

/// Letra de una cancion. El provider no se descarta, asi que volver a una
/// cancion no la vuelve a pedir mientras la app siga abierta.
final lyricsProvider = FutureProvider.family<Lyrics?, LyricsQuery>((
  ref,
  query,
) {
  return ref.watch(lyricsRepositoryProvider).fetch(query);
});

final lyricsTranslatorProvider = Provider<LyricsTranslator>(
  (ref) => LyricsTranslator(),
);

const String _translationKey = 'lyrics_translation_language';

/// Idioma al que se traduce la letra ("es", "en"…); null la deja original.
/// Se guarda para que las siguientes canciones salgan ya traducidas.
final lyricsTranslationLanguageProvider =
    NotifierProvider<LyricsTranslationLanguage, String?>(
      LyricsTranslationLanguage.new,
    );

class LyricsTranslationLanguage extends Notifier<String?> {
  @override
  String? build() {
    final stored = Hive.box(settingsBoxName).get(_translationKey);
    return stored is String && stored.isNotEmpty ? stored : null;
  }

  Future<void> select(String? language) async {
    await Hive.box(settingsBoxName).put(_translationKey, language ?? '');
    if (ref.mounted) state = language;
  }
}

/// Traduccion de [Lyrics] a un idioma. Se guarda mientras la app siga
/// abierta, asi que volver a una cancion no la pide otra vez.
final lyricsTranslationProvider =
    FutureProvider.family<
      LyricsTranslation,
      ({Lyrics lyrics, String language})
    >((ref, key) {
      return ref.watch(lyricsTranslatorProvider).translate([
        for (final line in key.lyrics.lines) line.text,
      ], key.language);
    });

/// Idiomas que se ofrecen para traducir, con su nombre propio.
const lyricsTranslationLanguages = <String, String>{
  'es': 'Español',
  'en': 'English',
  'pt': 'Português',
  'fr': 'Français',
  'it': 'Italiano',
  'de': 'Deutsch',
  'ja': '日本語',
  'ko': '한국어',
  'zh-CN': '中文',
};
