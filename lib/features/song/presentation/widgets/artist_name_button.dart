import 'package:flow_music/features/song/domain/artist_credit.dart';
import 'package:flutter/material.dart';

import 'artist_songs_sheet.dart';

/// Nombres de los artistas; cada uno abre el catalogo de ese artista.
///
/// Con varios artistas («Daft Punk, Pharrell Williams y Nile Rodgers») se
/// muestran todos, cada uno tocable por separado. El chevron al final, del
/// mismo color que el texto, es la señal de que el nombre lleva a otra parte
/// (convencion de Apple Music y Spotify) sin competir con el titulo.
class ArtistNameButton extends StatelessWidget {
  const ArtistNameButton({
    super.key,
    required this.artist,
    this.style,
    this.textAlign,
  });

  final String artist;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    final names = splitArtistNames(artist);
    if (names.isEmpty) return const SizedBox.shrink();
    final effective = DefaultTextStyle.of(context).style.merge(style);
    final fontSize = effective.fontSize ?? 14;
    final chevron = Icon(
      Icons.chevron_right_rounded,
      size: fontSize * 1.25,
      color: effective.color,
    );

    if (names.length == 1) {
      return _ArtistLink(
        name: names.single,
        style: style,
        textAlign: textAlign,
        trailing: chevron,
      );
    }

    final centered = textAlign == TextAlign.center;
    return Wrap(
      alignment: centered ? WrapAlignment.center : WrapAlignment.start,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (var i = 0; i < names.length; i++)
          _ArtistLink(
            name: names[i],
            style: style,
            textAlign: textAlign,
            trailing: i == names.length - 1
                ? chevron
                : Text(_separator(i, names.length), style: style),
          ),
      ],
    );
  }

  /// «, » entre nombres y « & » antes del ultimo, sin depender del idioma.
  static String _separator(int index, int count) =>
      index == count - 2 ? ' & ' : ', ';
}

class _ArtistLink extends StatelessWidget {
  const _ArtistLink({
    required this.name,
    required this.trailing,
    this.style,
    this.textAlign,
  });

  final String name;
  final Widget trailing;
  final TextStyle? style;
  final TextAlign? textAlign;

  @override
  Widget build(BuildContext context) {
    // Flexible: un nombre largo se corta con «…» en vez de desbordar.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Semantics(
            button: true,
            label: name,
            excludeSemantics: true,
            child: InkWell(
              onTap: () => showArtistSongs(context, name),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: textAlign,
                  style: style,
                ),
              ),
            ),
          ),
        ),
        if (trailing is Icon) const SizedBox(width: 2),
        trailing,
      ],
    );
  }
}
