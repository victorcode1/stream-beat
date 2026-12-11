import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/shared/voice_search/voice_search_controller.dart';
import 'package:flow_music/shared/voice_search/voice_search_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class VoiceSearchButton extends StatefulWidget {
  const VoiceSearchButton({super.key, required this.onResult});

  static bool get isSupported =>
      !kIsWeb &&
      switch (defaultTargetPlatform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.macOS => true,
        _ => false,
      };

  final ValueChanged<String> onResult;

  @override
  State<VoiceSearchButton> createState() => _VoiceSearchButtonState();
}

class _VoiceSearchButtonState extends State<VoiceSearchButton> {
  final _overlay = OverlayPortalController();
  VoiceSearchController? _controller;
  LocalHistoryEntry? _history;
  bool _closing = false;

  void _open() {
    if (_controller != null) return;
    final controller = VoiceSearchController();
    _controller = controller;

    final route = ModalRoute.of(context);
    if (route != null) {
      final history = LocalHistoryEntry(
        impliesAppBarDismissal: false,
        onRemove: _dismiss,
      );
      _history = history;
      route.addLocalHistoryEntry(history);
    }

    FocusManager.instance.primaryFocus?.unfocus();
    // Pushing a dialog route cancels active pointers in Navigator. Keep the
    // overlay on the search route so a held mic button still receives release.
    _overlay.show();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_closing && identical(_controller, controller)) {
        unawaited(controller.start());
      }
    });
  }

  void _dismiss([String? transcript]) {
    if (_closing || _controller == null) return;
    _overlay.hide();
    unawaited(_close(transcript));
  }

  Future<void> _close([String? transcript]) async {
    final controller = _controller;
    if (_closing || controller == null) return;
    _closing = true;
    _history?.remove();
    _history = null;
    await controller.close();
    controller.dispose();
    _controller = null;
    _closing = false;
    if (mounted &&
        transcript != null &&
        ModalRoute.of(context)?.isCurrent != false) {
      widget.onResult(transcript);
    }
  }

  @override
  void dispose() {
    unawaited(_close());
    super.dispose();
  }

  Widget _buildOverlay(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        ModalBarrier(
          color: Colors.black54,
          onDismiss: _dismiss,
          semanticsLabel: MaterialLocalizations.of(
            context,
          ).modalBarrierDismissLabel,
        ),
        SafeArea(
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): _dismiss,
            },
            child: FocusScope(
              autofocus: true,
              child: VoiceSearchDialog(
                controller: _controller!,
                onCancel: _dismiss,
                onResult: _dismiss,
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!VoiceSearchButton.isSupported) return const SizedBox.shrink();

    return OverlayPortal(
      controller: _overlay,
      overlayChildBuilder: _buildOverlay,
      child: GestureDetector(
        onLongPressStart: (_) {
          unawaited(HapticFeedback.selectionClick());
          _open();
        },
        onLongPressEnd: (_) => _controller?.finish(),
        child: Tooltip(
          message: LocaleKeys.voice_search.tr(),
          triggerMode: TooltipTriggerMode.manual,
          child: IconButton(
            icon: const Icon(Icons.mic_none_rounded, size: 20),
            onPressed: _open,
          ),
        ),
      ),
    );
  }
}
