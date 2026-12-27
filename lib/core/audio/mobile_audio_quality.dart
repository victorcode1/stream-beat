import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flow_music/features/settings/presentation/controllers/mobile_audio_quality_controller.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

enum MobileAudioSource { radio, music }

final mobileAudioQualityProvider =
    Provider.family<MobileAudioQuality, MobileAudioSource>((ref, source) {
      return MobileAudioQuality(
        enabled: () => ref.read(mobileAudioQualityEnabledProvider),
        connectionTypes: () => Connectivity().checkConnectivity(),
      );
    });

/// Presupuesto con datos moviles mientras la red no demuestre ser rapida.
const _slowNetworkBudget = 64000;

/// Presupuesto tras dos arranques rapidos. La pista normal de 128 kbps declara
/// su pico, no su media: el m4a de YouTube anuncia entre 130 y 149 kbps y las
/// variantes HLS de las emisoras suman ademas la envoltura.
const _fastNetworkBudget = 160000;

/// Uses recent audio startup times on cellular as a playback heuristic.
class MobileAudioQuality {
  MobileAudioQuality({
    required bool Function() enabled,
    required Future<List<ConnectivityResult>> Function() connectionTypes,
    DateTime Function()? now,
  }) : _enabled = enabled,
       _connectionTypes = connectionTypes,
       _now = now ?? DateTime.now;

  final bool Function() _enabled;
  final Future<List<ConnectivityResult>> Function() _connectionTypes;
  final DateTime Function() _now;
  DateTime? _lastStart;
  int _fastStarts = 0;

  Future<int?> bitrateBudget() async {
    if (!_enabled()) {
      recordFailure();
      return null;
    }
    try {
      final types = await _connectionTypes().timeout(
        const Duration(milliseconds: 300),
      );
      if (!_enabled() ||
          !types.contains(ConnectivityResult.mobile) ||
          types.contains(ConnectivityResult.wifi) ||
          types.contains(ConnectivityResult.ethernet)) {
        recordFailure();
        return null;
      }
      final last = _lastStart;
      if (last != null &&
          _now().difference(last) > const Duration(minutes: 3)) {
        recordFailure();
      }
      return _fastStarts >= 2 ? _fastNetworkBudget : _slowNetworkBudget;
    } on Exception {
      recordFailure();
      return null;
    }
  }

  void recordStart(Duration elapsed) {
    _lastStart = _now();
    if (elapsed > const Duration(seconds: 3)) {
      _fastStarts = 0;
    } else if (elapsed <= const Duration(seconds: 1) && _fastStarts < 2) {
      _fastStarts++;
    }
  }

  void recordFailure() {
    _fastStarts = 0;
    _lastStart = null;
  }
}

/// Chooses the best known bitrate within budget, or the lightest available.
T? pickBitrateWithinBudget<T>(
  Iterable<T> choices,
  int budget,
  int Function(T) bitrateOf,
) {
  T? best;
  T? lightest;
  var bestBitrate = 0;
  int? lightestBitrate;
  for (final choice in choices) {
    final bitrate = bitrateOf(choice);
    if (bitrate <= 0) continue;
    if (lightestBitrate == null || bitrate < lightestBitrate) {
      lightest = choice;
      lightestBitrate = bitrate;
    }
    if (bitrate <= budget && bitrate > bestBitrate) {
      best = choice;
      bestBitrate = bitrate;
    }
  }
  return best ?? lightest;
}
