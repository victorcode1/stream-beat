import 'dart:async';
import 'dart:ui' as ui;

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/consts/enums.dart';
import 'package:flow_music/core/theme/custom_theme.dart';
import 'package:flow_music/core/theme/desktop_theme.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/home/presentation/controllers/home_search_scope.dart';
import 'package:flow_music/features/home/presentation/providers/desktop_queue_rail.dart';
import 'package:flow_music/features/home/presentation/providers/text_search.dart';
import 'package:flow_music/features/playlists/presentation/widgets/playlist_actions.dart';
import 'package:flow_music/features/search/data/search_history_repository.dart';
import 'package:flow_music/features/search/presentation/controllers/search_history_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_catalog_providers.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_music_account_button.dart';
import 'package:flow_music/features/youtube_account/youtube_account_feature.dart';
import 'package:flow_music/shared/voice_search/voice_search_button.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Barra superior de la variante desktop con busqueda y accesos rapidos.
class HomeDesktopTopBar extends ConsumerStatefulWidget {
  const HomeDesktopTopBar({
    super.key,
    required this.query,
    required this.searchScope,
    this.onToggleMenu,
  });

  final ValueChanged<String> query;
  final HomeSearchScope? searchScope;

  /// Abre o cierra el drawer de navegacion.
  final VoidCallback? onToggleMenu;

  @override
  ConsumerState<HomeDesktopTopBar> createState() => _HomeDesktopTopBarState();
}

class _HomeDesktopTopBarState extends ConsumerState<HomeDesktopTopBar> {
  /// Busquedas recientes y sugerencias de YouTube Music en el desplegable.
  static const _maxRecentOptions = 4;
  static const _maxSuggestionOptions = 6;
  static const double _searchWidth = 440;

  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    // La pastilla de busqueda se tine con el acento al enfocarse (mockup
    // "Escritorio Inicio / Busqueda"), asi que repintamos con el foco.
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final searchController = ref.watch(searchProvider);
    final searchScope = widget.searchScope;
    final searchHistory = searchScope == HomeSearchScope.music
        ? ref.watch(searchHistoryControllerProvider)
        : const <String>[];
    final playlistItem = ref.watch(songController).currentPlaylistItem;
    final railVisible = ref.watch(desktopQueueRailVisibleProvider);

