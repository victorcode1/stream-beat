import 'package:flow_music/features/country_news/data/gdelt_news_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test(
    'uses FIPS and source language, deduplicates and caches each query',
    () async {
      var now = DateTime.utc(2026, 12, 16);
      final queries = <String>[];
      final repository = GdeltNewsRepository(
        now: () => now,
        wait: (duration) async {
          now = now.add(duration);
        },
        client: MockClient((request) async {
          queries.add(request.url.queryParameters['query']!);
          expect(request.url.queryParameters['timespan'], '3d');
          return http.Response('''
          {"articles":[
            {"title":"Titular  de prueba","url":"https://medio.example/a"},
            {"title":"Titular de prueba","url":"https://medio.example/b"},
            {"title":"URL inválida","url":"https:broken"}
          ]}
        ''', 200);
        }),
      );
      addTearDown(repository.close);

      final results = await Future.wait([
        repository.headlines('PA', languageCode: 'es'),
        repository.headlines('PA', languageCode: 'es'),
        repository.headlines('PA', languageCode: 'en'),
      ]);
      expect(results.first.single.title, 'Titular de prueba');
      expect(results.first.single.domain, 'medio.example');
      expect(identical(results[0], results[1]), isTrue);
      expect(queries, [
        'sourcecountry:PM sourcelang:spanish',
        'sourcecountry:PM sourcelang:english',
      ]);
      expect(now, DateTime.utc(2026, 12, 16, 0, 0, 6));

      await repository.headlines('PA', languageCode: 'es');
      expect(queries, hasLength(2));
    },
  );

  test('a plain-text rate limit does not surface an error', () async {
    final repository = GdeltNewsRepository(
      client: MockClient(
        (_) async => http.Response('Please wait 5 seconds', 200),
      ),
    );
    addTearDown(repository.close);
    expect(await repository.headlines('PA', languageCode: 'es'), isEmpty);
  });
}
