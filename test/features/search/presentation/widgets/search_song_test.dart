import 'package:flow_music/features/search/presentation/widgets/search_song.dart';
import 'package:flow_music/features/search/presentation/widgets/youtube_music_search_extras.dart';
import 'package:flow_music/features/song/presentation/pages/song.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('submitted queries render a results list instead of a player', (
    tester,
  ) async {
    final delegate = ViewSearchDelegate()..query = 'previous search';
    late Widget results;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            results = delegate.buildResults(context);
            return const SizedBox();
          },
        ),
      ),
    );
    // Resultados con filtros; «Todo» es la lista de siempre.
    expect(results, isA<FilteredSearchResults>());
    expect(results, isNot(isA<SongWidget>()));
    expect((results as FilteredSearchResults).query, 'previous search');
    delegate.dispose();
  });
}
