import 'package:flow_music/features/song/domain/artist_credit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('splitArtistNames', () {
    test('separa comas, «y», «&» y «feat.»', () {
      expect(splitArtistNames('Daft Punk, Pharrell Williams y Nile Rodgers'), [
        'Daft Punk',
        'Pharrell Williams',
        'Nile Rodgers',
      ]);
      expect(splitArtistNames('Daft Punk & Julian Casablancas'), [
        'Daft Punk',
        'Julian Casablancas',
      ]);
      expect(splitArtistNames('Bad Bunny feat. Drake'), ['Bad Bunny', 'Drake']);
    });

    test('un solo artista queda igual y sin «- Topic»', () {
      expect(splitArtistNames('Daft Punk'), ['Daft Punk']);
      expect(splitArtistNames('japanese - Topic'), ['japanese']);
      expect(splitArtistNames('  '), isEmpty);
    });
  });

  group('richerArtistCredit', () {
    test('prefiere el credito del catalogo con mas artistas', () {
      expect(
        richerArtistCredit(
          'Daft Punk',
          'Daft Punk, Pharrell Williams y Nile Rodgers',
        ),
        'Daft Punk, Pharrell Williams y Nile Rodgers',
      );
    });

    test('conserva el autor del video si el catalogo es otro', () {
      expect(richerArtistCredit('Daft Punk', 'Otro canal'), 'Daft Punk');
      expect(richerArtistCredit('Daft Punk', null), 'Daft Punk');
      expect(richerArtistCredit(null, 'Bad Bunny'), 'Bad Bunny');
    });
  });
}
