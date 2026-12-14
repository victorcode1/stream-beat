import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:audio_service/audio_service.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/radio/data/models/radio_country.dart';
import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_favorites_controller.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_queue_controller.dart';
import 'package:flow_music/features/radio/presentation/utils/play_radio_station.dart';
import 'package:flow_music/features/radio/presentation/widgets/country_stations_sheet.dart';
import 'package:flow_music/features/radio/presentation/widgets/particle_globe.dart';
import 'package:flow_music/features/search/presentation/widgets/search_song.dart';
import 'package:flow_music/features/settings/presentation/controllers/particle_sphere_controller.dart';
import 'package:flow_music/features/song_recognition/data/song_recognition_service.dart';
import 'package:flow_music/features/song_recognition/presentation/widgets/song_recognition_view.dart';
import 'package:flow_music/features/radio/presentation/widgets/radio_playlist_actions.dart';
import 'package:flow_music/shared/widgets/particle_sphere.dart';
import 'package:flow_music/shared/widgets/playing_bars_indicator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Reproductor grande de emisoras, equivalente a la pantalla de cancion.
///
/// Muestra la portada, el nombre y los datos de la emisora actual y permite
/// pausar / reanudar, pasar a la siguiente / anterior emisora de la cola y
/// marcarla como favorita. Es autonomo (su propio `Scaffold` + `AppBar` con
/// boton de retroceso) porque se abre con `Navigator.push` desde el mini
/// player, fuera del shell `HomePage`.
class RadioPlayerPage extends ConsumerStatefulWidget {
  const RadioPlayerPage({super.key});

  @override
  ConsumerState<RadioPlayerPage> createState() => _RadioPlayerPageState();
}

class _RadioPlayerPageState extends ConsumerState<RadioPlayerPage> {
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final radioQueue = ref.watch(radioQueueControllerProvider);
    final station = radioQueue.current;

