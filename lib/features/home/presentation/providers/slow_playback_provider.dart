import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/connectivity/internet_status_provider.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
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
  return flowAudioHandler.playbackState.map(_isWaiting).distinct();
});

bool _isWaiting(PlaybackState state) => switch (state.processingState) {
  AudioProcessingState.loading => true,
  AudioProcessingState.buffering => state.playing,
  _ => false,
};

/// Pista que el reproductor ya tiene y si aun espera su audio.
///
/// Van juntas para que un cambio de pista no pase por un estado intermedio que
/// reinicie la cuenta. `id` es `null` si el reproductor esta inactivo o fallo:
/// `mediaItem` conserva la pista anterior, pero ya no se reproduce.
typedef PlayerSource = ({String? id, bool waiting});

final playerSourceProvider = StreamProvider.autoDispose<PlayerSource>((ref) {
  return flowAudioHandler.playbackState.map((state) {
    final id = switch (state.processingState) {
      AudioProcessingState.idle || AudioProcessingState.error => null,
      _ => flowAudioHandler.mediaItem.value?.id,
    };
    return (id: id, waiting: _isWaiting(state));
  }).distinct();
});

/// Id del audio de red que el usuario espera oir, o `null` si no espera nada.
///
/// Es el mismo al buscar el enlace y al cargarlo, asi la cuenta no se reinicia
/// entre una fase y otra.
final _awaitedAudioIdProvider = Provider.autoDispose<String?>((ref) {
  final requestedId = ref.watch(songController.select(_requestedNetworkSong));
  final source = ref.watch(playerSourceProvider).asData?.value;
  final networkId = ref.watch(networkAudioIdProvider).asData?.value;

  // Hasta que el reproductor recibe la cancion, su estado es el de la anterior.
  if (requestedId != null && requestedId != source?.id) return requestedId;
  return source?.waiting == true ? networkId : null;
});

String? _requestedNetworkSong(SongController controller) {
  final isLocal =
      controller.hasOfflineCurrentAudio || controller.hasDownloadedCurrentAudio;
  if (!controller.isLoading || isLocal) return null;
  if (controller.currentMode != PlaybackMode.audio) return null;
  return controller.currentVideoId;
}

final slowPlaybackProvider = FutureProvider.autoDispose<bool>((ref) async {
  final internet = ref.watch(internetStatusProvider).asData?.value;
  if (internet != InternetStatus.online) return false;
  if (ref.watch(_awaitedAudioIdProvider) == null) return false;

  // Restart the delay if the user selects another source or playback recovers.
  final result = Completer<bool>();
  final timer = Timer(const Duration(seconds: 5), () => result.complete(true));
  ref.onDispose(() {
    timer.cancel();
    if (!result.isCompleted) result.complete(false);
  });
  return result.future;
});
