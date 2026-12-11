import 'package:flow_music/features/lyrics/presentation/widgets/karaoke_line_text.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _line(Duration position) => MaterialApp(
  home: Scaffold(
    body: SizedBox(
      width: 200,
      child: KaraokeLineText(
        text: 'Una linea de prueba que ocupa dos renglones',
        style: const TextStyle(fontSize: 20),
        dimColor: Colors.grey,
        fillColor: Colors.white,
        start: const Duration(seconds: 10),
        end: const Duration(seconds: 14),
        position: position,
      ),
    ),
  ),
);

void main() {
  testWidgets('fills while the line plays and stops ticking after it', (
    tester,
  ) async {
    await tester.pumpWidget(_line(const Duration(seconds: 12)));
    expect(find.bySemanticsLabel(RegExp('Una linea')), findsOneWidget);
    // Mientras se llena el reloj corre; al pasar el final se detiene.
    expect(tester.binding.hasScheduledFrame, isTrue);

    await tester.pumpWidget(_line(const Duration(seconds: 15)));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
