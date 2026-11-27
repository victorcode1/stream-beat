import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/connectivity/internet_status_provider.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:internet_connection_monitor/internet_connection_monitor.dart';

final networkAudioIdProvider = StreamProvider.autoDispose<String?>((ref) {
  return flowAudioHandler.mediaItem
      .map(
        (item) => item?.extras?[networkAudioExtraKey] == true ? item?.id : null,
      )
      .distinct();
});

final audioWaitingProvider = StreamProvider.autoDispose<bool>((ref) {
  return flowAudioHandler.playbackState
      .map(
        (state) => switch (state.processingState) {
          AudioProcessingState.loading => true,
          AudioProcessingState.buffering => state.playing,
          _ => false,
        },
      )
      .distinct();
});

final slowPlaybackProvider = FutureProvider.autoDispose<bool>((ref) async {
  final internet = ref.watch(internetStatusProvider).asData?.value;
  if (internet != InternetStatus.online) return false;

  final itemId = ref.watch(networkAudioIdProvider).asData?.value;
  final waiting = ref.watch(audioWaitingProvider).asData?.value;
  if (itemId == null || waiting != true) return false;

  // Restart the delay if the user selects another source or playback recovers.
  final result = Completer<bool>();
  final timer = Timer(const Duration(seconds: 5), () => result.complete(true));
  ref.onDispose(() {
    timer.cancel();
    if (!result.isCompleted) result.complete(false);
  });
  return result.future;
});
