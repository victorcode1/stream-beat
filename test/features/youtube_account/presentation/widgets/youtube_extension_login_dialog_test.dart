import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_cookie.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flow_music/features/youtube_account/presentation/widgets/youtube_extension_login_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _FakeAccount extends YouTubeMusicAccountController {
  int attempts = 0;
  bool rejectFirst = false;

  @override
  YouTubeMusicCookie? build() => null;

  @override
  Future<void> connectExtension() async {
    attempts++;
    if (rejectFirst && attempts == 1) throw const YouTubeMusicSessionExpired();
    state = YouTubeMusicCookie.extensionSession;
  }
}

void main() {
  late _FakeAccount account;
  late List<(String, Object?)> calls;

  setUp(() {
    account = _FakeAccount();
    calls = [];
  });

  Future<void> open(
    WidgetTester tester,
    List<String> statuses, {
    bool installed = true,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          youtubeMusicAccountControllerProvider.overrideWith(() => account),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => YouTubeExtensionLoginDialog(
                  installed: installed,
                  call: (type, [payload = const {}]) async {
                    calls.add((type, payload['force']));
                    return {'status': statuses.removeAt(0)};
                  },
                ),
              ),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  final dialog = find.byType(YouTubeExtensionLoginDialog);

  testWidgets('espera el inicio de sesion y conecta sola', (tester) async {
    await open(tester, ['pending', 'pending', 'connected']);
    expect(find.text(LocaleKeys.yt_extension_waiting), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    expect(account.attempts, 0);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(account.attempts, 1);
    expect(dialog, findsNothing);
  });

  testWidgets('cerrar la pestaña permite reintentar', (tester) async {
    await open(tester, ['pending', 'cancelled', 'connected']);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text(LocaleKeys.yt_extension_cancelled), findsOneWidget);

    await tester.tap(find.text(LocaleKeys.retry));
    await tester.pumpAndSettle();
    expect(calls.last, ('login', false));
    expect(dialog, findsNothing);
  });

  testWidgets('una sesion rechazada vuelve a pedir la cuenta', (tester) async {
    account.rejectFirst = true;
    await open(tester, ['connected', 'connected']);
    expect(find.text(LocaleKeys.yt_extension_rejected), findsOneWidget);

    await tester.tap(find.text(LocaleKeys.retry));
    await tester.pumpAndSettle();
    expect(calls.last, ('login', true));
    expect(account.attempts, 2);
    expect(dialog, findsNothing);
  });

  testWidgets('sin extension explica como conectar', (tester) async {
    await open(tester, [], installed: false);
    expect(find.text(LocaleKeys.yt_extension_missing), findsOneWidget);
    expect(find.text(LocaleKeys.yt_extension_download), findsOneWidget);
    expect(find.text(LocaleKeys.yt_extension_step_4), findsOneWidget);
    expect(find.text(LocaleKeys.yt_extension_reload), findsOneWidget);
    expect(calls, isEmpty);
  });
}
