import 'dart:convert';

import 'package:flow_music/features/lyrics/data/lyrics_translator.dart';
import 'package:flow_music/features/lyrics/domain/lyrics.dart';
import 'package:flow_music/features/lyrics/presentation/widgets/player_lyrics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('parseTranslationResponse lee texto e idioma detectado', () {
    expect(parseTranslationResponse('[["Hola","en"],["Adiós","en"]]'), [
      ('Hola', 'en'),
      ('Adiós', 'en'),
    ]);
    expect(parseTranslationResponse('["Hola","Adiós"]'), [
      ('Hola', null),
      ('Adiós', null),
    ]);
  });

  test('traduce cada texto una vez y respeta el orden de las lineas', () async {
    final requests = <List<String>>[];
    final client = MockClient((request) async {
      expect(request.url.host, 'clients5.google.com');
      expect(request.url.queryParameters['tl'], 'es');
      final texts = request.body
          .split('&')
          .map((part) => Uri.decodeQueryComponent(part.substring(2)))
          .toList();
      requests.add(texts);
      return http.Response.bytes(
        utf8.encode(
          jsonEncode([
            for (final t in texts) ['ES:$t', 'en'],
          ]),
        ),
        200,
      );
    });

    final result = await LyricsTranslator(
      client: client,
    ).translate(['Get lucky', '', 'Up all night', 'Get lucky'], 'es');

    expect(requests, [
      ['Get lucky', 'Up all night'],
    ]);
    expect(result.sourceLanguage, 'en');
    expect(result.lines, [
      'ES:Get lucky',
      null,
      'ES:Up all night',
      'ES:Get lucky',
    ]);
  });

  test('translatedLine oculta lo que ya esta en ese idioma', () {
    const lyrics = Lyrics(
      source: 'test',
      lines: [
        LyricLine(text: 'Tamos lindo'),
        LyricLine(text: 'Get lucky'),
      ],
    );
    final translation = ['tamos lindo', 'Tener suerte'];
    expect(translatedLine(translation, lyrics, 0), isNull);
    expect(translatedLine(translation, lyrics, 1), 'Tener suerte');
    expect(translatedLine(null, lyrics, 1), isNull);
    expect(translatedLine(translation, lyrics, 5), isNull);
  });
}
