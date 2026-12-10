import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_to_text.dart';

enum VoiceSearchPhase { preparing, listening, finishing, done, unavailable }

class VoiceSearchController extends ChangeNotifier {
  static final _speech = SpeechToText();
  static VoiceSearchController? _active;

  VoiceSearchPhase phase = VoiceSearchPhase.preparing;
  String transcript = '';
  double intensity = 0;

  double? _quietestLevel;
  double? _loudestLevel;
  bool _closed = false;
  Future<void>? _starting;
  Future<void>? _stopping;
  Timer? _startTimeout;
  Timer? _finalTimeout;

  Future<void> start() {
    if (_active != null) {
      _setPhase(VoiceSearchPhase.unavailable);
      return Future.value();
    }

    _active = this;
    return _starting = _start();
  }

  Future<void> _start() async {
    try {
      // The plugin retains these callbacks across sessions. Route them to
      // the controller that owns the microphone when each event arrives.
      final available = await _speech.initialize(
        options: [SpeechToText.androidNoBluetooth],
        onStatus: (status) => _active?._onStatus(status),
        onError: (error) => _active?._onError(error.errorMsg),
      );
      if (_closed) return;
      if (!available) {
        _setPhase(VoiceSearchPhase.unavailable);
        return;
      }

      await _speech.listen(
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.search,
          listenFor: const Duration(seconds: 25),
          pauseFor: const Duration(seconds: 4),
          partialResults: true,
        ),
        onResult: (result) {
          if (!_acceptsEvents) return;
          transcript = result.recognizedWords.trim();
          notifyListeners();
        },
        onSoundLevelChange: _onSoundLevel,
      );
      if (!_closed && phase == VoiceSearchPhase.preparing) {
        _startTimeout = Timer(const Duration(seconds: 3), () {
          _setPhase(VoiceSearchPhase.unavailable);
        });
      }
    } catch (_) {
      if (!_closed) _setPhase(VoiceSearchPhase.unavailable);
    }
  }

  bool get _acceptsEvents =>
      !_closed &&
      phase != VoiceSearchPhase.done &&
      phase != VoiceSearchPhase.unavailable;

  void finish() {
    if (phase != VoiceSearchPhase.listening || _closed) return;
    _waitForFinalResult();
    _stopping = _stop();
  }

  Future<void> _stop() async {
    try {
      await _speech.stop();
    } catch (_) {
      _onError();
    }
  }

  void _waitForFinalResult() {
    _setPhase(VoiceSearchPhase.finishing);
    _finalTimeout ??= Timer(const Duration(seconds: 3), _complete);
  }

  void _onStatus(String status) {
    if (!_acceptsEvents) return;
    switch (status) {
      case SpeechToText.listeningStatus:
        if (phase == VoiceSearchPhase.preparing) {
          _setPhase(VoiceSearchPhase.listening);
        }
      case SpeechToText.notListeningStatus:
        if (phase == VoiceSearchPhase.listening) _waitForFinalResult();
      case SpeechToText.doneStatus:
        _complete();
    }
  }

  void _onError([String? message]) {
    if (!_acceptsEvents) return;
    if (transcript.isNotEmpty ||
        message == 'error_no_match' ||
        message == 'error_speech_timeout') {
      _complete();
    } else {
      _finalTimeout?.cancel();
      _setPhase(VoiceSearchPhase.unavailable);
    }
  }

  void _complete() {
    if (!_acceptsEvents) return;
    _finalTimeout?.cancel();
    _setPhase(VoiceSearchPhase.done);
  }

  void _onSoundLevel(double level) {
    if (_closed || phase != VoiceSearchPhase.listening || !level.isFinite) {
      return;
    }

    final floor = _quietestLevel = math.min(_quietestLevel ?? level, level);
    final peak = _loudestLevel = math.max(_loudestLevel ?? level, level);
    final range = (peak - floor).clamp(8.0, double.infinity);
    intensity = (level - floor) / range;
    notifyListeners();
  }

  void _setPhase(VoiceSearchPhase next) {
    _startTimeout?.cancel();
    phase = next;
    if (next != VoiceSearchPhase.listening) intensity = 0;
    notifyListeners();
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _startTimeout?.cancel();
    _finalTimeout?.cancel();
    if (!identical(_active, this)) return;

    try {
      await _starting;
      await _stopping;
      if (_speech.isAvailable) await _speech.cancel();
    } catch (_) {
      // Release ownership even if the platform recognizer has gone away.
    } finally {
      _active = null;
    }
  }
}
