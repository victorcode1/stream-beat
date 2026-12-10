import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/shared/voice_search/voice_search_controller.dart';
import 'package:flutter/material.dart';

class VoiceSearchDialog extends StatefulWidget {
  const VoiceSearchDialog({
    super.key,
    required this.controller,
    required this.onCancel,
    required this.onResult,
  });

  final VoiceSearchController controller;
  final VoidCallback onCancel;
  final ValueChanged<String> onResult;

  @override
  State<VoiceSearchDialog> createState() => _VoiceSearchDialogState();
}

class _VoiceSearchDialogState extends State<VoiceSearchDialog> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_submitWhenReady);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_submitWhenReady);
    super.dispose();
  }

  void _submitWhenReady() {
    final controller = widget.controller;
    if (controller.phase == VoiceSearchPhase.done &&
        controller.transcript.isNotEmpty) {
      widget.onResult(controller.transcript);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Dialog(
      alignment: Alignment.bottomCenter,
      constraints: const BoxConstraints(maxWidth: 420),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 12),
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) {
            final message = switch (controller.phase) {
              VoiceSearchPhase.preparing => LocaleKeys.voice_search_preparing,
              VoiceSearchPhase.listening => LocaleKeys.voice_search_listening,
              VoiceSearchPhase.finishing => LocaleKeys.voice_search_finishing,
              VoiceSearchPhase.done => LocaleKeys.voice_search_no_speech,
              VoiceSearchPhase.unavailable =>
                LocaleKeys.voice_search_unavailable,
            };
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 92,
                  child: Center(
                    child: AnimatedScale(
                      duration: const Duration(milliseconds: 100),
                      scale: 1 + controller.intensity * 0.32,
                      child: CircleAvatar(
                        radius: 32,
                        backgroundColor: colors.primaryContainer,
                        foregroundColor: colors.onPrimaryContainer,
                        child: const Icon(Icons.mic_rounded, size: 30),
                      ),
                    ),
                  ),
                ),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    message.tr(),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (controller.transcript.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      controller.transcript,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const SizedBox(height: 12),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  children: [
                    TextButton(
                      onPressed: widget.onCancel,
                      child: Text(LocaleKeys.cancel.tr()),
                    ),
                    if (controller.phase == VoiceSearchPhase.listening)
                      FilledButton(
                        onPressed: controller.finish,
                        child: Text(LocaleKeys.search.tr()),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
