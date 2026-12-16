import 'dart:convert';

import 'package:flow_music/features/artist_info/data/wikidata_artist_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

List<Object> _claim(Object value) => [
  {
    'mainsnak': {
      'datavalue': {'value': value},
    },
  },
];

void main() {
  test(
    'joins Wikidata claims, localized labels and Commons attribution',
    () async {
      var calls = 0;
      final repository = WikidataArtistRepository(
        client: MockClient((request) async {
          calls++;
          final query = request.url.queryParameters;
          final Object response;
          if (query['action'] == 'wbsearchentities') {
            expect(query['uselang'], 'es');
            response = {
              'search': [
                {'id': 'Q1'},
                {'id': 'Q2'},
              ],
            };
          } else if (query['ids'] == 'Q1|Q2') {
            response = {
              'entities': {
                'Q1': {
                  'claims': {
                    'P31': _claim({'id': 'Q3'}),
                  },
                },
                'Q2': {
                  'labels': {
                    'es': {'value': 'Artista'},
                  },
                  'claims': {
                    'P31': _claim({'id': 'Q5'}),
                    'P18': _claim('Photo.jpg'),
                    'P27': _claim({'id': 'Q4'}),
                    'P136': _claim({'id': 'Q6'}),
                  },
                  'sitelinks': {
                    'eswiki': {'url': 'https://es.wikipedia.org/wiki/Artista'},
                  },
                },
              },
            };
          } else if (query['action'] == 'wbgetentities') {
            response = {
              'entities': {
                'Q4': {
                  'labels': {
                    'es': {'value': 'Panamá'},
                  },
                },
                'Q6': {
                  'labels': {
                    'es': {'value': 'Pop'},
                  },
                },
              },
            };
          } else {
            expect(query['titles'], 'File:Photo.jpg');
            response = {
              'query': {
                'pages': {
                  '1': {
                    'imageinfo': [
                      {
                        'thumburl': 'https://upload.wikimedia.org/photo.jpg',
                        'descriptionurl':
                            'https://commons.wikimedia.org/wiki/File:Photo.jpg',
                        'extmetadata': {
                          'Artist': {'value': '<a>Autora</a>'},
                          'LicenseShortName': {'value': 'CC BY 4.0'},
                        },
                      },
                    ],
                  },
                },
              },
            };
          }
          return http.Response.bytes(
            utf8.encode(jsonEncode(response)),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        }),
      );
      addTearDown(repository.close);

      final info = (await repository.lookup('Artista', languageCode: 'es'))!;
      expect(info.name, 'Artista');
      expect(info.origin, 'Panamá');
      expect(info.genres, ['Pop']);
      expect(info.wikipediaUrl, contains('es.wikipedia.org'));
      expect(info.photo?.credit, contains('Autora'));
      expect(info.photo?.credit, contains('CC BY 4.0'));
      await repository.lookup('Artista', languageCode: 'es');
      expect(calls, 4);
    },
  );

  test('missing artist returns an empty result', () async {
    final repository = WikidataArtistRepository(
      client: MockClient((_) async => http.Response('{"search":[]}', 200)),
    );
    addTearDown(repository.close);
    expect(await repository.lookup('Artista', languageCode: 'es'), isNull);
  });
}