    return Container(
      height: FlowDesktopTheme.topBarHeight,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            // Marca a la izquierda (logo + nombre), igual al mockup StreamBeat.
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: HomeDesktopBrand(onToggleMenu: widget.onToggleMenu),
              ),
            ),
            if (searchScope == HomeSearchScope.music)
              _musicSearchAutocomplete(
                controller: searchController,
                history: searchHistory,
                theme: theme,
                colors: colors,
              )
            else if (searchScope != null)
              _searchPill(
                controller: searchController,
                scope: searchScope,
                colors: colors,
                field: _searchTextField(
                  controller: searchController,
                  theme: theme,
                  colors: colors,
                  hintText: searchScope.hintKey.tr(),
                ),
              ),
            // Acciones a la derecha.
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (playlistItem != null)
                      _HomeDesktopTopIconButton(
                        icon: Icons.playlist_add_rounded,
                        tooltip: LocaleKeys.add_to_playlist.tr(),
                        onPressed: () => showAddToPlaylistFlow(
                          context: context,
                          ref: ref,
                          audio: playlistItem,
                        ),
                      ),
                    TapRegion(
                      groupId: desktopQueueTapGroup,
                      child: _HomeDesktopTopIconButton(
                        icon: Icons.queue_music_rounded,
                        tooltip: LocaleKeys.queue.tr(),
                        selected: railVisible,
                        onPressed: ref
                            .read(desktopQueueRailVisibleProvider.notifier)
                            .toggle,
                      ),
                    ),
                    // Cuenta de YouTube Music, como junto al titulo en movil.
                    if (youtubeAccountAvailable) ...[
                      const SizedBox(width: 12),
                      const YouTubeMusicAccountButton(),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _applyVoiceSearch(
    TextEditingController controller,
    HomeSearchScope scope,
    String text,
  ) {
    final query = normalizeSearchQuery(text);
    if (query.isEmpty) return;
    controller.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    if (scope == HomeSearchScope.music) {
      unawaited(
        ref.read(searchHistoryControllerProvider.notifier).record(query),
      );
      widget.query(query);
    }
  }

  /// Pastilla de busqueda: lupa, campo, borrar y voz. En Musica es tambien el
  /// ancla del desplegable, que asi se abre justo debajo y con su mismo ancho.
  Widget _searchPill({
    required TextEditingController controller,
    required HomeSearchScope scope,
    required ColorScheme colors,
    required Widget field,
  }) {
    final focused = _focusNode.hasFocus;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOut,
      width: _searchWidth,
      height: 40,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(FlowDesktopTheme.pillRadius),
        border: Border.all(color: focused ? colors.primary : colors.outline),
      ),
      padding: const EdgeInsets.only(left: 16, right: 8),
      child: Row(
        children: [
          Icon(
            Icons.search_rounded,
            color: focused ? colors.primary : FlowDesktopTheme.faint(colors),
            size: 17,
          ),
          const SizedBox(width: 10),
          Expanded(child: field),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              if (value.text.isEmpty) return const SizedBox.shrink();
              return IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: LocaleKeys.clear.tr(),
                icon: const Icon(Icons.close_rounded, size: 17),
                onPressed: () {
                  controller.clear();
                  if (scope == HomeSearchScope.music) widget.query('');
                  _focusNode.requestFocus();
                },
              );
            },
          ),
          VoiceSearchButton(
            key: ValueKey(scope),
            onResult: (text) => _applyVoiceSearch(controller, scope, text),
          ),
        ],
      ),
    );
  }

  Widget _musicSearchAutocomplete({
    required TextEditingController controller,
    required List<String> history,
    required ThemeData theme,
    required ColorScheme colors,
  }) {
    final historyController = ref.read(
      searchHistoryControllerProvider.notifier,
    );
    return RawAutocomplete<String>(
      textEditingController: controller,
      focusNode: _focusNode,
      displayStringForOption: (option) => option,
      // Busquedas recientes que coinciden y, debajo, las sugerencias de
      // YouTube Music para lo que se esta escribiendo.
      optionsBuilder: (textEditingValue) async {
        final text = normalizeSearchQuery(textEditingValue.text);
        final filter = text.toLowerCase();
        if (filter.isEmpty) return history;
        final recent = history
            .where((query) => query.toLowerCase().contains(filter))
            .take(_maxRecentOptions)
            .toList();
        if (kIsWeb) return recent;
        List<String> suggestions;
        try {
          suggestions = await ref
              .read(youtubeMusicCatalogProvider)
              .fetchSearchSuggestions(text)
              .timeout(const Duration(seconds: 3));
        } catch (_) {
          suggestions = const [];
        }
        final seen = {for (final query in recent) query.toLowerCase(), filter};
        return [
          ...recent,
          ...suggestions
              .where((suggestion) => seen.add(suggestion.toLowerCase()))
              .take(_maxSuggestionOptions),
        ];
      },
      onSelected: (query) {
        unawaited(historyController.record(query));
        widget.query(query);
      },
      // La pastilla entera es el campo del autocompletado: Flutter coloca el
      // desplegable bajo el campo y con su ancho, y si fuera solo el texto
      // quedaria corrido a la derecha de la lupa y montado sobre la barra.
      fieldViewBuilder: (context, textController, focusNode, onSubmitted) {
        return _searchPill(
          controller: textController,
          scope: HomeSearchScope.music,
          colors: colors,
          field: _searchTextField(
            controller: textController,
            focusNode: focusNode,
            theme: theme,
            colors: colors,
            hintText: LocaleKeys.search_music.tr(),
            onChanged: widget.query,
            onSubmitted: (value) {
              final query = normalizeSearchQuery(value);
              if (query.isEmpty) return;
              textController.value = TextEditingValue(
                text: query,
                selection: TextSelection.collapsed(offset: query.length),
              );
              unawaited(historyController.record(query));
              widget.query(query);
              onSubmitted();
            },
          ),
        );
      },
      // El desplegable se monta en el Overlay del Navigator, fuera del `Theme`
      // de escritorio que HomePage aplica solo a su rama: hay que re-aplicarlo.
      optionsViewBuilder: (context, onSelected, options) => Theme(
        data: FlowDesktopTheme.of(Theme.of(context)),
        child: _SearchSuggestionsPanel(
          options: options.toList(growable: false),
          history: history,
          query: normalizeSearchQuery(controller.text),
          onSelected: onSelected,
          onRemove: historyController.remove,
          onClearHistory: historyController.clear,
        ),
      ),
    );
  }

  Widget _searchTextField({
    required TextEditingController controller,
    required ThemeData theme,
    required ColorScheme colors,
    required String hintText,
    FocusNode? focusNode,
    ValueChanged<String>? onChanged,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      focusNode: focusNode ?? _focusNode,
      controller: controller,
      style: theme.textTheme.bodyMedium,
      onChanged: onChanged,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        hintText: hintText,
        filled: false,
        border: InputBorder.none,
        enabledBorder: InputBorder.none,
        focusedBorder: InputBorder.none,
        disabledBorder: InputBorder.none,
        contentPadding: EdgeInsets.zero,
        isDense: true,
        hintStyle: theme.textTheme.bodyMedium?.copyWith(
          color: colors.onSurfaceVariant.withValues(alpha: 0.7),
        ),
      ),
    );
  }
}

