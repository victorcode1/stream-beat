import 'package:flow_music/features/lyrics/domain/lyrics.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parseLrc', () {
    test('parses timestamps and sorts repeated tags', () {
      const raw = '''
[ar:Artist]
[00:10.50]Second line
[00:05.2][00:20.000]Repeated line
''';
      final lines = parseLrc(raw);
      expect(lines, hasLength(3));
      expect(lines[0].time, const Duration(seconds: 5, milliseconds: 200));
      expect(lines[0].text, 'Repeated line');
      expect(lines[1].time, const Duration(seconds: 10, milliseconds: 500));
      expect(lines[1].text, 'Second line');
      expect(lines[2].time, const Duration(seconds: 20));
      expect(lines[2].text, 'Repeated line');
    });

    test('Lyrics.activeIndex returns active line via binary search', () {
      final lyrics = Lyrics(
        source: 'LRCLIB',
        lines: parseLrc('[00:05.00]One\n[00:12.00]Two\n[00:20.00]Three'),
      );
      expect(lyrics.isSynced, isTrue);
      expect(lyrics.activeIndex(const Duration(seconds: 2)), -1);
      expect(lyrics.activeIndex(const Duration(seconds: 5)), 0);
      expect(lyrics.activeIndex(const Duration(seconds: 15)), 1);
      expect(lyrics.activeIndex(const Duration(seconds: 30)), 2);
    });
  });

  group('parsePlainLyrics', () {
    test('parses plain lines without timestamps', () {
      final lyrics = Lyrics(
        source: 'YouTube Music',
        lines: parsePlainLyrics('Line 1\nLine 2'),
      );
      expect(lyrics.isSynced, isFalse);
      expect(lyrics.activeIndex(const Duration(seconds: 5)), -1);
      expect(lyrics.lines.map((l) => l.text), ['Line 1', 'Line 2']);
    });
  });

  group('lineProgress', () {
    final lyrics = Lyrics(
      source: 'test',
      lines: parseLrc('''
[00:10.00]Hola
[00:12.00]Una linea larga que dura mucho mas que dos segundos
[01:00.00]Final
'''),
    );

    test('fills a short line over its estimated singing time', () {
      // "Hola": 600 ms + 4 letras × 90 ms = 960 ms, antes de la siguiente.
      expect(lyrics.lineWindow(0), (
        const Duration(seconds: 10),
        const Duration(milliseconds: 10960),
      ));
      expect(lyrics.lineProgress(0, const Duration(seconds: 10)), 0);
      expect(
        lyrics.lineProgress(0, const Duration(milliseconds: 10480)),
        closeTo(0.5, 0.01),
      );
      expect(lyrics.lineProgress(0, const Duration(seconds: 11)), 1);
    });

    test('long instrumental gaps end by the length of the text', () {
      final (start, end) = lyrics.lineWindow(1)!;
      expect(start, const Duration(seconds: 12));
      expect(end, lessThan(const Duration(seconds: 60)));
      expect(lyrics.lineProgress(1, const Duration(seconds: 30)), 1);
    });

    test('plain lyrics have no progress', () {
      final plain = Lyrics(source: 'test', lines: parsePlainLyrics('a\nb'));
      expect(plain.lineWindow(0), isNull);
      expect(plain.lineProgress(0, const Duration(seconds: 5)), 0);
    });
  });
}
