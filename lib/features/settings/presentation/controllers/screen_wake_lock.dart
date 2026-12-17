import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

final screenWakeLockProvider = Provider<ScreenWakeLock>((_) {
  return ScreenWakeLock((enabled) => WakelockPlus.toggle(enable: enabled));
});

/// Coordinates requests from routes that can overlap during navigation.
class ScreenWakeLock {
  ScreenWakeLock(this._toggle);

  final Future<void> Function(bool enabled) _toggle;
  final _requests = <Object>{};
  bool _applied = false;
  bool _scheduled = false;

  void request(Object owner, {required bool enabled}) {
    final changed = enabled ? _requests.add(owner) : _requests.remove(owner);
    if (!changed || _scheduled) return;

    _scheduled = true;
    scheduleMicrotask(_synchronize);
  }

  Future<void> _synchronize() async {
    try {
      while (_applied != _requests.isNotEmpty) {
        final enabled = _requests.isNotEmpty;
        await _toggle(enabled);
        _applied = enabled;
      }
    } on Exception catch (error) {
      debugPrint('Screen wake lock unavailable: $error');
    } finally {
      _scheduled = false;
    }
  }
}
