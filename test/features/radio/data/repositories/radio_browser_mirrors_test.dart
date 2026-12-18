import 'package:flow_music/features/radio/data/repositories/radio_browser_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('uses a known mirror for Panama when discovery returns 503', () async {
    final requests = <Uri>[];
    final client = MockClient((request) async {
      requests.add(request.url);
      if (request.url.host == 'fi1.api.radio-browser.info') {
        return http.Response(
          '[{"name":"Radio Panamá","url":"https://example.com/live"}]',
          200,
        );
      }
      return http.Response('no available server', 503);
    });
    addTearDown(client.close);
    final repository = RadioBrowserRepository(client: client);

    final stations = await repository.searchStations(countryCode: 'PA');

    expect(stations.single.name, 'Radio Panamá');
    expect(requests.map((uri) => uri.host), [
      'all.api.radio-browser.info',
      'fi1.api.radio-browser.info',
    ]);
    expect(requests.last.queryParameters['countrycode'], 'PA');
  });

  test('shares discovery and refreshes it after all mirrors fail', () async {
    var discoveries = 0;
    final client = MockClient((request) async {
      if (request.url.host == 'all.api.radio-browser.info') {
        discoveries++;
        if (discoveries == 2) {
          return http.Response('[{"name":"healthy.radio.test"}]', 200);
        }
      }
      return request.url.host == 'healthy.radio.test'
          ? http.Response('[]', 200)
          : http.Response('no available server', 503);
    });
    addTearDown(client.close);
    final repository = RadioBrowserRepository(client: client);

    await Future.wait([
      expectLater(
        repository.searchStations(countryCode: 'PA'),
        throwsA(isA<RadioBrowserException>()),
      ),
      expectLater(repository.topTags(), throwsA(isA<RadioBrowserException>())),
    ]);
    expect(discoveries, 1);

    expect(await repository.searchStations(countryCode: 'PA'), isEmpty);
    expect(discoveries, 2);
  });
}
