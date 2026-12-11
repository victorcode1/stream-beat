import 'package:easy_localization/easy_localization.dart';
import 'package:flow_music/core/utils/locale_keys.g.dart';
import 'package:flow_music/shared/voice_search/voice_particle_orb.dart';
import 'package:flow_music/shared/voice_search/voice_search_controller.dart';
import 'package:flutter/material.dart';

/// Pantalla completa de la busqueda por voz: una esfera de particulas que
/// vibra con la voz, lo que se va entendiendo y los botones para cancelar o
/// buscar ya.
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
    final animate = !MediaQuery.disableAnimationsOf(context);

    return Material(
      type: MaterialType.transparency,
      child: Stack(
        fit: StackFit.expand,
        children: [
          GestureDetector(
            onTap: widget.onCancel,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.15),
                  radius: 1.1,
                  colors: [
                    Color.lerp(colors.surface, colors.primary, 0.08)!,
                    colors.surface.withValues(alpha: 0.96),
                  ],
                ),
              ),
            ),
          ),
          Column(
            children: [
              const Spacer(),
              Expanded(
                flex: 6,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: VoiceParticleOrb(
                        controller: controller,
                        animate: animate,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: ListenableBuilder(
                  listenable: controller,
                  builder: (context, _) => _Caption(controller: controller),
                ),
              ),
              const Spacer(flex: 2),
              ListenableBuilder(
                listenable: controller,
                builder: (context, _) => _Actions(
                  listening: controller.phase == VoiceSearchPhase.listening,
                  onCancel: widget.onCancel,
                  onSearch: controller.finish,
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ],
      ),
    );
  }
}

/// Estado de la escucha y, debajo, lo que se va entendiendo.
class _Caption extends StatelessWidget {
  const _Caption({required this.controller});

  final VoiceSearchController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final message = switch (controller.phase) {
      VoiceSearchPhase.preparing => LocaleKeys.voice_search_preparing,
      VoiceSearchPhase.listening => LocaleKeys.voice_search_listening,
      VoiceSearchPhase.finishing => LocaleKeys.voice_search_finishing,
      VoiceSearchPhase.done => LocaleKeys.voice_search_no_speech,
      VoiceSearchPhase.unavailable => LocaleKeys.voice_search_unavailable,
    };
    final transcript = controller.transcript;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            message.tr(),
            textAlign: TextAlign.center,
            style: theme.textTheme.labelLarge?.copyWith(
              color: controller.phase == VoiceSearchPhase.unavailable
                  ? colors.error
                  : colors.primary,
              letterSpacing: 1.2,
            ),
          ),
        ),
        const SizedBox(height: 14),
        AnimatedSize(
          duration: const Duration(milliseconds: 180),
          alignment: Alignment.topCenter,
          child: transcript.isEmpty
              ? const SizedBox(width: double.infinity)
              : Text(
                  transcript,
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    height: 1.25,
                  ),
                ),
        ),
      ],
    );
  }
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.listening,
    required this.onCancel,
    required this.onSearch,
  });

  final bool listening;
  final VoidCallback onCancel;
  final VoidCallback onSearch;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 16,
      runSpacing: 12,
      children: [
        OutlinedButton.icon(
          onPressed: onCancel,
          icon: const Icon(Icons.close_rounded),
          label: Text(LocaleKeys.cancel.tr()),
          style: OutlinedButton.styleFrom(
            foregroundColor: colors.onSurface,
            side: BorderSide(color: colors.outlineVariant),
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
            shape: const StadiumBorder(),
          ),
        ),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 200),
          child: listening
              ? FilledButton.icon(
                  key: const ValueKey('search'),
                  onPressed: onSearch,
                  icon: const Icon(Icons.search_rounded),
                  label: Text(LocaleKeys.search.tr()),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 26,
                      vertical: 14,
                    ),
                    shape: const StadiumBorder(),
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('idle')),
        ),
      ],
    );
  }
}
