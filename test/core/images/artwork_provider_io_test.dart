import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flow_music/core/images/artwork_provider_io.dart';
import 'package:flow_music/core/images/artwork_store_io.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _url = 'https://img.test/cover.png';
final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9'
  'awAAAABJRU5ErkJggg==',
);

void main() {
  late Directory base;
  late Uint8List body;
  late int requests;
  late ArtworkStore store;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('artwork_provider_test');
    body = _png;
    requests = 0;
    store = ArtworkStore(
      baseDirectory: () async => base,
      client: MockClient((_) async {
        requests++;
        return http.Response.bytes(
          body,
          200,
          headers: {'content-type': 'image/png'},
        );
      }),
    );
  });
  tearDown(() => base.delete(recursive: true));

  Widget image({int? cacheWidth, Future<bool> Function()? preferLight}) =>
      Image(
        image: ResizeImage.resizeIfNeeded(
          cacheWidth,
          null,
          CachedArtworkProvider(_url, preferLight: preferLight, store: store),
        ),
        errorBuilder: (_, _, _) =>
            const Text('fallback', textDirection: TextDirection.ltr),
        gaplessPlayback: true,
      );

  /// El disco es real: la carga tiene que correr fuera del reloj simulado.
  Future<void> show(WidgetTester tester, Widget widget) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(widget);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('two sizes of the same artwork share one download', (
    tester,
  ) async {
    await show(
      tester,
      Column(
        textDirection: TextDirection.ltr,
        children: [image(), image(cacheWidth: 200)],
      ),
    );

    final shown = tester.widgetList<RawImage>(find.byType(RawImage));
    expect(shown.map((raw) => raw.image), everyElement(isNotNull));
    expect(requests, 1);
  });

  testWidgets('a rebuild on another network keeps the image on screen', (
    tester,
  ) async {
    await show(tester, image(preferLight: () async => true));
    final before = tester.widget<RawImage>(find.byType(RawImage)).image;
    await show(tester, image(preferLight: () async => false));

    final after = tester.widget<RawImage>(find.byType(RawImage)).image;
    expect(before, isNotNull);
    expect(after!.isCloneOf(before!), isTrue);
    expect(requests, 1);
  });

  testWidgets('a damaged file shows the fallback and is requested again', (
    tester,
  ) async {
    body = Uint8List.fromList([1, 2, 3]);
    await show(tester, image());
    expect(find.text('fallback'), findsOneWidget);

    body = _png;
    await tester.pumpWidget(const SizedBox());
    await show(tester, image());
    expect(find.text('fallback'), findsNothing);
    expect(requests, 2);
  });
}