    return Scaffold(
      // La portada se desvanece sobre el fondo global de StreamBeat.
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
                        onSearch: (text) => showSearch(
                          context: context,
                          delegate: ViewSearchDelegate(searchImmediately: true),
                          query: text,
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

          final controls = _Controls(
            wide: false,
            hasNext: radioQueue.hasNext,
            hasPrevious: radioQueue.hasPrevious,
            onNext: radioQueue.hasNext
                ? () => playNextRadioStation(context: context, ref: ref)
                : null,
            onPrevious: radioQueue.hasPrevious
                ? () => playPreviousRadioStation(context: context, ref: ref)
                : null,
          );
          final info = _StationInfo(
            artUri: artUri,
            title: title,
            subtitle: subtitle,
            colors: colors,
          );

          return LayoutBuilder(
            builder: (context, constraints) {
              // Escritorio y web: portada cuadrada junto a la informacion, en
              // vez de estirar un logo pequeno a todo lo ancho.
              if (constraints.maxWidth >= _wideBreakpoint) {
                return _WideLayout(
                  artUri: artUri,
                  colors: colors,
                  info: info,
                  controls: controls.copyWith(wide: true),
                  constraints: constraints,
                );
              }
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
                                MediaQuery.paddingOf(context).top +
                                kToolbarHeight,
                          ),
                          Expanded(
                            child: _CountryGlobe(
                              station: station,
                              onStationSelected: (stations, index) =>
                                  playRadioStation(
                                    context: context,
                                    ref: ref,
                                    station: stations[index],
                                    queue: stations,
                                    index: index,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 12),
                          info,
                          const SizedBox(height: 28),
                          controls,
                          const SizedBox(height: 40),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
    );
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

const double _wideBreakpoint = 840;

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
    final theme = Theme.of(context);
    final globe = ParticleGlobe(
      countries: radioCountries,
      currentCountry: _country,
      onCountrySelected: (country) => showCountryStationsSheet(
        context,
        country: country,
        onSelected: onStationSelected,
      ),
    );
    return Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) => Center(
              child: SizedBox.square(
                dimension: math.min(
                  constraints.maxWidth,
                  constraints.maxHeight,
                ),
                // La esfera de fondo vuela hasta aqui y se vuelve el planeta.
                child: PlanetMorphAnchor(
                  delay: ref.read(particleSphereEnabledProvider)
                      ? const Duration(milliseconds: 650)
                      : Duration.zero,
                  child: globe,
                ),
              ),
            ),
          ),
        ),
        Text(
          LocaleKeys.radio_globe_hint.tr(),
          textAlign: TextAlign.center,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Titulo, datos tecnicos y la insignia "En vivo" de la emisora.
class _StationInfo extends StatelessWidget {
  const _StationInfo({
    required this.artUri,
    required this.title,
    required this.subtitle,
    required this.colors,
    this.large = false,
  });

  /// Imagen de la emisora; se muestra como avatar circular si existe.
  final String artUri;
  final String title;
  final String subtitle;
  final ColorScheme colors;
  final bool large;

  _StationInfo asLarge() => _StationInfo(
    artUri: artUri,
    title: title,
    subtitle: subtitle,
    colors: colors,
    large: true,
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleStyle = large
        ? theme.textTheme.displaySmall
        : theme.textTheme.headlineMedium;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (large) ...[_LiveBadge(colors: colors), const SizedBox(height: 18)],
        if (!large && artUri.isNotEmpty)
          _StationAvatar(artUri: artUri, colors: colors),
        Text(
          title,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: titleStyle?.copyWith(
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
        if (!large) ...[const SizedBox(height: 16), _LiveBadge(colors: colors)],
      ],
    );
  }
}

/// Diseno ancho: la portada desenfocada llena el fondo y encima van la
/// caratula cuadrada y la columna de informacion y controles.
class _WideLayout extends StatelessWidget {
  const _WideLayout({
    required this.artUri,
    required this.colors,
    required this.info,
    required this.controls,
    required this.constraints,
  });

  final String artUri;
  final ColorScheme colors;
  final _StationInfo info;
  final _Controls controls;
  final BoxConstraints constraints;

  @override
  Widget build(BuildContext context) {
    final cover = math.min(
      420.0,
      math.min(constraints.maxHeight * 0.58, constraints.maxWidth * 0.38),
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: RadialGradient(
              radius: 1.1,
              colors: [
                colors.surface.withValues(alpha: 0.1),
                colors.surface.withValues(alpha: 0.75),
              ],
            ),
          ),
        ),
        SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 48),
                child: Row(
                  children: [
                    if (artUri.isNotEmpty) ...[
                      _CoverCard(artUri: artUri, colors: colors, size: cover),
                      const SizedBox(width: 56),
                    ],
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          info.asLarge(),
                          const SizedBox(height: 36),
                          controls,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Caratula cuadrada con sombra; el logo se ve nitido y sin recortes.
class _CoverCard extends StatelessWidget {
  const _CoverCard({
    required this.artUri,
    required this.colors,
    required this.size,
  });

  final String artUri;
  final ColorScheme colors;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        color: colors.surfaceContainerHigh,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 48,
            offset: const Offset(0, 20),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.network(
        artUri,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => _Placeholder(colors: colors),
      ),
    );
  }
}

/// Imagen de la emisora en circulo, sobre el nombre. Si no carga no ocupa
/// espacio: la pantalla queda con el fondo de particulas de la app.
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

class _Placeholder extends StatelessWidget {
  const _Placeholder({required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [colors.primary, colors.secondary],
        ),
      ),
      child: Center(
        child: Icon(Icons.radio_rounded, size: 80, color: colors.onPrimary),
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
              final isPlaying =
                  state != null &&
                  state.playing &&
                  state.processingState != AudioProcessingState.error &&
                  state.processingState != AudioProcessingState.idle;
              return PlayingBarsIndicator(
                isPlaying: isPlaying,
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
    required this.wide,
    required this.hasNext,
    required this.hasPrevious,
    required this.onNext,
    required this.onPrevious,
  });

  final bool hasNext;
  final bool hasPrevious;
  final VoidCallback? onNext;
  final VoidCallback? onPrevious;

  /// En el diseno ancho los botones van juntos y alineados a la izquierda.
  final bool wide;

  _Controls copyWith({required bool wide}) => _Controls(
    wide: wide,
    hasNext: hasNext,
    hasPrevious: hasPrevious,
    onNext: onNext,
    onPrevious: onPrevious,
  );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Row(
      mainAxisSize: wide ? MainAxisSize.min : MainAxisSize.max,
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      spacing: wide ? 24 : 0,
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
          builder: (context, snapshot) {
            final state = snapshot.data;
            final processing = state?.processingState;
            final isBuffering =
                processing == AudioProcessingState.loading ||
                processing == AudioProcessingState.buffering;
            final isPlaying =
                flowAudioHandler.player.state == PlayerState.playing ||
                (state?.playing ?? false);
            return MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                onTap: () {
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
            // Aviso breve: confirma el toque sin tapar los controles.
            duration: const Duration(milliseconds: 1200),
          ),
        );
      },
    );
  }

  String _idOf(RadioStation station) =>
      station.stationUuid.isEmpty ? station.streamUrl : station.stationUuid;
}
