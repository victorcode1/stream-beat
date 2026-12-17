import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:audio_service/audio_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/features/settings/presentation/widgets/keep_screen_on_scope.dart';
import 'package:flow_music/features/space_station/presentation/iss_globe_satellite.dart';
import 'package:flow_music/core/utils/adaptive_layout.dart';
import 'package:flow_music/core/theme/player_dark_theme.dart';
import 'package:flow_music/core/audio/audio_playing_provider.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/sharing/station_share_service.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/flow_mix/presentation/controllers/flow_mix_controller.dart';
import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_favorites_controller.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_queue_controller.dart';
import 'package:flow_music/features/radio/presentation/utils/play_radio_station.dart';
import 'package:flow_music/features/radio/presentation/widgets/country_stations_sheet.dart';
import 'package:flow_music/features/radio/presentation/widgets/particle_globe.dart';
import 'package:flow_music/features/radio/presentation/widgets/radio_playlist_actions.dart';
import 'package:flow_music/features/radio/presentation/widgets/station_links.dart';
import 'package:flow_music/features/settings/presentation/controllers/particle_sphere_controller.dart';
import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flow_music/features/song_recognition/presentation/widgets/song_recognition_view.dart';
import 'package:flow_music/shared/widgets/particle_sphere.dart';
import 'package:flow_music/shared/widgets/playing_bars_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Reproductor grande de emisoras, equivalente a la pantalla de cancion.
///
/// Muestra la portada, el nombre y los datos de la emisora actual y permite
/// pausar / reanudar, pasar a la siguiente / anterior emisora de la cola y
/// marcarla como favorita. Conserva su propio `Scaffold` + `AppBar`, pero se
/// renderiza dentro del shell `HomePage` para mantener visible la navegacion
/// principal.
class RadioPlayerPage extends ConsumerStatefulWidget {
  const RadioPlayerPage({super.key, this.initialStation});

  final RadioStation? initialStation;

  @override
  ConsumerState<RadioPlayerPage> createState() => _RadioPlayerPageState();
}

