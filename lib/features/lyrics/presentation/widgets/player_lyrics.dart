import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/audio/flow_player.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/lyrics/domain/lyrics.dart';
import 'package:flow_music/features/lyrics/presentation/controllers/lyrics_providers.dart';
import 'package:flow_music/features/lyrics/presentation/widgets/karaoke_line_text.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Capa de letra sobre la caratula del reproductor movil.
///
/// Plegada muestra, al pie de la caratula, la linea que suena y la siguiente;
/// tocarla despliega la letra completa encima de la caratula.
class PlayerLyricsOverlay extends ConsumerWidget {
  const PlayerLyricsOverlay({
    super.key,
    required this.query,
    required this.position,
    required this.duration,
    required this.expanded,
    required this.onToggle,
    this.onSeek,
    this.topInset = 0,
  });

  final LyricsQuery query;
  final Duration position;

  /// Duracion de la cancion. La busqueda espera a conocerla para elegir la
  /// version de la letra que coincide.
  final Duration duration;
  final bool expanded;
  final VoidCallback onToggle;
  final ValueChanged<Duration>? onSeek;
  final double topInset;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lyrics = duration > Duration.zero
        ? ref.watch(lyricsProvider(query.withDuration(duration)))
        : const AsyncValue<Lyrics?>.loading();
    final found = lyrics.value;
    final translation = watchLyricsTranslation(ref, found);

    final Widget child;
    if (expanded) {
      child = _ExpandedLyrics(
        key: const ValueKey('lyrics-expanded'),
        lyrics: lyrics,
        translation: translation,
        position: position,
        onSeek: onSeek,
        onClose: onToggle,
        topInset: topInset,
      );
    } else if (found != null && found.lines.isNotEmpty) {
      child = Align(
        key: const ValueKey('lyrics-preview'),
        alignment: Alignment.bottomCenter,
        child: _LyricsPreview(
          lyrics: found,
          translation: translation.lines,
          position: position,
          onTap: onToggle,
        ),
      );
    } else {
      child = const SizedBox.shrink(key: ValueKey('lyrics-none'));
    }

    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 260),
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: child,
    );
  }
}

/// Franja al pie de la caratula con la linea actual y la siguiente.
class _LyricsPreview extends StatelessWidget {
  const _LyricsPreview({
    required this.lyrics,
    required this.position,
    required this.onTap,
    this.translation,
  });

