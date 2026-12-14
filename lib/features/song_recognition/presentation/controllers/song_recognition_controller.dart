import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flutter/foundation.dart';

enum SongRecognitionPhase { listening, found, failed }

/// Estado de un reconocimiento: escuchando, encontrada o fallo.
class SongRecognitionController extends ChangeNotifier {
  SongRecognitionController({
    required Future<RecognizedSong> Function() recognize,
    SongRecognitionService service = const SongRecognitionService(),
  }) : _recognize = recognize,
       _service = service;

  final Future<RecognizedSong> Function() _recognize;
  final SongRecognitionService _service;

  SongRecognitionPhase _phase = SongRecognitionPhase.listening;
  RecognizedSong? _song;
  SongRecognitionFailure? _failure;
  int _attempt = 0;
  bool _disposed = false;

  SongRecognitionPhase get phase => _phase;
  RecognizedSong? get song => _song;
  SongRecognitionFailure? get failure => _failure;

  /// Empieza (o repite) el reconocimiento. Solo cuenta el intento mas nuevo.
  Future<void> start() async {
    final attempt = ++_attempt;
    _phase = SongRecognitionPhase.listening;
    _song = null;
    _failure = null;
    notifyListeners();

    SongRecognitionPhase phase;
    RecognizedSong? song;
    SongRecognitionFailure? failure;
    try {
      song = await _recognize();
      phase = SongRecognitionPhase.found;
    } on SongRecognitionException catch (error) {
      if (error.failure == SongRecognitionFailure.cancelled) return;
      phase = SongRecognitionPhase.failed;
      failure = error.failure;
    } catch (error) {
      debugPrint('Song recognition failed: $error');
      phase = SongRecognitionPhase.failed;
      failure = SongRecognitionFailure.error;
    }
    if (_disposed || attempt != _attempt) return;
    _phase = phase;
    _song = song;
    _failure = failure;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_phase == SongRecognitionPhase.listening) _service.cancel();
    super.dispose();
  }
}
