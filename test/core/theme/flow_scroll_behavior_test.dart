import 'package:flow_music/core/theme/flow_scroll_behavior.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('mobile scrollbars follow the theme with shared controllers', (
    tester,
  ) async {
    const initialColor = Colors.red;
    const selectedColor = Colors.yellow;
    final controller = ScrollController();
    addTearDown(controller.dispose);

    Future<void> show(Color color) async {
      await tester.pumpWidget(
        MaterialApp(
          scrollBehavior: const FlowScrollBehavior(),
          theme: ThemeData(
            scrollbarTheme: ScrollbarThemeData(
              thumbColor: WidgetStatePropertyAll(color),
              radius: const Radius.circular(4),
            ),
          ),
          home: Scaffold(
            body: Row(
              children: [
                for (var index = 0; index < 2; index++)
                  Expanded(
                    child: ListView.builder(
                      controller: controller,
                      itemExtent: 50,
                      itemCount: 40,
                      itemBuilder: (_, item) => Text('Item $index.$item'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final bars = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint && widget.foregroundPainter is ScrollbarPainter,
    );
    // La barra aparece al desplazar cada lista y se desvanece sola.
    Future<void> scrollBoth() async {
      // Bajar y volver deja la lista donde estaba.
      for (final list in ['Item 0.', 'Item 1.']) {
        final item = find.textContaining(list).at(2);
        await tester.drag(item, const Offset(0, -60));
        await tester.drag(item, const Offset(0, 60));
      }
      // El primer cuadro arranca la animacion; el segundo la avanza.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
    }

    await show(initialColor);
    expect(controller.positions, hasLength(2));
    expect(bars, findsNWidgets(2));
    expect(bars.first, isNot(paints..rrect()));
    await scrollBoth();
    expect(bars.first, paints..rrect(color: initialColor));
    expect(bars.last, paints..rrect(color: initialColor));

    await show(selectedColor);
    await scrollBoth();
    expect(bars.first, paints..rrect(color: selectedColor));
    expect(bars.last, paints..rrect(color: selectedColor));
    // Quieta un rato, la barra se desvanece sola.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(bars.first, isNot(paints..rrect()));

    await tester.drag(find.text('Item 1.3'), const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.text('Item 1.0'), findsNothing);
    expect(find.text('Item 0.0'), findsOneWidget);
  });
}
