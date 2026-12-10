import 'dart:convert';

import 'package:flow_music/core/audio/now_playing_provider.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/favorites/data/favorite_song.dart';
import 'package:flow_music/features/favorites/presentation/controllers/favorites_controller.dart';
import 'package:flow_music/features/favorites/presentation/controllers/favorites_page_controller.dart';
import 'package:flow_music/features/favorites/presentation/widgets/favorite_songs_tab.dart';
import 'package:flow_music/features/youtube_account/data/youtube_library_store.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_cookie.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('swipe asks for confirmation before removing a local favorite', (
    tester,
  ) async {
    await _showFavorites(tester);

    await _swipeSong(tester);
    await tester.tap(find.text(LocaleKeys.cancel));
    await tester.pumpAndSettle();
    expect(find.text('My Heart'), findsOneWidget);

    await _swipeSong(tester);
    await _confirm(tester);
    expect(find.text('My Heart'), findsNothing);
  });

  testWidgets('confirmed removal clears the YouTube like and local favorite', (
    tester,
  ) async {
    final requests = <http.Request>[];
    final repository = _repository((request) async {
      requests.add(request);
      return http.Response('{}', 200);
    });
    await _showFavorites(tester, repository: repository);

    await _swipeSong(tester);
    expect(requests, isEmpty);
    await _confirm(tester);

    final request = requests.single;
    expect(request.url.path, '/youtubei/v1/like/removelike');
    expect(jsonDecode(request.body)['target'], {'videoId': 'favorite-id'});
    expect(find.text('My Heart'), findsNothing);
  });

  testWidgets('keeps the favorite when removing the YouTube like fails', (
    tester,
  ) async {
    final repository = _repository((_) async => http.Response('{}', 500));
    await _showFavorites(tester, repository: repository);

    await _swipeSong(tester);
    await _confirm(tester);

    expect(find.text('My Heart'), findsOneWidget);
    expect(
      find.text(LocaleKeys.remove_synced_favorite_song_failed),
      findsOneWidget,
    );
  });
}

YouTubeMusicAccountRepository _repository(
  Future<http.Response> Function(http.Request) handler,
) => YouTubeMusicAccountRepository(
  YouTubeMusicCookie.tryParse('SAPISID=fake; SID=fake')!,
  client: MockClient(handler),
);

Future<void> _showFavorites(
  WidgetTester tester, {
  YouTubeMusicAccountRepository? repository,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        favoritesControllerProvider.overrideWith(_TestFavorites.new),
        nowPlayingIdProvider.overrideWith((_) => Stream.value(null)),
        nowPlayingIsPlayingProvider.overrideWith((_) => Stream.value(false)),
        youtubeMusicAccountRepositoryProvider.overrideWithValue(repository),
        youtubeLibraryProvider.overrideWith(_TestYouTubeLibrary.new),
      ],
      child: const MaterialApp(
        home: Scaffold(
          body: FavoriteSongsTab(pageController: FavoritesPageController()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _swipeSong(WidgetTester tester) async {
  await tester.fling(find.byType(Dismissible), const Offset(-500, 0), 1000);
  await tester.pumpAndSettle();
  expect(find.byType(AlertDialog), findsOneWidget);
}

Future<void> _confirm(WidgetTester tester) async {
  await tester.tap(
    find.widgetWithText(FilledButton, LocaleKeys.remove_from_favorites),
  );
  await tester.pumpAndSettle();
}

class _TestFavorites extends FavoritesController {
  @override
  List<FavoriteSong> build() => [
    FavoriteSong(
      videoId: 'favorite-id',
      title: 'My Heart',
      author: 'Wayne Marshall',
      thumbnailUrl: '',
      addedAt: DateTime(2026),
    ),
  ];

  @override
  Future<void> remove(String videoId) async {
    state = state.where((song) => song.videoId != videoId).toList();
  }
}

class _TestYouTubeLibrary extends YouTubeLibraryController {
  @override
  List<SavedYouTubePlaylist> build() => const [];
}
