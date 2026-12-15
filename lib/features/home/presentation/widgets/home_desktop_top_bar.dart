import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/consts/enums.dart';
import 'package:flow_music/core/theme/custom_theme.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/home/presentation/providers/text_search.dart';
import 'package:flow_music/shared/voice_search/voice_search_button.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Barra superior de la variante desktop con busqueda y accesos rapidos.
class HomeDesktopTopBar extends ConsumerStatefulWidget {
  const HomeDesktopTopBar({super.key, required this.query});

  final ValueChanged<String> query;

  @override
  ConsumerState<HomeDesktopTopBar> createState() => _HomeDesktopTopBarState();
}

class _HomeDesktopTopBarState extends ConsumerState<HomeDesktopTopBar> {
  late final FocusNode _focusNode;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final searchController = ref.watch(searchProvider);

    return Container(
      height: 64,
      padding: const EdgeInsets.symmetric(horizontal: 22),
      decoration: BoxDecoration(
        color: colors.surface.withValues(alpha: 0.32),
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            // Marca a la izquierda (logo + nombre), igual al mockup StreamBeat.
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: theme
                            .extension<FlowThemeExtras>()
                            ?.primaryGradient,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: SizedBox.square(
                        dimension: 32,
                        child: Icon(
                          Icons.graphic_eq_rounded,
                          color: colors.onPrimary,
                          size: 18,
                        ),
                      ),
                    ),
                    const SizedBox(width: 11),
                    Text(
                      Variables.name.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Buscador como pill redondeado y centrado (diseno StreamBeat desktop).
            SizedBox(
              width: 460,
              child: ListenableBuilder(
                listenable: _focusNode,
                builder: (context, child) => AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  height: 42,
                  decoration: BoxDecoration(
                    color: colors.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(999),
                    // El foco se marca en la capsula; el campo no lleva borde.
                    border: Border.all(
                      color: _focusNode.hasFocus
                          ? colors.primary
                          : colors.outlineVariant,
                      width: _focusNode.hasFocus ? 1.5 : 1,
                    ),
                  ),
                  padding: const EdgeInsets.only(left: 16, right: 6),
                  child: child,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.search_rounded,
                      color: colors.onSurfaceVariant,
                      size: 19,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        focusNode: _focusNode,
                        controller: searchController,
                        style: theme.textTheme.bodyMedium,
                        onChanged: widget.query,
                        decoration: InputDecoration(
                          hintText: LocaleKeys.search_radio.tr(),
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          contentPadding: EdgeInsets.zero,
                          isDense: true,
                          hintStyle: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurfaceVariant.withValues(
                              alpha: 0.7,
                            ),
                          ),
                        ),
                      ),
                    ),
                    VoiceSearchButton(
                      onResult: (text) {
                        searchController.value = TextEditingValue(
                          text: text,
                          selection: TextSelection.collapsed(
                            offset: text.length,
                          ),
                        );
                        widget.query(text);
                      },
                    ),
                  ],
                ),
              ),
            ),
            // Acciones a la derecha.
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _HomeDesktopTopIconButton(
                      icon: Icons.radio_rounded,
                      tooltip: 'Explorar emisoras',
                      onPressed: () => context.go('/radio'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Boton cuadrado de accion rapida para la top bar desktop.
class _HomeDesktopTopIconButton extends StatelessWidget {
  const _HomeDesktopTopIconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SizedBox(
      width: 40,
      height: 40,
      child: Material(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        child: IconButton(
          padding: EdgeInsets.zero,
          iconSize: 20,
          tooltip: tooltip,
          icon: Icon(icon),
          onPressed: onPressed,
        ),
      ),
    );
  }
}
