import 'dart:async';

import 'package:flow_music/features/search/data/models/youtube_search_suggestion.dart';
import 'package:flow_music/features/search/presentation/providers/saved_search.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'list_quick_search_data.g.dart';

@riverpod
class SearchDataReq extends _$SearchDataReq {
  @override
  FutureOr<List<YouTubeSearchSuggestion>> build({required String? search}) =>
      ref.searchSavedFirst(search ?? '');

  /// Vuelve a pedir los resultados tras un error, mostrando la carga.
  Future<void> reload() async {
    state = const AsyncValue.loading();
    ref.invalidateSelf();
    try {
      await future;
    } catch (_) {
      // El error queda en el estado, que es lo que muestra la pantalla.
    }
  }
}
