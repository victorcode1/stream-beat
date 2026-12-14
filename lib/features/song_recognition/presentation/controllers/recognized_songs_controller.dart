import 'package:flow_music/features/song_recognition/data/recognized_songs_repository.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final recognizedSongsControllerProvider =
    NotifierProvider<RecognizedSongsController, List<RecognizedSongEntry>>(
      RecognizedSongsController.new,
    );

/// Lista de canciones reconocidas. Las escrituras van en orden para que dos
/// reconocimientos seguidos no se pisen.
class RecognizedSongsController extends Notifier<List<RecognizedSongEntry>> {
  final RecognizedSongsRepository _repository =
      const RecognizedSongsRepository();
  Future<void> _pendingOperation = Future.value();

  @override
  List<RecognizedSongEntry> build() => _repository.readAll();

  Future<void> record(RecognizedSongEntry entry) => _enqueue(() async {
    state = await _repository.record(entry);
  });

  Future<void> remove(RecognizedSongEntry entry) => _enqueue(() async {
    state = await _repository.remove(entry);
  });

  Future<void> clear() => _enqueue(() async {
    await _repository.clear();
    state = const [];
  });

  Future<void> _enqueue(Future<void> Function() operation) {
    final result = _pendingOperation.then((_) => operation());
    _pendingOperation = result.catchError((Object _, StackTrace _) {});
    return result;
  }
}