  final Lyrics lyrics;
  final List<String?>? translation;
  final Duration position;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = lyrics.activeIndex(position);
    String lineAt(int index) => index >= 0 && index < lyrics.lines.length
        ? lyrics.lines[index].text
        : '';
    // Sin tiempos se ofrecen los dos primeros versos como entrada.
    final currentIndex = lyrics.isSynced ? active : 0;
    final current = lineAt(currentIndex);
    // Con traduccion, debajo va la de la linea que suena en vez de la
    // siguiente.
    final translated = translatedLine(translation, lyrics, currentIndex);
    final next =
        translated ?? (lyrics.isSynced ? lineAt(active + 1) : lineAt(1));
    final currentStyle = theme.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w800,
      height: 1.2,
    );

    return GestureDetector(
      key: const Key('lyrics-preview'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0x00000000), Color(0xB3000000)],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 40, 24, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: switch (lyrics.lineWindow(active)) {
                  (final start, final end) when current.isNotEmpty =>
                    KaraokeLineText(
                      key: ValueKey('current-$active-$current'),
                      text: current,
                      maxLines: 2,
                      style: currentStyle,
                      dimColor: Colors.white.withValues(alpha: 0.5),
                      fillColor: Colors.white,
                      start: start,
                      end: end,
                      position: position,
                    ),
                  _ => Text(
                    current.isEmpty ? '♪' : current,
                    key: ValueKey('current-$active-$current'),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: currentStyle?.copyWith(color: Colors.white),
                  ),
                },
              ),
              if (next.isNotEmpty) ...[
                const SizedBox(height: 4),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: Text(
                    next,
                    key: ValueKey('next-$next'),
                    maxLines: translated == null ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: Colors.white.withValues(
                        alpha: translated == null ? 0.55 : 0.75,
                      ),
                      fontWeight: FontWeight.w600,
                      fontStyle: translated == null ? null : FontStyle.italic,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    Icons.lyrics_rounded,
                    size: 14,
                    color: Colors.white.withValues(alpha: 0.7),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    LocaleKeys.lyrics.tr(),
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Letra completa encima de la caratula, con boton para volver a verla.
class _ExpandedLyrics extends StatelessWidget {
  const _ExpandedLyrics({
    super.key,
    required this.lyrics,
    required this.translation,
    required this.position,
    required this.onClose,
    required this.topInset,
    this.onSeek,
  });

  final AsyncValue<Lyrics?> lyrics;
  final LyricsTranslationState translation;
  final Duration position;
  final VoidCallback onClose;
  final ValueChanged<Duration>? onSeek;
  final double topInset;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.62),
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(top: topInset),
              child: PlayerLyricsPanel(
                lyrics: lyrics,
                translation: translation.lines,
                position: position,
                onSeek: onSeek,
              ),
            ),
          ),
          Positioned(
            right: 12,
            bottom: 12,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (lyrics.value?.lines.isNotEmpty ?? false) ...[
                  LyricsTranslateButton(busy: translation.busy),
                  const SizedBox(width: 8),
                ],
                IconButton.filledTonal(
                  key: const Key('lyrics-close'),
                  tooltip: LocaleKeys.lyrics_show_artwork.tr(),
                  onPressed: onClose,
                  icon: const Icon(Icons.image_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Lista de la letra que sigue la cancion: resalta la linea que suena y la
/// mantiene a la vista. Tocar una linea salta a ese momento.
class PlayerLyricsPanel extends StatefulWidget {
  const PlayerLyricsPanel({
    super.key,
    required this.lyrics,
    required this.position,
    this.translation,
    this.onSeek,
    this.padding = const EdgeInsets.fromLTRB(24, 24, 24, 72),
  });

  final AsyncValue<Lyrics?> lyrics;

  /// Traduccion de cada linea, alineada con la letra; null sin traducir.
  final List<String?>? translation;
  final Duration position;
  final ValueChanged<Duration>? onSeek;
  final EdgeInsets padding;

  @override
  State<PlayerLyricsPanel> createState() => _PlayerLyricsPanelState();
}

class _PlayerLyricsPanelState extends State<PlayerLyricsPanel> {
  final _activeKey = GlobalKey();
  int _scrolledTo = -2;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final lyrics = widget.lyrics;

    if (lyrics.isLoading) {
      return _Message(
        text: LocaleKeys.lyrics_loading.tr(),
        icon: Icons.lyrics_outlined,
        busy: true,
      );
    }
    final found = lyrics.value;
    if (found == null || found.lines.isEmpty) {
      return _Message(
        text: LocaleKeys.lyrics_not_found.tr(),
        icon: Icons.lyrics_outlined,
      );
    }

    final active = found.activeIndex(widget.position);
    if (active != _scrolledTo) {
      _scrolledTo = active;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _activeKey.currentContext;
        if (target == null || !target.mounted) return;
        Scrollable.ensureVisible(
          target,
          alignment: 0.35,
          duration: const Duration(milliseconds: 380),
          curve: Curves.easeOutCubic,
        );
      });
    }

    final baseStyle = theme.textTheme.headlineSmall?.copyWith(
      fontWeight: FontWeight.w800,
      height: 1.25,
    );

    return SingleChildScrollView(
      padding: widget.padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var index = 0; index < found.lines.length; index++)
            _LyricRow(
              key: index == active ? _activeKey : null,
              line: found.lines[index],
              translation: translatedLine(widget.translation, found, index),
              style: baseStyle,
              // La linea que suena se va rellenando mientras se canta.
              karaoke: index == active ? found.lineWindow(index) : null,
              position: widget.position,
              dimColor: colors.onSurface.withValues(alpha: 0.45),
              color: !found.isSynced || index == active
                  ? colors.onSurface
                  : colors.onSurface.withValues(
                      alpha: index < active ? 0.38 : 0.5,
                    ),
              onTap: found.isSynced && widget.onSeek != null
                  ? () => widget.onSeek!(found.lines[index].time!)
                  : null,
            ),
          const SizedBox(height: 16),
          Text(
            LocaleKeys.lyrics_source.tr(args: [found.source]),
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.onSurface.withValues(alpha: 0.5),
            ),
          ),
        ],
      ),
    );
  }
}

class _LyricRow extends StatelessWidget {
  const _LyricRow({
    super.key,
    required this.line,
    required this.style,
    this.translation,
    required this.color,
    required this.dimColor,
    required this.position,
    this.karaoke,
    this.onTap,
  });

  final LyricLine line;
  final String? translation;
  final TextStyle? style;
  final Color color;
  final Color dimColor;
  final Duration position;

  /// Inicio y fin de la linea cuando es la que suena; null la pinta entera.
  final (Duration, Duration)? karaoke;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Las lineas vacias separan estrofas.
    if (line.text.isEmpty) return const SizedBox(height: 18);
    final original = switch (karaoke) {
      (final start, final end) => KaraokeLineText(
        text: line.text,
        style: style,
        dimColor: dimColor,
        fillColor: color,
        start: start,
        end: end,
        position: position,
      ),
      null => AnimatedDefaultTextStyle(
        duration: const Duration(milliseconds: 240),
        style: (style ?? const TextStyle()).copyWith(color: color),
        child: Text(line.text),
      ),
    };
    final translated = translation;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: translated == null
            ? original
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  original,
                  const SizedBox(height: 2),
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 240),
                    style: (style ?? const TextStyle()).copyWith(
                      color: color.withValues(alpha: color.a * 0.7),
                      fontSize: (style?.fontSize ?? 24) * 0.62,
                      fontWeight: FontWeight.w600,
                      fontStyle: FontStyle.italic,
                    ),
                    child: Text(translated),
                  ),
                ],
              ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text, required this.icon, this.busy = false});

  final String text;
  final IconData icon;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurface.withValues(alpha: 0.7);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy)
              SizedBox.square(
                dimension: 28,
                child: CircularProgressIndicator(strokeWidth: 2, color: color),
              )
            else
              Icon(icon, size: 32, color: color),
            const SizedBox(height: 12),
            Text(
              text,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}

