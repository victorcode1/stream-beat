import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/features/youtube_account/data/extension/youtube_extension.dart';
import 'package:flow_music/features/youtube_account/data/youtube_extension_client.dart';
import 'package:flow_music/features/youtube_account/data/youtube_music_account_repository.dart';
import 'package:flow_music/features/youtube_account/presentation/controllers/youtube_music_account_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _extensionsAddress = 'chrome://extensions';
const _pollInterval = Duration(seconds: 1);

/// Inicio de sesion en la web, como en el telefono: la extension abre YouTube
/// Music, detecta la sesion y conecta la cuenta sola.
Future<void> showYouTubeExtensionLogin(BuildContext context) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const YouTubeExtensionLoginDialog(),
  );
}

enum _Step { missing, waiting, connecting, failed }

class YouTubeExtensionLoginDialog extends ConsumerStatefulWidget {
  const YouTubeExtensionLoginDialog({
    super.key,
    this.installed,
    this.call = callYouTubeExtension,
  });

  /// Sustituye la deteccion de la extension en las pruebas.
  final bool? installed;
  final YouTubeExtensionCall call;

  @override
  ConsumerState<YouTubeExtensionLoginDialog> createState() =>
      _YouTubeExtensionLoginDialogState();
}

class _YouTubeExtensionLoginDialogState
    extends ConsumerState<YouTubeExtensionLoginDialog> {
  _Step _step = _Step.connecting;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.installed ?? youtubeExtensionInstalled) {
      unawaited(_login());
    } else {
      _step = _Step.missing;
    }
  }

  /// Con [force] pide la cuenta aunque el navegador tenga una sesion.
  Future<void> _login({bool force = false}) async {
    String error;
    try {
      var reply = await widget.call('login', {'force': force});
      while (reply['status'] == 'pending') {
        if (!mounted) return;
        if (_step != _Step.waiting) setState(() => _step = _Step.waiting);
        await Future<void>.delayed(_pollInterval);
        if (!mounted) return;
        reply = await widget.call('loginStatus');
      }
      if (!mounted) return;
      if (reply['status'] == 'connected') {
        setState(() => _step = _Step.connecting);
        await ref
            .read(youtubeMusicAccountControllerProvider.notifier)
            .connectExtension();
        if (mounted) Navigator.of(context).pop();
        return;
      }
      error = reply['status'] == 'cancelled'
          ? LocaleKeys.yt_extension_cancelled
          : LocaleKeys.yt_account_load_error;
    } on YouTubeMusicSessionExpired {
      error = LocaleKeys.yt_extension_rejected;
    } catch (exception) {
      debugPrint('YouTube extension login failed: $exception');
      error = LocaleKeys.yt_account_load_error;
    }
    if (!mounted) return;
    setState(() {
      _step = _Step.failed;
      _error = error;
    });
  }

  void _retry() {
    final force = _error == LocaleKeys.yt_extension_rejected;
    setState(() => _step = _Step.connecting);
    unawaited(_login(force: force));
  }

  @override
  Widget build(BuildContext context) {
    final message = switch (_step) {
      _Step.missing => LocaleKeys.yt_extension_missing,
      _Step.waiting => LocaleKeys.yt_extension_waiting,
      _Step.connecting => LocaleKeys.yt_extension_connecting,
      _Step.failed => _error ?? LocaleKeys.yt_account_load_error,
    };
    final busy = _step == _Step.waiting || _step == _Step.connecting;

    return AlertDialog(
      scrollable: true,
      title: Text(LocaleKeys.yt_account_dialog_title.tr()),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message.tr()),
            if (_step == _Step.missing) const _InstallSteps(),
            if (busy) ...[
              const SizedBox(height: 20),
              const LinearProgressIndicator(minHeight: 2),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        if (_step == _Step.missing)
          FilledButton(
            onPressed: reloadPage,
            child: Text(LocaleKeys.yt_extension_reload.tr()),
          ),
        if (_step == _Step.failed)
          FilledButton(onPressed: _retry, child: Text(LocaleKeys.retry.tr())),
      ],
    );
  }
}

/// Pasos para instalar la extension. Chrome no deja que una pagina la instale
/// ni que abra `chrome://extensions`, por eso la direccion se copia.
class _InstallSteps extends StatelessWidget {
  const _InstallSteps();

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _InstallStep(
          number: 1,
          text: LocaleKeys.yt_extension_step_1.tr(),
          action: FilledButton.tonalIcon(
            onPressed: downloadYouTubeExtension,
            icon: const Icon(Icons.download_rounded),
            label: Text(LocaleKeys.yt_extension_download.tr()),
          ),
        ),
        _InstallStep(
          number: 2,
          text: LocaleKeys.yt_extension_step_2.tr(),
          action: TextButton.icon(
            onPressed: () => Clipboard.setData(
              const ClipboardData(text: _extensionsAddress),
            ),
            icon: const Icon(Icons.copy_rounded),
            label: Text(LocaleKeys.yt_extension_copy_address.tr()),
          ),
        ),
        _InstallStep(number: 3, text: LocaleKeys.yt_extension_step_3.tr()),
        _InstallStep(number: 4, text: LocaleKeys.yt_extension_step_4.tr()),
      ],
    );
  }
}

class _InstallStep extends StatelessWidget {
  const _InstallStep({required this.number, required this.text, this.action});

  final int number;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 24, child: Text('$number.')),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(text),
                if (action case final action?) ...[
                  const SizedBox(height: 8),
                  action,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