/// Boton cuadrado de accion rapida para la top bar desktop.
///
/// El diseno lo deja sin relleno en reposo — solo el icono al 70% — y lo pinta
/// al pasar el cursor. Con [selected] toma el acento, para que el boton de cola
/// muestre si el riel derecho esta abierto.
class _HomeDesktopTopIconButton extends StatelessWidget {
  const _HomeDesktopTopIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 38,
      height: 38,
      child: Material(
        color: selected
            ? colors.primary.withValues(alpha: 0.14)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: IconButton(
          padding: EdgeInsets.zero,
          iconSize: 19,
          tooltip: tooltip,
          hoverColor: colors.onSurface.withValues(alpha: 0.08),
          color: selected ? colors.primary : colors.onSurfaceVariant,
          icon: Icon(icon),
          onPressed: onPressed,
        ),
      ),
    );
  }
}

/// Desplegable de sugerencias de busqueda: vidrio esmerilado del ancho de la
/// pastilla, con las busquedas recientes arriba y las sugerencias debajo.
class _SearchSuggestionsPanel extends StatelessWidget {
  const _SearchSuggestionsPanel({
    required this.options,
    required this.history,
    required this.query,
    required this.onSelected,
    required this.onRemove,
    required this.onClearHistory,
  });

  final List<String> options;
  final List<String> history;
  final String query;
  final ValueChanged<String> onSelected;
  final ValueChanged<String> onRemove;
  final VoidCallback onClearHistory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final highlighted = AutocompleteHighlightedOption.of(context);
    final radius = BorderRadius.circular(18);

