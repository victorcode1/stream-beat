import 'package:flow_music/shared/widgets/song_row.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _row({required bool isFavorite}) => MaterialApp(
  home: Scaffold(
    body: SongRow(
      title: 'Cancion',
      subtitle: 'Artista',
      artworkUrl: '',
      duration: const Duration(minutes: 3),
      isFavorite: isFavorite,
      onTap: () {},
    ),
  ),
);

void main() {
  testWidgets('shows a heart only for favorite songs', (tester) async {
    await tester.pumpWidget(_row(isFavorite: true));
    expect(find.byKey(const Key('song-row-favorite')), findsOneWidget);

    await tester.pumpWidget(_row(isFavorite: false));
    expect(find.byKey(const Key('song-row-favorite')), findsNothing);
  });
}
