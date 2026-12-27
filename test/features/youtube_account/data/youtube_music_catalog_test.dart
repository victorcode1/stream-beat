import 'dart:convert';

import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_models.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_parser.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_catalog_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

Map<String, Object?> _text(String text, {String? browseId}) => {
  'runs': [
    {
      'text': text,
      if (browseId != null)
        'navigationEndpoint': {
          'browseEndpoint': {'browseId': browseId},
        },
    },
  ],
};

Map<String, Object?> _thumbnail(String url) => {
  'musicThumbnailRenderer': {
    'thumbnail': {
      'thumbnails': [
        {'url': 'small-$url'},
        {'url': url},
      ],
    },
  },
};

Map<String, Object?> _column(Map<String, Object?> text) => {
  'musicResponsiveListItemFlexColumnRenderer': {'text': text},
};

Map<String, Object?> _songRow(String videoId, String title, String artist) => {
  'musicResponsiveListItemRenderer': {
    'playlistItemData': {'videoId': videoId},
    'flexColumns': [_column(_text(title)), _column(_text(artist))],
  },
};

Map<String, Object?> _resultRow(
  String title,
  String detail,
  String browseId, {
  String? playlistId,
}) => {
  'musicResponsiveListItemRenderer': {
    'navigationEndpoint': {
      'browseEndpoint': {'browseId': browseId},
    },
    'thumbnail': _thumbnail('$browseId.jpg'),
    'flexColumns': [_column(_text(title)), _column(_text(detail))],
    if (playlistId != null)
      'overlay': {
        'musicItemThumbnailOverlayRenderer': {
          'content': {
            'musicPlayButtonRenderer': {
              'playNavigationEndpoint': {
                'watchPlaylistEndpoint': {'playlistId': playlistId},
              },
            },
          },
        },
      },
  },
};

Map<String, Object?> _card(String title, String subtitle, String browseId) => {
  'musicTwoRowItemRenderer': {
    'title': _text(title, browseId: browseId),
    'subtitle': _text(subtitle),
    'navigationEndpoint': {
      'browseEndpoint': {'browseId': browseId},
    },
    'thumbnailRenderer': _thumbnail('$browseId.jpg'),
  },
};

Map<String, Object?> _carousel(String title, List<Object?> contents) => {
  'musicCarouselShelfRenderer': {
    'header': {
      'musicCarouselShelfBasicHeaderRenderer': {'title': _text(title)},
    },
    'contents': contents,
  },
};

Map<String, Object?> _page(List<Object?> sections, {Object? header}) => {
  'contents': {
    'singleColumnBrowseResultsRenderer': {
      'tabs': [
        {
          'tabRenderer': {
            'content': {
              'sectionListRenderer': {'contents': sections},
            },
          },
        },
      ],
    },
  },
  'header': ?header,
};

