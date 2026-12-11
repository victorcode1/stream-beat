/// Una linea de la letra. [time] es null cuando la letra no trae tiempos.
class LyricLine {
  const LyricLine({required this.text, this.time});

  final Duration? time;
  final String text;
}

/// Letra de una cancion, sincronizada (karaoke) o en texto plano.
class Lyrics {
  const Lyrics({required this.lines, required this.source});

  final List<LyricLine> lines;

  /// De donde salio la letra ("LRCLIB", "YouTube Music"…).
  final String source;

  /// Trae tiempos por linea, asi que se puede resaltar la que suena.
  bool get isSynced => lines.isNotEmpty && lines.first.time != null;

  /// Momento en que empieza y termina de cantarse la linea [index].
  ///
  /// La letra solo trae el inicio de cada linea. El final es el inicio de la
  /// siguiente, salvo que haya una pausa larga (un solo, un puente): entonces
  /// se estima por la cantidad de letras, para que el relleno no se arrastre
  /// durante la parte instrumental.
  (Duration, Duration)? lineWindow(int index) {
    if (!isSynced || index < 0 || index >= lines.length) return null;
    final start = lines[index].time!;
    final estimated = Duration(
      milliseconds: 600 + lines[index].text.length * 90,
    );
    final next = index + 1 < lines.length ? lines[index + 1].time! : null;
    final gap = next == null ? estimated : next - start;
    return (start, start + (gap < estimated ? gap : estimated));
  }

  /// Cuanto se ha cantado de la linea [index] en [position], de 0 a 1.
  double lineProgress(int index, Duration position) {
    final window = lineWindow(index);
    if (window == null) return 0;
    final (start, end) = window;
    final total = (end - start).inMilliseconds;
    if (total <= 0) return 1;
    return ((position - start).inMilliseconds / total).clamp(0.0, 1.0);
  }

  /// Indice de la linea que suena en [position], o -1 antes de la primera.
  int activeIndex(Duration position) {
    if (!isSynced) return -1;
    // Busqueda binaria: la ultima linea cuyo tiempo ya paso.
    var low = 0;
    var high = lines.length - 1;
    var found = -1;
    while (low <= high) {
      final mid = (low + high) >> 1;
      if (lines[mid].time! <= position) {
        found = mid;
        low = mid + 1;
      } else {
        high = mid - 1;
      }
    }
    return found;
  }
}

final _lrcTag = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');

/// Convierte una letra LRC (`[mm:ss.xx] texto`) en lineas ordenadas.
///
/// Una linea puede llevar varias marcas de tiempo (estribillos repetidos);
/// las etiquetas sin tiempo (`[ar:…]`, `[offset:…]`) se ignoran.
List<LyricLine> parseLrc(String raw) {
  final lines = <LyricLine>[];
  for (final rawLine in raw.split(RegExp(r'\r?\n'))) {
    final tags = _lrcTag.allMatches(rawLine).toList();
    if (tags.isEmpty) continue;
    final text = rawLine.substring(tags.last.end).trim();
    for (final tag in tags) {
      final fraction = tag.group(3) ?? '0';
      final millis = switch (fraction.length) {
        1 => int.parse(fraction) * 100,
        2 => int.parse(fraction) * 10,
        _ => int.parse(fraction),
      };
      lines.add(
        LyricLine(
          time: Duration(
            minutes: int.parse(tag.group(1)!),
            seconds: int.parse(tag.group(2)!),
            milliseconds: millis,
          ),
          text: text,
        ),
      );
    }
  }
  lines.sort((a, b) => a.time!.compareTo(b.time!));
  return lines;
}

/// Letra sin tiempos, una linea por renglon.
List<LyricLine> parsePlainLyrics(String raw) => [
  for (final line in raw.split(RegExp(r'\r?\n'))) LyricLine(text: line.trim()),
];

/// Cancion a buscar: titulo y artista limpios, a partir de lo que muestra
/// YouTube ("Artista - Cancion (Video Oficial)", canales "… - Topic"…).
class LyricsQuery {
  const LyricsQuery({
    required this.videoId,
    required this.title,
    required this.artist,
    this.duration,
  });

  /// Separa artista y titulo desde los datos crudos de YouTube.
  factory LyricsQuery.fromYouTube({
    required String videoId,
    required String title,
    required String author,
    Duration? duration,
  }) {
    var artist = _cleanArtist(author);
    var track = title;
    final dash = RegExp(r'\s[-–—]\s').firstMatch(track);
    if (dash != null) {
      artist = track.substring(0, dash.start).trim();
      track = track.substring(dash.end);
    }
    return LyricsQuery(
      videoId: videoId,
      title: _cleanTitle(track),
      artist: artist,
      duration: duration,
    );
  }

  final String videoId;
  final String title;
  final String artist;
  final Duration? duration;

  LyricsQuery withDuration(Duration duration) => LyricsQuery(
    videoId: videoId,
    title: title,
    artist: artist,
    duration: duration,
  );

  /// La duracion no cuenta: solo ayuda a elegir la version correcta.
  @override
  bool operator ==(Object other) =>
      other is LyricsQuery &&
      other.videoId == videoId &&
      other.title == title &&
      other.artist == artist;

  @override
  int get hashCode => Object.hash(videoId, title, artist);
}

final _noiseInBrackets = RegExp(
  r'\s*[\(\[][^\)\]]*(official|oficial|video|vídeo|audio|lyric|letra|visualizer|'
  r'remaster|hd|4k|mv|live|en vivo)[^\)\]]*[\)\]]',
  caseSensitive: false,
);

String _cleanTitle(String title) => title
    .replaceAll(_noiseInBrackets, '')
    .replaceAll(RegExp(r'\s*\|.*$'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _cleanArtist(String author) => author
    .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
    .replaceAll(RegExp(r'VEVO$', caseSensitive: false), '')
    .replaceAll(RegExp(r'\s*Official$', caseSensitive: false), '')
    .trim();