/// [PlayerLyricsPanel] que escucha por si mismo la posicion del reproductor,
/// para lugares fuera del reproductor grande (riel de escritorio).
class PlayerLyricsLive extends ConsumerStatefulWidget {
  const PlayerLyricsLive({
    super.key,
    required this.player,
    required this.query,
  });

  final FlowPlayer player;
  final LyricsQuery query;

  @override
  ConsumerState<PlayerLyricsLive> createState() => _PlayerLyricsLiveState();
}

class _PlayerLyricsLiveState extends ConsumerState<PlayerLyricsLive> {
  StreamSubscription<Duration>? _positionSubscription;
  StreamSubscription<Duration>? _durationSubscription;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(covariant PlayerLyricsLive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player) _listen();
  }

  void _listen() {
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    final player = widget.player;
    unawaited(
      player.getDuration().then((value) {
        if (mounted && value != null) setState(() => _duration = value);
      }),
    );
    _positionSubscription = player.onPositionChanged.listen((value) {
      if (mounted) setState(() => _position = value);
    });
    _durationSubscription = player.onDurationChanged.listen((value) {
      if (mounted) setState(() => _duration = value);
    });
  }

  @override
  void dispose() {
    _positionSubscription?.cancel();
    _durationSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lyrics = _duration > Duration.zero
        ? ref.watch(lyricsProvider(widget.query.withDuration(_duration)))
        : const AsyncValue<Lyrics?>.loading();
    final translation = watchLyricsTranslation(ref, lyrics.value);
    return Stack(
      children: [
        Positioned.fill(
          child: PlayerLyricsPanel(
            lyrics: lyrics,
            translation: translation.lines,
            position: _position,
            onSeek: widget.player.seek,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 72),
          ),
        ),
        if (lyrics.value?.lines.isNotEmpty ?? false)
          Positioned(
            right: 12,
            bottom: 12,
            child: LyricsTranslateButton(busy: translation.busy),
          ),
      ],
    );
  }
}

/// Traduccion de la letra en curso segun el idioma elegido.
typedef LyricsTranslationState = ({List<String?>? lines, bool busy});

/// Pide la traduccion de [lyrics] si hay un idioma elegido.
LyricsTranslationState watchLyricsTranslation(WidgetRef ref, Lyrics? lyrics) {
  final language = ref.watch(lyricsTranslationLanguageProvider);
  if (language == null || lyrics == null || lyrics.lines.isEmpty) {
    return (lines: null, busy: false);
  }
  final translation = ref.watch(
    lyricsTranslationProvider((lyrics: lyrics, language: language)),
  );
  return (lines: translation.value?.lines, busy: translation.isLoading);
}

/// Traduccion de la linea [index], o null si no hay o dice lo mismo (la
/// letra ya estaba en ese idioma).
@visibleForTesting
String? translatedLine(List<String?>? translation, Lyrics lyrics, int index) {
  if (translation == null || index < 0 || index >= translation.length) {
    return null;
  }
  if (index >= lyrics.lines.length) return null;
  final text = translation[index]?.trim();
  if (text == null || text.isEmpty) return null;
  final original = lyrics.lines[index].text.trim();
  return text.toLowerCase() == original.toLowerCase() ? null : text;
}

/// Boton para elegir a que idioma traducir la letra, o dejarla original.
class LyricsTranslateButton extends ConsumerWidget {
  const LyricsTranslateButton({super.key, this.busy = false});

  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selected = ref.watch(lyricsTranslationLanguageProvider);
    final controller = ref.read(lyricsTranslationLanguageProvider.notifier);
    return MenuAnchor(
      menuChildren: [
        _languageItem(
          context,
          label: LocaleKeys.lyrics_translate_off.tr(),
          selected: selected == null,
          onPressed: () => controller.select(null),
        ),
        for (final MapEntry(key: code, value: name)
            in lyricsTranslationLanguages.entries)
          _languageItem(
            context,
            label: name,
            selected: selected == code,
            onPressed: () => controller.select(code),
          ),
      ],
      builder: (context, menu, _) => IconButton.filledTonal(
        key: const Key('lyrics-translate'),
        tooltip: LocaleKeys.lyrics_translate.tr(),
        isSelected: selected != null,
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        icon: busy
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.translate_rounded),
      ),
    );
  }

  Widget _languageItem(
    BuildContext context, {
    required String label,
    required bool selected,
    required VoidCallback onPressed,
  }) {
    return MenuItemButton(
      onPressed: onPressed,
      leadingIcon: Icon(selected ? Icons.check_rounded : null, size: 18),
      child: Text(label),
    );
  }
}
