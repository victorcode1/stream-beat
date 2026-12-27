import 'package:flow_music/features/home/presentation/providers/slow_playback_provider.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// La cancion elegida aun no suena: se busca su enlace, el reproductor llena
/// el bufer o reintenta tras un fallo de red.
final songLoadingProvider = Provider.autoDispose<bool>((ref) {
  final resolving = ref.watch(
    songController.select((controller) => controller.isLoading),
  );
  final waiting = ref.watch(audioWaitingProvider).asData?.value ?? false;
  return resolving || waiting;
});