class _RadioPlayerPageState extends ConsumerState<RadioPlayerPage> {
  @override
  void initState() {
    super.initState();
    final station = widget.initialStation;
    if (station == null) return;
    ref.read(radioQueueControllerProvider.notifier).enqueue([station], 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(playRadioStation(context: context, ref: ref, station: station));
    });
  }

  @override
  Widget build(BuildContext context) {
    // Siempre oscuro: tambien cuando se abre fuera del shell (enlace
    // compartido o recomendacion diaria).
    return Theme(
      data: playerOnDarkTheme(Theme.of(context)),
      child: Builder(builder: _buildPage),
    );
  }

  Widget _buildPage(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final radioQueue = ref.watch(radioQueueControllerProvider);
    final flowMix = ref.watch(flowMixControllerProvider);
    final station = radioQueue.current;

    final page = Scaffold(
      // Translucido para que se vea el fondo de particulas de la app.
      backgroundColor: colors.surface.withValues(alpha: 0.58),
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        foregroundColor: Colors.white,
        iconTheme: const IconThemeData(color: Colors.white),
        actionsIconTheme: const IconThemeData(color: Colors.white),
        leadingWidth: 64,
        leading: Center(
          child: _GlassPill(
            child: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded),
              onPressed: () => Navigator.of(context).maybePop(),
            ),
          ),
        ),
        actions: [
          if (station != null)
            _GlassPill(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (SongRecognitionService.supportsRadio)
                    IconButton(
                      tooltip: LocaleKeys.recognize_radio_song.tr(),
                      icon: const Icon(Icons.graphic_eq_rounded),
                      onPressed: () => showRadioRecognitionSheet(
                        context,
                        streamUrl: station.streamUrl,
                        stationName: station.name,
                      ),
                    ),
                  Builder(
                    builder: (shareContext) => IconButton(
                      tooltip: LocaleKeys.share_station.tr(),
                      icon: const Icon(Icons.share_rounded),
                      onPressed: () => ref
                          .read(stationShareServiceProvider)
                          .shareStation(
                            originContext: shareContext,
                            station: station,
                          ),
                    ),
                  ),
                  IconButton(
                    tooltip: LocaleKeys.add_to_playlist.tr(),
                    icon: const Icon(Icons.playlist_add_rounded),
                    onPressed: () => showAddToRadioPlaylistFlow(
                      context: context,
                      ref: ref,
                      station: station,
                    ),
                  ),
                  _FavoriteStationButton(station: station),
                  StationActionsMenu(station: station),
                ],
              ),
            ),
          const SizedBox(width: 12),
        ],
      ),
      body: StreamBuilder<MediaItem?>(
        stream: flowAudioHandler.mediaItem,
        builder: (context, snapshot) {
          final item = snapshot.data;
          final title = item?.title ?? station?.name ?? '';
          final subtitle = item?.artist ?? _stationSubtitle(station);
          final artUri = item?.artUri?.toString() ?? station?.artworkUrl ?? '';

          final wide = useFlowWideLayout(context);
          final globe = _CountryGlobe(
            station: station,
            onStationSelected: (stations, index) => playRadioStation(
              context: context,
              ref: ref,
              station: stations[index],
              queue: stations,
              index: index,
            ),
          );
          final info = <Widget>[
            if (artUri.isNotEmpty)
              // En escritorio y web el logo va encima del nombre,
              // alineado con el; en el telefono, centrado.
              Align(
                alignment: wide
                    ? AlignmentDirectional.centerStart
                    : AlignmentDirectional.center,
                child: Padding(
                  padding: EdgeInsets.only(bottom: wide ? 14 : 0),
                  child: _StationAvatar(artUri: artUri, colors: colors),
                ),
              ),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w900,
                letterSpacing: -0.6,
              ),
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            const SizedBox(height: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _LiveBadge(colors: colors),
                if (station != null &&
                    flowMix.ownsQueue(radioQueue.stations) &&
                    flowMix.contains(station)) ...[
                  const SizedBox(width: 8),
                  _FlowMixFeedbackButton(
                    station: station,
                    hasNext: radioQueue.hasNext,
                  ),
                ],
              ],
            ),
          ];
          return Stack(
            children: [
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 28),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height:
                            MediaQuery.paddingOf(context).top + kToolbarHeight,
                      ),
                      if (wide)
                        // Escritorio y web: el planeta ocupa todo el alto y
                        // la emisora va encima, abajo a la izquierda.
                        Expanded(
                          child: Stack(
                            children: [
                              Positioned.fill(child: globe),
                              Align(
                                alignment: AlignmentDirectional.bottomStart,
                                // Ancho limitado para no tapar el planeta.
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    maxWidth: 440,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: info,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        Expanded(child: globe),
                        const SizedBox(height: 12),
                        ...info,
                      ],
                      const SizedBox(height: 28),
                      _Controls(
                        hasNext: radioQueue.hasNext,
                        hasPrevious: radioQueue.hasPrevious,
                        onNext: radioQueue.hasNext
                            ? () => playNextRadioStation(
                                context: context,
                                ref: ref,
                              )
                            : null,
                        onPrevious: radioQueue.hasPrevious
                            ? () => playPreviousRadioStation(
                                context: context,
                                ref: ref,
                              )
                            : null,
                      ),
                      StreamBuilder<PlaybackState>(
                        stream: flowAudioHandler.playbackState,
                        initialData: flowAudioHandler.playbackState.value,
                        builder: (context, snapshot) {
                          if (snapshot.data?.processingState !=
                              AudioProcessingState.error) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(
                              LocaleKeys.radio_play_interrupted.tr(),
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.error,
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
    return KeepScreenOnScope(child: page);
  }

  String _stationSubtitle(RadioStation? station) {
    if (station == null) return '';
    return [
      if (station.country.isNotEmpty) station.country,
      if (station.codec.isNotEmpty) station.codec,
      if (station.bitrate > 0) '${station.bitrate} kbps',
    ].join(' · ');
  }
}

/// Planeta de particulas para cambiar de pais: mira al pais de la emisora y
/// al tocar otra bandera muestra sus emisoras.
class _CountryGlobe extends ConsumerWidget {
  const _CountryGlobe({required this.station, required this.onStationSelected});

  final RadioStation? station;
  final CountryStationSelected onStationSelected;

  RadioCountry? get _country {
    final current = station;
    if (current == null) return null;
    return findRadioCountryByCode(current.countryCode) ??
        (current.country.isEmpty ? null : findRadioCountry(current.country));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final globe = ParticleGlobe(
      countries: radioCountries,
      satellite: watchIssGlobeSatellite(context, ref),
      currentCountry: _country,
      onCountrySelected: (country) => showCountryStationsSheet(
        context,
        country: country,
        onSelected: onStationSelected,
      ),
    );
    return LayoutBuilder(
      builder: (context, constraints) => Center(
        child: SizedBox.square(
          dimension: math.min(constraints.maxWidth, constraints.maxHeight),
          // La esfera de fondo vuela hasta aqui y se vuelve el planeta.
          child: PlanetMorphAnchor(
            delay: ref.read(particleSphereEnabledProvider)
                ? const Duration(milliseconds: 650)
                : Duration.zero,
            child: globe,
          ),
        ),
      ),
    );
  }
}

class _FlowMixFeedbackButton extends ConsumerStatefulWidget {
  const _FlowMixFeedbackButton({required this.station, required this.hasNext});

  final RadioStation station;
  final bool hasNext;

  @override
  ConsumerState<_FlowMixFeedbackButton> createState() =>
      _FlowMixFeedbackButtonState();
}

class _FlowMixFeedbackButtonState
    extends ConsumerState<_FlowMixFeedbackButton> {
  bool _isSaving = false;

  Future<void> _submit() async {
    if (_isSaving || !widget.hasNext) return;
    setState(() => _isSaving = true);
    await ref
        .read(flowMixControllerProvider.notifier)
        .lessLikeThis(widget.station);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text(LocaleKeys.flow_mix_less_confirmation.tr()),
        duration: const Duration(seconds: 2),
      ),
    );
    await playNextRadioStation(context: context, ref: ref);
    if (mounted) setState(() => _isSaving = false);
  }

  @override
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      key: const Key('flow-mix-less-like-this'),
      onPressed: _isSaving || !widget.hasNext ? null : _submit,
      style: FilledButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      ),
      icon: _isSaving
          ? const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.thumb_down_alt_outlined),
      label: Text(LocaleKeys.flow_mix_less_like_this.tr()),
    );
  }
}

