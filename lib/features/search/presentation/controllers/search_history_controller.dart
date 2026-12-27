import 'package:flow_music/core/cache/json_cache.dart';
import 'package:flow_music/features/search/data/search_history_repository.dart';
import 'package:flow_music/features/search/data/search_results_cache.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final searchHistoryControllerProvider =
    NotifierProvider<SearchHistoryController, List<String>>(
      SearchHistoryController.new,
    );

/// Historial de busquedas. Los resultados guardados siguen al historial: se
/// quedan al registrar una busqueda y se borran con ella.
class SearchHistoryController extends Notifier<List<String>> {
  final SearchHistoryRepository _repository = const SearchHistoryRepository();
  Future<void> _pendingOperation = Future.value();

  SearchResultsCache get _results =>
      SearchResultsCache(ref.read(jsonCacheProvider));

  @override
  List<String> build() => _repository.readAll();

  Future<void> record(String query) async {
    final results = _results;
    var expired = const <String>[];
    await _enqueue(() async {
      final previous = _repository.readAll();
      final recent = await _repository.record(query);
      expired = [
        for (final old in previous)
          if (!_repository.contains(old)) old,
      ];
      state = recent;
    });
    await results.keep(query);
    // Lo que sale del historial por antiguedad ya no se podria borrar a mano.
    for (final old in expired) {
      await results.forget(old);
    }
  }

  Future<void> remove(String query) async {
    final results = _results;
    await _enqueue(() async {
      state = await _repository.remove(query);
    });
    await results.forget(query);
  }

  Future<void> clear() async {
    final results = _results;
    await _enqueue(() async {
      await _repository.clear();
      state = const [];
    });
    await results.forgetAll();
  }

  Future<void> _enqueue(Future<void> Function() operation) {
    final result = _pendingOperation.then((_) => operation());
    _pendingOperation = result.catchError((Object _, StackTrace _) {});
    return result;
  }
}
