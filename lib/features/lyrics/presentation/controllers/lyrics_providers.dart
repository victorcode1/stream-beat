import 'package:flow_music/features/lyrics/data/lyrics_repository.dart';
import 'package:flow_music/features/lyrics/domain/lyrics.dart';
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
