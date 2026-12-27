import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/search/presentation/providers/saved_search.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'list_search_result.g.dart';

/// Resultados de [search]. No se retienen al salir: la cache los devuelve al
/// instante al volver, y asi cada visita los renueva.
@riverpod
FutureOr<List<YouTubeSearchSuggestion>> searchResultData(
  Ref ref,
  String search,
) => ref.searchSavedFirst(search);
