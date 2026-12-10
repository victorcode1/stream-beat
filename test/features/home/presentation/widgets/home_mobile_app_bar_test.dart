import 'package:flow_music/features/search/presentation/controllers/search_history_controller.dart';
import 'package:flow_music/core/audio/now_playing_provider.dart';
import 'package:flow_music/core/connectivity/internet_status_provider.dart';
import 'package:flow_music/features/favorites/data/favorite_song.dart';
import 'package:flow_music/features/favorites/presentation/controllers/favorites_controller.dart';
import 'package:flow_music/features/favorites/presentation/pages/favorites_page.dart';
import 'package:flow_music/features/home/presentation/pages/home_page.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_cookie.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/home/presentation/widgets/app_bar.dart';
import 'package:flow_music/features/home/presentation/widgets/home_mobile_app_bar.dart';
import 'package:flow_music/features/radio/data/models/radio_playlist.dart';
import 'package:flow_music/features/radio/data/models/radio_station.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_favorites_controller.dart';
import 'package:flow_music/features/radio/presentation/controllers/radio_playlists_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  group('HomeMobileAppBar', () {
    testWidgets('filters the visible favorites and restores them on close', (
      tester,
    ) async {
      final router = GoRouter(
        initialLocation: '/favorites',
        routes: [
          GoRoute(
            path: '/favorites',
            builder: (_, _) => const HomePage(child: FavoritesPage()),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            favoritesControllerProvider.overrideWith(_TestFavorites.new),
            nowPlayingTitleProvider.overrideWith((_) => Stream.value(null)),
            nowPlayingIdProvider.overrideWith((_) => Stream.value(null)),
            nowPlayingIsPlayingProvider.overrideWith(
              (_) => Stream.value(false),
            ),
            searchHistoryControllerProvider.overrideWith(
              _EmptySearchHistory.new,
            ),
            internetStatusProvider.overrideWith((_) => const Stream.empty()),
            youtubeMusicAccountControllerProvider.overrideWith(
              _NoYouTubeAccount.new,
            ),
            radioFavoritesControllerProvider.overrideWith(
              _NoFavoriteStations.new,
            ),
            radioPlaylistsControllerProvider.overrideWith(
              _NoRadioPlaylists.new,
            ),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('My Heart'), findsOneWidget);
      expect(find.text('Tu Juguete'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.search_rounded));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'wayne');
      await tester.pumpAndSettle();

      expect(find.text('My Heart'), findsOneWidget);
      expect(find.text('Tu Juguete'), findsNothing);
      await tester.tap(find.byIcon(Icons.close_rounded));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNothing);
      expect(find.text('My Heart'), findsOneWidget);
      expect(find.text('Tu Juguete'), findsOneWidget);
    });

    test('preferredSize matches compact app bar height', () {
      const widget = HomeMobileAppBar(
        showNowPlayingDetails: false,
        showMiniPlayer: false,
      );

      expect(widget.preferredSize.height, kToolbarHeight + 20);
    });

    test('preferredSize matches now playing details height', () {
      const widget = HomeMobileAppBar(
        showNowPlayingDetails: true,
        showMiniPlayer: false,
      );

      expect(widget.preferredSize.height, kToolbarHeight + 40);
    });

    testWidgets('builds AppAbarMain and forwards wrapper configuration', (
      tester,
    ) async {
      late AppAbarMain builtChild;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              const widget = HomeMobileAppBar(
                showNowPlayingDetails: true,
                showMiniPlayer: true,
              );
              builtChild = widget.build(context) as AppAbarMain;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(builtChild.showNowPlayingDetails, isTrue);
      expect(builtChild.showNowPlayingTitle, isFalse);
    });

    testWidgets(
      'forwards query callback and enables title when mini player is hidden',
      (tester) async {
        void onQuery(String value) {}

        late AppAbarMain builtChild;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                final widget = HomeMobileAppBar(
                  query: onQuery,
                  showNowPlayingDetails: false,
                  showMiniPlayer: false,
                );
                builtChild = widget.build(context) as AppAbarMain;
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        expect(builtChild.query, same(onQuery));
        expect(builtChild.showNowPlayingDetails, isFalse);
        expect(builtChild.showNowPlayingTitle, isTrue);
      },
    );
  });
}

class _NoFavoriteStations extends RadioFavoritesController {
  @override
  List<RadioStation> build() => const [];
}

class _NoRadioPlaylists extends RadioPlaylistsController {
  @override
  List<RadioPlaylist> build() => const [];
}

class _NoYouTubeAccount extends YouTubeMusicAccountController {
  @override
  YouTubeMusicCookie? build() => null;
}

class _TestFavorites extends FavoritesController {
  @override
  List<FavoriteSong> build() => [
    FavoriteSong(
      videoId: 'first',
      title: 'My Heart',
      author: 'Wayne Marshall',
      thumbnailUrl: '',
      addedAt: DateTime(2026),
    ),
    FavoriteSong(
      videoId: 'second',
      title: 'Tu Juguete',
      author: 'Makano',
      thumbnailUrl: '',
      addedAt: DateTime(2026),
    ),
  ];
}

class _EmptySearchHistory extends SearchHistoryController {
  @override
  List<String> build() => const [];
}