/// Portada a todo lo ancho, como el banner de Shazam: arriba un velo oscuro
/// para que se lean la barra de estado y los botones, y abajo un degradado que
/// la funde con la superficie donde van el titulo y los controles.
/// Logo de la emisora en un circulo; si no carga, no ocupa espacio.
class _StationAvatar extends StatelessWidget {
  const _StationAvatar({required this.artUri, required this.colors});

  final String artUri;
  final ColorScheme colors;

  static const double _size = 76;

  @override
  Widget build(BuildContext context) {
    return Image.network(
      artUri,
      width: _size,
      height: _size,
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
      frameBuilder: (context, child, frame, loadedSync) {
        if (frame == null && !loadedSync) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: 18),
          child: Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: colors.primary.withValues(alpha: 0.7),
                width: 2,
              ),
              boxShadow: [
                BoxShadow(
                  color: colors.primary.withValues(alpha: 0.35),
                  blurRadius: 24,
                ),
              ],
            ),
            padding: const EdgeInsets.all(3),
            child: ClipOval(child: child),
          ),
        );
      },
    );
  }
}

/// Capsula translucida para que los iconos se lean sobre cualquier portada.
class _GlassPill extends StatelessWidget {
  const _GlassPill({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(28),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: ColoredBox(
          color: Colors.black.withValues(alpha: 0.28),
          child: child,
        ),
      ),
    );
  }
}

