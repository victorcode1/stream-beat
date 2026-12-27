import 'package:flow_music/core/audio/recent_audio_stub.dart'
    if (dart.library.io) 'package:flow_music/core/audio/recent_audio_io.dart';
import 'package:flow_music/core/connectivity/network_change_watcher.dart';

/// Copia guardada de [videoId] que conviene usar ahora.
///
/// Una copia en calidad baja solo se usa con datos moviles o sin red: con wifi
/// se vuelve a pedir la cancion y la copia buena reemplaza a la baja.
Future<RecentAudio?> usableRecentAudio(
  String videoId,
  Future<ConnectionTypes> Function() connectionTypes,
) async {
  final saved = await recentAudioFor(videoId);
  if (saved == null || saved.fullQuality) return saved;
  final limited =
      await isOnlyMobileData(connectionTypes) ||
      await hasNoNetwork(connectionTypes);
  return limited ? saved : null;
}
