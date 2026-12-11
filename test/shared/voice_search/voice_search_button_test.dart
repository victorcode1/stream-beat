import 'dart:convert';

import 'package:flow_music/shared/voice_search/voice_search_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _channel = MethodChannel('plugin.csdcorp.com/speech_to_text');
const _mic = Key('voice-search');

void main() {
  late List<String> requests;
  late List<String> searches;
  late bool allowMicrophone;

  setUp(() {
    requests = [];
    searches = [];
    allowMicrophone = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          requests.add(call.method);
          if (call.method == 'listen') {
            await _emit('notifyStatus', 'listening');
          }
          return call.method == 'initialize' ? allowMicrophone : true;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  Future<void> showSearch(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        // La esfera anima sin parar; sin esto pumpAndSettle no termina.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          appBar: AppBar(
            actions: [VoiceSearchButton(key: _mic, onResult: searches.add)],
          ),
        ),
      ),
    );
  }

  testWidgets('permission denial leaves the query intact', (tester) async {
    allowMicrophone = false;
    await showSearch(tester);
    await tester.tap(find.byKey(_mic));
    await tester.pumpAndSettle();

    expect(find.text('voice_search_unavailable'), findsOneWidget);
    expect(requests, ['initialize']);
    expect(searches, isEmpty);
    await tester.tap(find.text('cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('holding previews speech and releasing submits the final words', (
    tester,
  ) async {
    await showSearch(tester);
    final press = await tester.startGesture(tester.getCenter(find.byKey(_mic)));
    await tester.pump(const Duration(milliseconds: 550));
    await tester.pumpAndSettle();

    expect(requests, contains('listen'));
    await _emit('textRecognition', _result('La Mega', finalResult: false));
    await tester.pump();
    expect(find.text('La Mega'), findsOneWidget);
    expect(searches, isEmpty);

    await press.up();
    await tester.pump();
    expect(requests, contains('stop'));
    expect(searches, isEmpty);

    await _emit('notifyStatus', 'done');
    await _emit(
      'textRecognition',
      _result('La Mega Panamá', finalResult: true),
    );
    await tester.pumpAndSettle();
    expect(searches, ['La Mega Panamá']);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('cancel discards partial speech and releases the microphone', (
    tester,
  ) async {
    await showSearch(tester);
    await tester.tap(find.byKey(_mic));
    await tester.pumpAndSettle();
    await _emit('textRecognition', _result('Rock', finalResult: false));
    await tester.pump();

    await tester.tap(find.text('cancel'));
    await tester.pumpAndSettle();

    expect(requests, contains('cancel'));
    expect(searches, isEmpty);
    expect(find.byType(Dialog), findsNothing);
  });

  testWidgets('system back closes voice search without leaving the page', (
    tester,
  ) async {
    await showSearch(tester);
    await tester.tap(find.byKey(_mic));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(requests, contains('cancel'));
    expect(searches, isEmpty);
    expect(find.byKey(_mic), findsOneWidget);
    expect(find.byType(Dialog), findsNothing);
  });
}

Future<void> _emit(String method, Object value) async {
  await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .handlePlatformMessage(
        _channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, value)),
        (_) {},
      );
}

String _result(String words, {required bool finalResult}) => jsonEncode({
  'alternates': [
    {'recognizedWords': words, 'confidence': 1.0},
  ],
  'resultType': finalResult ? 2 : 0,
});