class _LiveBadge extends StatelessWidget {
  const _LiveBadge({required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: colors.primary.withValues(alpha: 0.15),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          StreamBuilder<PlaybackState>(
            stream: flowAudioHandler.playbackState,
            initialData: flowAudioHandler.playbackState.value,
            builder: (context, snapshot) {
              final state = snapshot.data;
              return PlayingBarsIndicator(
                isPlaying: state != null && isAudiblePlayback(state),
                color: colors.primary,
                size: 14,
              );
            },
          ),
          const SizedBox(width: 8),
          Text(
            LocaleKeys.live.tr(),
            style: TextStyle(
              color: colors.primary,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.2,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.hasNext,
    required this.hasPrevious,
    required this.onNext,
    required this.onPrevious,
  });

  final bool hasNext;
  final bool hasPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        IconButton(
          iconSize: 40,
          onPressed: onPrevious,
          icon: Icon(
            Icons.skip_previous_rounded,
            color: hasPrevious
                ? colors.onSurface
                : colors.onSurface.withValues(alpha: 0.3),
          ),
        ),
        StreamBuilder<PlaybackState>(
          stream: flowAudioHandler.playbackState,
          initialData: flowAudioHandler.playbackState.value,
          builder: (context, snapshot) {
            final state = snapshot.data;
            final processing = state?.processingState;
            final isBuffering =
                processing == AudioProcessingState.loading ||
                processing == AudioProcessingState.buffering;
            final isPlaying = !isBuffering && (state?.playing ?? false);
            return GestureDetector(
              onTap: isBuffering
                  ? null
                  : () {
                      if (isPlaying) {
                        flowAudioHandler.pause();
                      } else {
                        flowAudioHandler.play();
                      }
                    },
              child: Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [colors.primary, colors.secondary],
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: colors.primary.withValues(alpha: 0.45),
                      blurRadius: 22,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: isBuffering
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: colors.onPrimary,
                        ),
                      )
                    : Icon(
                        isPlaying
                            ? Icons.pause_rounded
                            : Icons.play_arrow_rounded,
                        color: colors.onPrimary,
                        size: 40,
                      ),
              ),
            );
          },
        ),
        IconButton(
          iconSize: 40,
          onPressed: onNext,
          icon: Icon(
            Icons.skip_next_rounded,
            color: hasNext
                ? colors.onSurface
                : colors.onSurface.withValues(alpha: 0.3),
          ),
        ),
      ],
    );
  }
}

class _FavoriteStationButton extends ConsumerWidget {
  const _FavoriteStationButton({required this.station});

  final RadioStation station;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final favorites = ref.watch(radioFavoritesControllerProvider);
    final isFavorite = favorites.any((s) => _idOf(s) == _idOf(station));

    return IconButton(
      tooltip: isFavorite
          ? LocaleKeys.remove_from_favorites.tr()
          : LocaleKeys.add_to_favorites.tr(),
      icon: Icon(
        isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
        color: colors.primary,
      ),
      onPressed: () async {
        final added = await ref
            .read(radioFavoritesControllerProvider.notifier)
            .toggle(station);
        if (!context.mounted) return;
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          SnackBar(
            content: Text(
              added
                  ? LocaleKeys.added_to_favorites.tr()
                  : LocaleKeys.removed_from_favorites.tr(),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      },
    );
  }

  String _idOf(RadioStation station) =>
      station.stationUuid.isEmpty ? station.streamUrl : station.stationUuid;
}
