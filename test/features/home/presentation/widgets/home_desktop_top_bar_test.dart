import 'package:flow_music/features/home/presentation/controllers/home_search_scope.dart';
import 'package:flow_music/features/home/presentation/widgets/home_desktop_top_bar.dart';
import 'package:flow_music/features/search/presentation/controllers/search_history_controller.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_cookie.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  testWidgets('suggestions open under the search pill with its width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1470, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final queries = <String>[];

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchHistoryControllerProvider.overrideWith(_History.new),
          youtubeMusicAccountControllerProvider.overrideWith(
            _NoYouTubeAccount.new,
          ),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: Column(
              children: [
                HomeDesktopTopBar(
                  query: queries.add,
                  searchScope: HomeSearchScope.music,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    final pill = tester.getRect(
      find.ancestor(
        of: find.byType(TextField),
        matching: find.byType(AnimatedContainer),
      ),
    );
    final panel = tester.getRect(
      find.ancestor(
        of: find.text('quiereme'),
        matching: find.byType(BackdropFilter),
      ),
    );
    expect(panel.left, pill.left);
    expect(panel.width, pill.width);
    expect(panel.top, greaterThanOrEqualTo(pill.bottom));

    await tester.tap(find.text('quiero repetir'));
    await tester.pumpAndSettle();
    expect(queries, ['quiero repetir']);
  });
}

class _History extends SearchHistoryController {
  @override
  List<String> build() => const ['quiereme', 'quiero repetir'];

  @override
  Future<void> record(String query) async {}
}

class _NoYouTubeAccount extends YouTubeMusicAccountController {
  @override
  YouTubeMusicCookie? build() => null;
}
