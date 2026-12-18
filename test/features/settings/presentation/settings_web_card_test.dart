import 'package:flow_music/features/settings/presentation/widgets/settings_web_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('settings card gives wide controls room at narrow widths', (
    tester,
  ) async {
    final cardWidth = ValueNotifier(680.0);
    addTearDown(cardWidth.dispose);
    var presses = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: ValueListenableBuilder(
              valueListenable: cardWidth,
              builder: (context, width, child) =>
                  SizedBox(width: width, child: child),
              child: SettingsWebCard(
                icon: Icons.palette_rounded,
                title: 'Color de acento',
                subtitle: 'Tema y apariencia',
                trailing: SizedBox(
                  width: 340,
                  child: TextButton(
                    onPressed: () => presses++,
                    child: const Text('Elegir color'),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final title = find.text('Color de acento');
    final action = find.widgetWithText(TextButton, 'Elegir color');
    expect(
      tester.getTopLeft(action).dx,
      greaterThan(tester.getTopLeft(title).dx),
    );

    cardWidth.value = 360;
    await tester.pump();
    expect(
      tester.getTopLeft(action).dy,
      greaterThan(tester.getBottomLeft(title).dy),
    );
    expect(tester.takeException(), isNull);
    await tester.tap(action);
    expect(presses, 1);
  });
}