void main() {
  const parser = YouTubeMusicCatalogParser();

  group('YouTubeMusicCatalogParser', () {
    test('lee la pagina del artista', () {
      final data = _page(
        [
          {
            'musicShelfRenderer': {
              'contents': [_songRow('s1', 'El Chen Chen', 'Pascual')],
            },
          },
          _carousel('Álbumes', [_card('Vocals', '2018', 'MPREb_1')]),
          _carousel('Singles y EPs', [_card('Win', '2020', 'MPREb_2')]),
          _carousel('Vídeos', [_card('Video', '1 M', 'VLPL1')]),
          _carousel('Puede que también te guste', [
            _card('El Kid', '51 K suscriptores', 'UCkid'),
          ]),
        ],
        header: {
          'musicImmersiveHeaderRenderer': {
            'title': _text('Pascual'),
            'description': _text('Desde Panamá'),
            'thumbnail': _thumbnail('banner.jpg'),
            'subscriptionButton': {
              'subscribeButtonRenderer': {
                'channelId': 'UCsub',
                'subscribed': true,
                'longSubscriberCountText': _text('5,67 K suscriptores'),
              },
            },
          },
        },
      );

      final artist = parser.parseArtist(data, 'UCpascual');

      expect(artist.name, 'Pascual');
      expect(artist.description, 'Desde Panamá');
      expect(artist.thumbnailUrl, 'banner.jpg');
      expect(artist.subscriberText, '5,67 K suscriptores');
      expect(artist.subscriptionChannelId, 'UCsub');
      expect(artist.subscribed, isTrue);
      expect(artist.topSongs.single.videoId, 's1');
      expect(artist.albumShelves.map((shelf) => shelf.title), [
        'Álbumes',
        'Singles y EPs',
      ]);
      expect(artist.similarArtists.single.id, 'UCkid');
    });

    test('lee donde esta el resto de canciones y sencillos', () {
      final singles = _carousel('Singles', [_card('Win', '2020', 'MPREb_2')]);
      final header =
          (singles['musicCarouselShelfRenderer']! as Map)['header'] as Map;
      (header['musicCarouselShelfBasicHeaderRenderer']
          as Map)['moreContentButton'] = {
        'buttonRenderer': {
          'navigationEndpoint': {
            'browseEndpoint': {'browseId': 'MPADUC1', 'params': 'p1'},
          },
        },
      };
      final artist = parser.parseArtist(
        _page([
          {
            'musicShelfRenderer': {
              'contents': [_songRow('s1', 'El Chen Chen', 'Pascual')],
              'bottomEndpoint': {
                'browseEndpoint': {'browseId': 'VLOLAK5uy_songs'},
              },
            },
          },
          singles,
        ]),
        'UC1',
      );

      expect(artist.songsPlaylistId, 'OLAK5uy_songs');
      expect(artist.albumShelves.single.moreBrowseId, 'MPADUC1');
      expect(artist.albumShelves.single.moreParams, 'p1');
    });

    test('lee el album con su artista, lista y canciones', () {
      final data = {
        'contents': {
          'twoColumnBrowseResultsRenderer': {
            'tabs': [
              {
                'tabRenderer': {
                  'content': {
                    'sectionListRenderer': {
                      'contents': [
                        {
                          'musicResponsiveHeaderRenderer': {
                            'title': _text('Vocals Vol.3'),
                            'subtitle': _text('Álbum • 2018'),
                            'secondSubtitle': _text('2 canciones'),
                            'straplineTextOne': _text(
                              'Pascual',
                              browseId: 'UCpascual',
                            ),
                            'thumbnail': _thumbnail('cover.jpg'),
                            'buttons': [
                              {
                                'toggleButtonRenderer': {'isToggled': false},
                              },
                              {
                                'musicPlayButtonRenderer': {
                                  'playNavigationEndpoint': {
                                    'watchPlaylistEndpoint': {
                                      'playlistId': 'OLAK5uy_album',
                                    },
                                  },
                                },
                              },
                            ],
                          },
                        },
                      ],
                    },
                  },
                },
              },
            ],
            'secondaryContents': {
              'sectionListRenderer': {
                'contents': [
                  {
                    'musicShelfRenderer': {
                      'contents': [
                        _songRow('t1', 'Uno', ''),
                        _songRow('t2', 'Dos', 'Otro'),
                      ],
                    },
                  },
                ],
              },
            },
          },
        },
      };

      final album = parser.parseAlbum(data, 'MPREb_1');

      expect(album.title, 'Vocals Vol.3');
      expect(album.artist, 'Pascual');
      expect(album.artistId, 'UCpascual');
      expect(album.subtitle, 'Álbum • 2018 • 2 canciones');
      expect(album.playlistId, 'OLAK5uy_album');
      expect(album.saved, isFalse);
      // La fila sin artista toma el del album.
      expect(album.tracks.map((song) => song.channelTitle), [
        'Pascual',
        'Otro',
      ]);
    });

    test('sin cuenta el album no dice si esta guardado', () {
      final album = parser.parseAlbum({
        'musicResponsiveHeaderRenderer': {
          'title': _text('A'),
          'buttons': [
            {
              'toggleButtonRenderer': {
                'isToggled': false,
                'defaultNavigationEndpoint': {
                  'modalEndpoint': {
                    'modal': {'signInEndpoint': {}},
                  },
                },
              },
            },
          ],
        },
      }, 'MPREb_1');

      expect(album.saved, isNull);
    });

    test('lee los estados de animo y generos', () {
      Map<String, Object?> button(String title, String params) => {
        'musicNavigationButtonRenderer': {
          'buttonText': _text(title),
          'solid': {'leftStripeColor': 4291611852},
          'clickCommand': {
            'browseEndpoint': {
              'browseId': 'FEmusic_moods_and_genres_category',
              'params': params,
            },
          },
        },
      };
      final data = _page([
        {
          'gridRenderer': {
            'header': {
              'gridHeaderRenderer': {'title': _text('Estados de ánimo')},
            },
            'items': [button('Fiesta', 'p1'), button('Dormir', 'p2')],
          },
        },
        {
          'gridRenderer': {
            'header': {
              'gridHeaderRenderer': {'title': _text('Géneros')},
            },
            'items': [button('Salsa', 'p3')],
          },
        },
      ]);

      final sections = parser.parseMoods(data);

      expect(sections.map((section) => section.title), [
        'Estados de ánimo',
        'Géneros',
      ]);
      expect(sections.first.moods.map((mood) => mood.params), ['p1', 'p2']);
      expect(sections.first.moods.first.color, 4291611852);
    });

    test('las novedades son albumes sin repetir', () {
      final data = _page([
        {
          'gridRenderer': {
            'items': [
              _card('Nuevo', 'Álbum • Artista', 'MPREb_1'),
              _card('Nuevo', 'Álbum • Artista', 'MPREb_1'),
              _card('Lista', 'Lista', 'VLPL1'),
            ],
          },
        },
      ]);

      expect(parser.parseNewReleases(data).map((album) => album.browseId), [
        'MPREb_1',
      ]);
    });

    test('«Relacionado» sale de su pestaña y omite la cancion actual', () {
      final next = {
        'tabs': [
          {
            'tabRenderer': {
              'endpoint': {
                'browseEndpoint': {
                  'browseId': 'MPLYt_x',
                  'browseEndpointContextSupportedConfigs': {
                    'browseEndpointContextMusicConfig': {
                      'pageType': 'MUSIC_PAGE_TYPE_TRACK_LYRICS',
                    },
                  },
                },
              },
            },
          },
          {
            'tabRenderer': {
              'endpoint': {
                'browseEndpoint': {
                  'browseId': 'MPTRt_x',
                  'browseEndpointContextSupportedConfigs': {
                    'browseEndpointContextMusicConfig': {
                      'pageType': 'MUSIC_PAGE_TYPE_TRACK_RELATED',
                    },
                  },
                },
              },
            },
          },
        ],
      };
      expect(parser.relatedBrowseId(next), 'MPTRt_x');

      final related = {
        'contents': {
          'sectionListRenderer': {
            'contents': [
              _carousel('También te puede interesar', [
                _songRow('now', 'Actual', 'A'),
                _songRow('r1', 'Otra', 'B'),
              ]),
              _carousel('Otras actuaciones', [_songRow('r1', 'Otra', 'B')]),
            ],
          },
        },
      };
      expect(parser.parseRelated(related, 'now').map((s) => s.videoId), ['r1']);
    });

    test('lee las sugerencias de busqueda', () {
      Map<String, Object?> suggestion(String text) => {
        'searchSuggestionRenderer': {
          'suggestion': {
            'runs': [
              {'text': 'bad bun', 'bold': true},
              {'text': text},
            ],
          },
        },
      };
      final data = {
        'contents': [
          {
            'searchSuggestionsSectionRenderer': {
              'contents': [suggestion('ny'), suggestion('ny mix')],
            },
          },
        ],
      };

      expect(parser.parseSearchSuggestions(data), [
        'bad bunny',
        'bad bunny mix',
      ]);
    });

    test('la busqueda filtrada lee albumes, artistas y listas', () {
      final albums = parser.parseSearch({
        'contents': [
          _resultRow(
            'Un Verano Sin Ti',
            'Álbum • Bad Bunny • 2022',
            'MPREb_v',
            playlistId: 'OLAK5uy_v',
          ),
        ],
      }, YouTubeMusicSearchFilter.albums);
      expect(albums.albums.single.subtitle, 'Bad Bunny • 2022');
      expect(albums.albums.single.playlistId, 'OLAK5uy_v');

      final artists = parser.parseSearch({
        'contents': [
          _resultRow('Bad Bunny', 'Artista • 144 M usuarios', 'UCbb'),
        ],
      }, YouTubeMusicSearchFilter.artists);
      expect(artists.artists.single.id, 'UCbb');
      expect(artists.artists.single.subtitle, '144 M usuarios');

      final playlists = parser.parseSearch({
        'contents': [_resultRow('Éxitos', 'CubaMex • 4 M', 'VLPLx')],
      }, YouTubeMusicSearchFilter.playlists);
      expect(playlists.playlists.single.id, 'PLx');
    });

    test('prefiere el artista con el nombre exacto', () {
      final data = {
        'contents': [
          _resultRow('Pascual Tributo', 'Artista', 'UCother'),
          _resultRow('Pascual', 'Artista', 'UCpascual'),
        ],
      };

      expect(parser.pickArtistId(data, 'pascual'), 'UCpascual');
      expect(parser.pickArtistId(data, 'Nadie'), 'UCother');
    });
  });

  group('YouTubeMusicCatalogRepository', () {
    test('«Relacionado» pide la pestaña y luego su pagina', () async {
      final bodies = <Map<String, Object?>>[];
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, Object?>;
        bodies.add(body);
        final page = request.url.path.endsWith('/next')
            ? {
                'tabRenderer': {
                  'endpoint': {
                    'browseEndpoint': {
                      'browseId': 'MPTRt_x',
                      'browseEndpointContextSupportedConfigs': {
                        'browseEndpointContextMusicConfig': {
                          'pageType': 'MUSIC_PAGE_TYPE_TRACK_RELATED',
                        },
                      },
                    },
                  },
                },
              }
            : {
                'sectionListRenderer': {
                  'contents': [
                    _carousel('Relacionado', [_songRow('r1', 'Otra', 'B')]),
                  ],
                },
              };
        return http.Response.bytes(utf8.encode(jsonEncode(page)), 200);
      });

      final songs = await YouTubeMusicCatalogRepository(
        client: client,
      ).fetchRelated('now');

      expect(bodies.first['videoId'], 'now');
      expect(bodies.last['browseId'], 'MPTRt_x');
      expect(songs.single.videoId, 'r1');
    });

    test('si falla con la sesion repite sin ella', () async {
      final cookies = <String?>[];
      final client = MockClient((request) async {
        cookies.add(request.headers['cookie']);
        if (request.headers['cookie'] != null) {
          return http.Response('', 500);
        }
        return http.Response(jsonEncode({'contents': []}), 200);
      });

      await YouTubeMusicCatalogRepository(
        client: client,
        session: (_) => {'cookie': 'SID=x'},
      ).fetchMoods();

      expect(cookies, ['SID=x', null]);
    });

    test('la busqueda filtrada envia el parametro del filtro', () async {
      late Map<String, Object?> sent;
      final client = MockClient((request) async {
        sent = jsonDecode(request.body) as Map<String, Object?>;
        return http.Response(jsonEncode({'contents': []}), 200);
      });

      await YouTubeMusicCatalogRepository(
        client: client,
      ).search('salsa', YouTubeMusicSearchFilter.albums);

      expect(sent['query'], 'salsa');
      expect(
        sent['params'],
        youtubeMusicSearchParams[YouTubeMusicSearchFilter.albums],
      );
    });
  });

  test('pide todas las paginas de sencillos sin repetir', () async {
    final bodies = <Map<String, Object?>>[];
    final repository = YouTubeMusicCatalogRepository(
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, Object?>;
        bodies.add(body);
        final first = body['continuation'] == null;
        return http.Response(
          jsonEncode({
            'gridRenderer': {
              'items': first
                  ? [_card('A', '2020', 'MPREb_1'), _card('B', '', 'MPREb_2')]
                  : [_card('B', '', 'MPREb_2'), _card('C', '', 'MPREb_3')],
              if (first)
                'continuations': [
                  {
                    'nextContinuationData': {'continuation': 'page2'},
                  },
                ],
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final albums = await repository.fetchShelfAlbums(
      const YouTubeMusicAlbumShelf(
        title: 'Singles',
        albums: [],
        moreBrowseId: 'MPADUC1',
        moreParams: 'p1',
      ),
    );

    expect(albums.map((album) => album.title), ['A', 'B', 'C']);
    expect(bodies.first['params'], 'p1');
    expect(bodies, hasLength(2));
  });
}
