import 'dart:async';

enum AutoClosePlayback { idle, paused, active }

class AutoCloseTimer {
  AutoCloseTimer({required this.onTimeout, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static const timeout = Duration(minutes: 5);

  final void Function() onTimeout;
  final DateTime Function() _now;

  bool _enabled = false;
  bool _expired = false;
  AutoClosePlayback? _playback;
  DateTime? _deadline;
  Timer? _timer;

  void setEnabled(bool enabled) {
    if (_enabled == enabled) return;
    _enabled = enabled;
    _expired = false;
    if (enabled) {
      if (_playback != null && _playback != AutoClosePlayback.active) {
        _restart();
      }
    } else {
      dispose();
    }
  }

  void updatePlayback(AutoClosePlayback playback) {
    if (_playback == playback) return;
    _playback = playback;
    if (playback == AutoClosePlayback.active) {
      _expired = false;
      dispose();
    } else {
      _restart();
    }
  }

  void recordInteraction() {
    if (_playback == AutoClosePlayback.idle) {
      _expired = false;
      _restart();
    }
  }

  void checkDeadline() {
    final deadline = _deadline;
    if (deadline != null && !_now().isBefore(deadline)) _expire();
  }

  void _restart() {
    if (!_enabled || _expired) return;
    _timer?.cancel();
    _deadline = _now().add(timeout);
    _timer = Timer(timeout, _expire);
  }

  void _expire() {
    _expired = true;
    dispose();
    onTimeout();
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _deadline = null;
  }
}