    final rows = <Widget>[];
    if (options.any(history.contains)) {
      rows.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 0, 2),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  LocaleKeys.recent_searches.tr(),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: FlowDesktopTheme.faint(colors),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  textStyle: theme.textTheme.labelMedium,
                ),
                onPressed: onClearHistory,
                child: Text(LocaleKeys.clear_search_history.tr()),
              ),
            ],
          ),
        ),
      );
    }
    for (final (index, option) in options.indexed) {
      final fromHistory = history.contains(option);
      // Separa las recientes de las sugerencias con una linea tenue.
      if (index > 0 && !fromHistory && history.contains(options[index - 1])) {
        rows.add(
          Divider(height: 9, indent: 12, endIndent: 12, color: colors.outline),
        );
      }
      rows.add(
        _SearchSuggestionTile(
          option: option,
          query: query,
          fromHistory: fromHistory,
          highlighted: index == highlighted,
          onTap: () => onSelected(option),
          onRemove: fromHistory ? () => onRemove(option) : null,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1 - t) * -6),
            child: child,
          ),
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: dark ? 0.45 : 0.14),
                blurRadius: 32,
                offset: const Offset(0, 16),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 24, sigmaY: 24),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  // Fondo del tema translucido, con un toque del acento.
                  color: Color.alphaBlend(
                    colors.primary.withValues(alpha: 0.05),
                    colors.surface.withValues(alpha: dark ? 0.78 : 0.9),
                  ),
                  borderRadius: radius,
                  border: Border.all(color: colors.outline),
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 380),
                  child: Material(
                    type: MaterialType.transparency,
                    child: ListView(
                      padding: const EdgeInsets.all(6),
                      shrinkWrap: true,
                      children: rows,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fila de sugerencia: resalta lo que falta por escribir y se tine con el
/// acento al pasar el cursor o al elegirla con las flechas del teclado.
class _SearchSuggestionTile extends StatelessWidget {
  const _SearchSuggestionTile({
    required this.option,
    required this.query,
    required this.fromHistory,
    required this.highlighted,
    required this.onTap,
    this.onRemove,
  });

  final String option;
  final String query;
  final bool fromHistory;
  final bool highlighted;
  final VoidCallback onTap;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final faint = FlowDesktopTheme.faint(colors);
    final radius = BorderRadius.circular(12);
    return Ink(
      decoration: BoxDecoration(
        color: highlighted
            ? colors.primary.withValues(alpha: 0.14)
            : Colors.transparent,
        borderRadius: radius,
      ),
      child: InkWell(
        borderRadius: radius,
        hoverColor: colors.onSurface.withValues(alpha: 0.06),
        onTap: onTap,
        child: SizedBox(
          height: 42,
          child: Padding(
            padding: EdgeInsets.only(
              left: 12,
              right: onRemove == null ? 12 : 2,
            ),
            child: Row(
              children: [
                Icon(
                  fromHistory ? Icons.history_rounded : Icons.search_rounded,
                  size: 18,
                  color: highlighted ? colors.primary : faint,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text.rich(
                    _completionSpan(theme.textTheme.bodyMedium!, colors),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (onRemove case final remove?)
                  IconButton(
                    tooltip: LocaleKeys.remove_search_history_item.tr(),
                    onPressed: remove,
                    iconSize: 16,
                    color: faint,
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close_rounded),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Lo ya escrito queda tenue y la continuacion en negrita, como en los
  /// buscadores; si la sugerencia no empieza por la consulta va entera.
  TextSpan _completionSpan(TextStyle base, ColorScheme colors) {
    final strong = base.copyWith(color: colors.onSurface);
    final typed = query.toLowerCase();
    final lower = option.toLowerCase();
    if (typed.isEmpty ||
        lower.length != option.length ||
        !lower.startsWith(typed)) {
      return TextSpan(text: option, style: strong);
    }
    return TextSpan(
      style: strong,
      children: [
        TextSpan(
          text: option.substring(0, typed.length),
          style: TextStyle(color: colors.onSurfaceVariant),
        ),
        TextSpan(
          text: option.substring(typed.length),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

/// Marca de escritorio: boton del menu, logo y nombre de la app. La comparten
/// la barra superior y el drawer, que la repite en el mismo sitio al taparla.
class HomeDesktopBrand extends StatelessWidget {
  const HomeDesktopBrand({super.key, this.onToggleMenu});

  final VoidCallback? onToggleMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (onToggleMenu case final toggle?) ...[
          IconButton(
            tooltip: MaterialLocalizations.of(context).openAppDrawerTooltip,
            onPressed: toggle,
            icon: const Icon(Icons.menu_rounded),
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(width: 6),
        ],
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: theme.extension<FlowThemeExtras>()?.primaryGradient,
            borderRadius: BorderRadius.circular(8),
          ),
          child: SizedBox.square(
            dimension: 30,
            child: Icon(
              Icons.graphic_eq_rounded,
              color: colors.onPrimary,
              size: 16,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            Variables.name.value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleLarge?.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
        ),
      ],
    );
  }
}
