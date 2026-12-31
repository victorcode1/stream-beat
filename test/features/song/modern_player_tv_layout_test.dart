import 'package:flow_music/features/song/presentation/widgets/modern_player_controls.dart';
import 'package:flow_music/features/song/presentation/widgets/modern_player_wide_layout.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Area que le queda al reproductor dentro del shell del televisor: lienzo de
/// 1280x720 menos margen de seguridad, barra superior y riel de navegacion.
const _tvPlayerArea = Size(1074, 610);

Future<void> _pumpPlayer(
  WidgetTester tester, {
  required Size size,
  required bool withQueue,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);

  final theme = ThemeData.dark();
  void noop() {}
  final controls = ModernPlayerControls(
    theme: theme,
    isDark: true,
    effectiveDuration: const Duration(minutes: 5, seconds: 26),
    position: const Duration(minutes: 1, seconds: 9),
    isPlaying: true,
    isMuted: false,
    volume: 0.8,
    onTogglePlayPause: noop,
    onSeek: (_) {},
    onSkipBackward: noop,
    onSkipForward: noop,
    onToggleMute: noop,
    onVolumeChanged: (_) {},
    onPrevious: noop,
    onNext: noop,
    onToggleRepeat: noop,
    onShuffle: noop,
    title: 'En el Mar del Deseo',
    author: 'Manuel y Abdiel & Los Consentidos Oficial',
    onToggleFavorite: noop,
    wide: true,
    onToggleQueue: noop,
    onCyclePlaybackRate: noop,
  );

  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: theme,
        home: MediaQuery(
          // Texto ampliado del televisor (TvCanvas.textScale).
          data: MediaQueryData(
            size: size,
            textScaler: const TextScaler.linear(1.15),
          ),
          child: Scaffold(
            body: ModernPlayerWideLayout(
              theme: theme,
              isDark: true,
              isLoading: false,
              controls: controls,
              sideRail: withQueue ? const SizedBox.expand() : null,
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  for (final withQueue in [false, true]) {
    testWidgets('reproductor del televisor sin desbordes (cola: $withQueue)', (
      tester,
    ) async {
      await _pumpPlayer(tester, size: _tvPlayerArea, withQueue: withQueue);
      expect(tester.takeException(), isNull);

      // Los controles quedan a la vista, sin desplazarse.
      final play = find.byIcon(Icons.pause_rounded);
      expect(play, findsOneWidget);
      final rect = tester.getRect(play);
      expect(rect.bottom, lessThanOrEqualTo(_tvPlayerArea.height));
    });
  }

  testWidgets('el reproductor no tapa el fondo de la app', (tester) async {
    const background = Color(0xFF123456);
    const size = Size(1200, 760);
    final theme = ThemeData.dark();
    final boundary = GlobalKey();
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: RepaintBoundary(
          key: boundary,
          child: ColoredBox(
            color: background,
            child: ModernPlayerWideLayout(
              theme: theme,
              isDark: true,
              isLoading: false,
              controls: const SizedBox.shrink(),
            ),
          ),
        ),
      ),
    );

    final render =
        boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final pixels = await tester.runAsync(() async {
      final image = await render.toImage();
      final data = await image.toByteData();
      image.dispose();
      return data!;
    });
    // Junto al borde de arriba, al centro, donde se notaba el corte.
    final offset = (2 * size.width + size.width / 2).toInt() * 4;
    expect(pixels!.getUint32(offset), 0x123456FF);
  });
}
