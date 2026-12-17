import 'dart:async';

import 'package:audio_service/audio_service.dart' show AudioProcessingState;
import 'package:flow_music/core/audio/mobile_audio_quality.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/history/data/playback_history_entry.dart';
import 'package:flow_music/features/history/presentation/controllers/playback_history_controller.dart';
import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/data/radio_hls_quality.dart';
import 'package:flow_music/features/radio/data/repositories/radio_browser_repository.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_favorites_controller.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_queue_controller.dart';
import 'package:flow_music/features/radio/presentation/pages/radio_player_page.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Reproduce una emisora resolviendo su stream y registrandola en el
/// historial. Las paginas (radio, favoritos, biblioteca) comparten este
/// flujo para evitar duplicar logica.
///
/// Si se pasan [queue] e [index], la lista completa se encola para que el
/// reproductor de radio y el mini player puedan avanzar a la siguiente /
/// anterior emisora.
Future<void> playRadioStation({
  required BuildContext context,
  required WidgetRef ref,
  required RadioStation station,
  List<RadioStation>? queue,
  int? index,
}) async {
  if (!station.isPlayable) return;
  final controller = ref.read(radioQueueControllerProvider.notifier);
  if (queue != null && index != null) {
    controller.enqueue(queue, index);
  } else {
    controller.enqueue([station], 0);
  }
  await _resolveAndPlay(context: context, ref: ref, station: station);
}

/// Abre la pantalla de una emisora del historial y la pone a sonar.
///
/// El historial solo guarda el id (UUID o URL de la señal), asi que la
/// emisora se busca en favoritas, luego en Radio Browser, y si el id es una
/// URL se arma con ella. Si no aparece, se abre la pestaña Radios.
Future<void> openRadioFromHistory({
  required BuildContext context,
  required WidgetRef ref,
  required PlaybackHistoryEntry entry,
  required VoidCallback onNotFound,
}) async {
  final station = await findHistoryStation(
    ref.read(radioFavoritesControllerProvider),
    entry,
    lookup: RadioBrowserRepository().stationByUuid,
  );
  if (!context.mounted) return;
  if (station == null || !station.isPlayable) {
    onNotFound();
    return;
  }
  final playing = flowAudioHandler.mediaItem.value?.id;
  if (playing != entry.id) {
    unawaited(playRadioStation(context: context, ref: ref, station: station));
  }
  await Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const RadioPlayerPage()));
}

/// Emisora para una entrada del historial: favoritas, Radio Browser o la URL
/// guardada como id.
Future<RadioStation?> findHistoryStation(
  List<RadioStation> favorites,
  PlaybackHistoryEntry entry, {
  required Future<RadioStation?> Function(String uuid) lookup,
}) async {
  final id = entry.id.trim();
  if (id.isEmpty) return null;
  for (final station in favorites) {
    if (station.stationUuid == id || station.streamUrl == id) return station;
  }
  final isUrl = id.startsWith('http://') || id.startsWith('https://');
  if (!isUrl) {
    try {
      final found = await lookup(id);
      if (found != null) return found;
    } catch (error) {
      debugPrint('Could not look up radio station $id: $error');
    }
    return null;
  }
  return RadioStation.fromJson({
    'name': entry.title,
    'url': id,
    'country': entry.subtitle,
    'favicon': entry.thumbnailUrl,
  });
}

/// Avanza a la siguiente emisora de la cola y la reproduce.
Future<void> playNextRadioStation({
  required BuildContext context,
  required WidgetRef ref,
}) async {
  final next = ref.read(radioQueueControllerProvider.notifier).next();
  if (next == null) return;
  await _resolveAndPlay(context: context, ref: ref, station: next);
}

/// Retrocede a la emisora anterior de la cola y la reproduce.
Future<void> playPreviousRadioStation({
  required BuildContext context,
  required WidgetRef ref,
}) async {
  final previous = ref.read(radioQueueControllerProvider.notifier).previous();
  if (previous == null) return;
  await _resolveAndPlay(context: context, ref: ref, station: previous);
}

Future<void> _resolveAndPlay({
  required BuildContext context,
  required WidgetRef ref,
  required RadioStation station,
}) async {
  final repository = RadioBrowserRepository();
  final quality = ref.read(mobileAudioQualityProvider(MobileAudioSource.radio));
  final budgetFuture = quality.bitrateBudget();
  final queue = ref.read(radioQueueControllerProvider.notifier);
  final song = ref.read(songController);
  final history = ref.read(playbackHistoryControllerProvider.notifier);
  final request = queue.beginPlaybackRequest();
  try {
    final artwork = repository
        .resolveArtworkUrl(station)
        .timeout(const Duration(seconds: 3), onTimeout: () => null);
    final originalUrl = await repository
        .countClickAndResolveUrl(station)
        .timeout(
          const Duration(seconds: 5),
          onTimeout: () => station.streamUrl,
        );
    final budget = await budgetFuture;
    if (!queue.isCurrentPlaybackRequest(request)) return;
    final variant = await findRadioHlsVariant(
      originalUrl,
      isHls: station.rawData['hls']?.toString() == '1',
      budget: budget,
    );
    final artUrl = await artwork;
    if (!queue.isCurrentPlaybackRequest(request)) return;
    if (song.currentVideoId != null) {
      await song.clearSongPlayback();
      if (!queue.isCurrentPlaybackRequest(request)) return;
    }
    final startup = Stopwatch()..start();
    await flowAudioHandler.playUrl(
      url: variant ?? originalUrl,
      retryUrl: variant == null ? null : originalUrl,
      mimeType: variant == null ? null : 'application/vnd.apple.mpegurl',
      id: station.stationUuid.isEmpty ? originalUrl : station.stationUuid,
      title: station.name,
      artist: [
        if (station.country.isNotEmpty) station.country,
        if (station.codec.isNotEmpty) station.codec,
        if (station.bitrate > 0) '${station.bitrate} kbps',
      ].join(' · '),
      artUrl: artUrl,
    );
    if (!queue.isCurrentPlaybackRequest(request)) return;
    if (budget != null) {
      if (flowAudioHandler.playbackState.value.processingState ==
          AudioProcessingState.ready) {
        quality.recordStart(startup.elapsed);
      } else {
        quality.recordFailure();
      }
    }
    await history.recordRadio(
      stationId: station.stationUuid.isEmpty
          ? station.streamUrl
          : station.stationUuid,
      name: station.name,
      country: station.country,
      artworkUrl: artUrl ?? '',
    );
  } catch (_) {
    if (!context.mounted || !queue.isCurrentPlaybackRequest(request)) return;
    if (await budgetFuture != null) quality.recordFailure();
    if (!context.mounted || !queue.isCurrentPlaybackRequest(request)) return;
    ScaffoldMessenger.maybeOf(
      context,
    )?.showSnackBar(SnackBar(content: Text(LocaleKeys.radio_play_error.tr())));
  }
}
