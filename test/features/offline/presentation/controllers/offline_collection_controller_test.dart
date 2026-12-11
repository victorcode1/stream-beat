import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/offline/presentation/controllers/offline_collection_controller.dart';
import 'package:flow_music/features/offline/presentation/widgets/offline_collection_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  setUpAll(() {
    EasyLocalization.logger.enableBuildModes = [];
  });

  group('OfflineCollectionController', () {
    test('downloads only unsaved songs and notifies when done', () async {
      final downloaded = <String>[];
      final messages = <String>[];

      final container = ProviderContainer(
        overrides: [
          offlineVideoIdsProvider.overrideWith((_) async => {'v1'}),
          offlineCopyDownloaderProvider.overrideWithValue((videoId) async {
            downloaded.add(videoId);
          }),
          offlineCollectionNotifierProvider.overrideWithValue(messages.add),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(offlineCollectionControllerProvider.notifier)
          .download('favorites', ['v1', 'v2', 'v3', 'v2']);

      expect(downloaded, ['v2', 'v3']);
      expect(container.read(offlineCollectionControllerProvider), isEmpty);
      expect(messages, [
        LocaleKeys.offline_collection_started.tr(args: ['2']),
        LocaleKeys.offline_collection_done.tr(args: ['2']),
      ]);
    });

    test('notifies immediately when all songs are already offline', () async {
      final messages = <String>[];
      var downloaderCalled = false;

      final container = ProviderContainer(
        overrides: [
          offlineVideoIdsProvider.overrideWith((_) async => {'v1', 'v2'}),
          offlineCopyDownloaderProvider.overrideWithValue((_) async {
            downloaderCalled = true;
          }),
          offlineCollectionNotifierProvider.overrideWithValue(messages.add),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(offlineCollectionControllerProvider.notifier)
          .download('favorites', ['v1', 'v2']);

      expect(downloaderCalled, isFalse);
      expect(messages, [LocaleKeys.offline_collection_already.tr()]);
    });

    test('stops after current song when cancelled', () async {
      final firstCompleter = Completer<void>();
      final downloaded = <String>[];
      final messages = <String>[];

      final container = ProviderContainer(
        overrides: [
          offlineVideoIdsProvider.overrideWith((_) async => <String>{}),
          offlineCopyDownloaderProvider.overrideWithValue((videoId) async {
            downloaded.add(videoId);
            if (videoId == 'v1') {
              await firstCompleter.future;
            }
          }),
          offlineCollectionNotifierProvider.overrideWithValue(messages.add),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(
        offlineCollectionControllerProvider.notifier,
      );
      final future = notifier.download('yt:1', ['v1', 'v2']);

      await Future<void>.delayed(Duration.zero);
      expect(notifier.isRunning('yt:1'), isTrue);
      notifier.cancel('yt:1');
      firstCompleter.complete();
      await future;

      expect(downloaded, ['v1']);
      expect(messages.last, LocaleKeys.offline_collection_cancelled.tr());
    });

    test('reports failed count when a song throws', () async {
      final messages = <String>[];

      final container = ProviderContainer(
        overrides: [
          offlineVideoIdsProvider.overrideWith((_) async => <String>{}),
          offlineCopyDownloaderProvider.overrideWithValue((videoId) async {
            if (videoId == 'v2') throw Exception('network error');
          }),
          offlineCollectionNotifierProvider.overrideWithValue(messages.add),
        ],
      );
      addTearDown(container.dispose);

      await container
          .read(offlineCollectionControllerProvider.notifier)
          .download('yt:2', ['v1', 'v2']);

      expect(
        messages.last,
        LocaleKeys.offline_collection_failed.tr(args: ['1']),
      );
    });
  });

  group('OfflineCollectionButton', () {
    testWidgets('shows ready icon when all songs are saved', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlineVideoIdsProvider.overrideWith((_) async => {'v1', 'v2'}),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: OfflineCollectionButton(
                collectionId: 'favorites',
                videoIds: ['v1', 'v2'],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('offline-collection-ready')), findsOneWidget);
      expect(
        find.byKey(const Key('offline-collection-download')),
        findsNothing,
      );
    });

    testWidgets('shows download icon when songs are missing', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            offlineVideoIdsProvider.overrideWith((_) async => {'v1'}),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: OfflineCollectionButton(
                collectionId: 'favorites',
                videoIds: ['v1', 'v2'],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('offline-collection-download')),
        findsOneWidget,
      );
    });
  });
}
