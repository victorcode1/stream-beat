import 'dart:async';

import 'package:flow_music/core/utils/adaptive_layout.dart';
import 'package:flutter/material.dart';

/// Aplica la barra también a listas horizontales, rejillas y diálogos.
class FlowScrollBehavior extends MaterialScrollBehavior {
  const FlowScrollBehavior();

  @override
  Widget buildScrollbar(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    final controller = details.controller;
    if (supportsFlowDesktopShell && controller != null) {
      final theme = Theme.of(context);
      final scrollbar = theme.scrollbarTheme;
      final vertical = axisDirectionToAxis(details.direction) == Axis.vertical;
      // Las horizontales corren finas y pegadas al borde inferior, dentro del
      // hueco `FlowDesktopTheme.horizontalScrollGap` que dejan sus listas.
      return RawScrollbar(
        controller: controller,
        thumbVisibility: vertical,
        thumbColor: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.42),
        thickness: vertical ? scrollbar.thickness?.resolve({}) : 4,
        radius: scrollbar.radius,
        crossAxisMargin: vertical ? scrollbar.crossAxisMargin ?? 0 : 2,
        mainAxisMargin: scrollbar.mainAxisMargin ?? 0,
        child: child,
      );
    }

    // Las listas de una ruta móvil pueden compartir PrimaryScrollController.
    // Las notificaciones de cada lista identifican su propio desplazamiento.
    return _ScrollIndicator(child: child);
  }
}

class _ScrollIndicator extends StatefulWidget {
  const _ScrollIndicator({required this.child});

  final Widget child;

  @override
  State<_ScrollIndicator> createState() => _ScrollIndicatorState();
}

class _ScrollIndicatorState extends State<_ScrollIndicator>
    with SingleTickerProviderStateMixin {
  static const _mobileThickness = 3.0;

  /// Tiempo que la barra sigue visible despues de que la lista se detiene.
  static const _hideDelay = Duration(milliseconds: 900);

  // La barra solo aparece mientras se desplaza y luego se desvanece sola.
  late final _fade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    reverseDuration: const Duration(milliseconds: 420),
  );
  late final _painter = ScrollbarPainter(
    color: Colors.transparent,
    fadeoutOpacityAnimation: _fade,
    ignorePointer: true,
  );
  Timer? _hideTimer;

  void _onScroll(ScrollMetrics metrics, {required bool moving}) {
    _painter.update(metrics, metrics.axisDirection);
    if (!moving) return;
    _hideTimer?.cancel();
    if (_fade.status != AnimationStatus.forward && _fade.value < 1) {
      _fade.forward();
    }
    _hideTimer = Timer(_hideDelay, () {
      if (mounted) _fade.reverse();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context);
    final scrollbar = theme.scrollbarTheme;
    _painter
      ..color = scrollbar.thumbColor?.resolve({}) ?? theme.colorScheme.primary
      // En móvil la barra va pegada al borde y más fina, para dejar aire
      // entre ella y las tarjetas, que tienen 16 de margen lateral.
      ..thickness = _mobileThickness
      ..radius = scrollbar.radius
      ..crossAxisMargin = 0
      ..mainAxisMargin = scrollbar.mainAxisMargin ?? 0
      ..textDirection = Directionality.of(context)
      ..padding = MediaQuery.paddingOf(context);
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _painter.dispose();
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          _onScroll(notification.metrics, moving: false);
        }
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (notification) {
          if (notification.depth == 0) {
            _onScroll(
              notification.metrics,
              moving: notification is ScrollUpdateNotification,
            );
          }
          return false;
        },
        child: CustomPaint(foregroundPainter: _painter, child: widget.child),
      ),
    );
  }
}
