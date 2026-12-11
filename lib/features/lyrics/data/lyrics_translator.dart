import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Traduccion de una letra, alineada linea por linea con la original.
class LyricsTranslation {
  const LyricsTranslation({required this.lines, this.sourceLanguage});

  /// Traduccion de cada linea; null en las vacias o si no llego.
  final List<String?> lines;

  /// Idioma detectado de la letra ("en", "es"…), si se supo.
  final String? sourceLanguage;
}

/// Traduce letras con el traductor de Google que usa su extension de Chrome:
/// no pide clave, detecta el idioma solo y devuelve una traduccion por cada
/// linea enviada, en el mismo orden.
class LyricsTranslator {
  LyricsTranslator({http.Client? client}) : _client = client;

  final http.Client? _client;

  static final _endpoint = Uri.parse(
    'https://clients5.google.com/translate_a/t',
  );

  /// Lineas por peticion; las letras largas se piden por partes.
  static const _batchLines = 60;
  static const _batchChars = 4000;

  Future<LyricsTranslation> translate(
    List<String> lines,
    String targetLanguage,
  ) async {
    // Los estribillos se repiten: cada texto distinto se traduce una vez.
    final unique = <String>[];
    final seen = <String>{};
    for (final line in lines) {
      final text = line.trim();
      if (text.isNotEmpty && seen.add(text)) unique.add(text);
    }
    if (unique.isEmpty) {
      return LyricsTranslation(lines: List.filled(lines.length, null));
    }

    final client = _client ?? http.Client();
    final translated = <String, String>{};
    final languages = <String, int>{};
    try {
      for (final batch in _batches(unique)) {
        final results = await _request(client, batch, targetLanguage);
        for (var i = 0; i < batch.length && i < results.length; i++) {
          final (text, language) = results[i];
          if (text.isNotEmpty) translated[batch[i]] = text;
          if (language != null) {
            languages[language] = (languages[language] ?? 0) + 1;
          }
        }
      }
    } finally {
      if (_client == null) client.close();
    }

    final source = languages.entries.isEmpty
        ? null
        : languages.entries.reduce((a, b) => a.value >= b.value ? a : b).key;
    return LyricsTranslation(
      sourceLanguage: source,
      lines: [for (final line in lines) translated[line.trim()]],
    );
  }

  Iterable<List<String>> _batches(List<String> texts) sync* {
    var batch = <String>[];
    var chars = 0;
    for (final text in texts) {
      if (batch.isNotEmpty &&
          (batch.length >= _batchLines || chars + text.length > _batchChars)) {
        yield batch;
        batch = [];
        chars = 0;
      }
      batch.add(text);
      chars += text.length;
    }
    if (batch.isNotEmpty) yield batch;
  }

  Future<List<(String, String?)>> _request(
    http.Client client,
    List<String> texts,
    String targetLanguage,
  ) async {
    final uri = _endpoint.replace(
      queryParameters: {
        'client': 'dict-chrome-ex',
        'sl': 'auto',
        'tl': targetLanguage,
      },
    );
    final body = texts.map((t) => 'q=${Uri.encodeQueryComponent(t)}').join('&');
    final response = await client
        .post(
          uri,
          headers: const {
            'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
          },
          body: body,
        )
        .timeout(const Duration(seconds: 15));
    if (response.statusCode != 200) {
      throw http.ClientException(
        'Translation failed: ${response.statusCode}',
        uri,
      );
    }
    return parseTranslationResponse(utf8.decode(response.bodyBytes));
  }
}

/// Lee la respuesta: `[["texto","en"], …]` con idioma detectado, o
/// `["texto", …]` cuando el idioma de origen se dio fijo.
@visibleForTesting
List<(String, String?)> parseTranslationResponse(String body) {
  final decoded = jsonDecode(body);
  if (decoded is! List) return const [];
  return [
    for (final item in decoded)
      switch (item) {
        [final String text, final String language, ...] => (text, language),
        [final String text, ...] => (text, null),
        final String text => (text, null),
        _ => ('', null),
      },
  ];
}
