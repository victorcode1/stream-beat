import 'dart:async';
import 'dart:ui' show AppExitType;

import 'package:audio_service/audio_service.dart';
import 'package:flow_music/app/auto_close_timer.dart';
import 'package:flow_music/core/audio/background_audio_handler.dart';
import 'package:flow_music/features/settings/presentation/controllers/auto_close_controller.dart';
import 'package:flow_music/features/song/presentation/controllers/song_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:video_player/video_player.dart';

class AutoCloseScope extends ConsumerStatefulWidget {
  const AutoCloseScope({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AutoCloseScope> createState() => _AutoCloseScopeState();
}

class _AutoCloseScopeState extends ConsumerState<AutoCloseScope>
    with WidgetsBindingObserver {
  late final SongController _song;
  late final AutoCloseTimer _timer;
  late final StreamSubscription<PlaybackState> _audioSubscription;
  VideoPlayerController? _video;
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    _song = ref.read(songController);
    _timer = AutoCloseTimer(onTimeout: () => unawaited(_close()));
    ref.listenManual(
      autoCloseControllerProvider,
      (_, enabled) => _timer.setEnabled(enabled),
      fireImmediately: true,
    );
    _song.addListener(_updateVideo);
    _audioSubscription = flowAudioHandler.playbackState.listen(
      (_) => _updatePlayback(),
    );
    HardwareKeyboard.instance.addHandler(_onKeyEvent);
    WidgetsBinding.instance.addObserver(this);
    _updateVideo();
  }

  void _updateVideo() {
    final video = _song.videoPlayerController;
    if (!identical(_video, video)) {
      _video?.removeListener(_updatePlayback);
      _video = video;
      _video?.addListener(_updatePlayback);
    }
    _updatePlayback();
  }

  void _updatePlayback() {
    if (_closing) return;
    final audio = flowAudioHandler.playbackState.value;
    final video = _video?.value;

    if (_song.isLoading ||
        audio.processingState == AudioProcessingState.loading ||
        audio.processingState == AudioProcessingState.buffering ||
        (audio.playing &&
            audio.processingState == AudioProcessingState.ready) ||
        video?.isPlaying == true) {
      _timer.updatePlayback(AutoClosePlayback.active);
    } else if (audio.processingState == AudioProcessingState.ready ||
        (video != null && video.isInitialized && !video.isCompleted)) {
      _timer.updatePlayback(AutoClosePlayback.paused);
    } else {
      _timer.updatePlayback(AutoClosePlayback.idle);
    }
  }

  bool _onKeyEvent(KeyEvent event) {
    if (event is KeyDownEvent || event is KeyRepeatEvent) {
      _timer.recordInteraction();
    }
    return false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _updatePlayback();
      _timer.checkDeadline();
    }
  }

  Future<void> _close() async {
    if (_closing) return;
    _closing = true;
    try {
      // iOS no deja cerrar la app: basta con dejarla en pausa. Borrar la
      // cancion dejaba el reproductor en blanco y sin forma de seguir.
      if (autoCloseStopsPlaybackOnly) {
        await _pausePlayback();
        return;
      }
      await _song.clearSongPlayback();
      if (!mounted || !ref.read(autoCloseControllerProvider)) return;

      if (defaultTargetPlatform == TargetPlatform.android) {
        await SystemNavigator.pop();
      } else {
        await ServicesBinding.instance.exitApplication(AppExitType.cancelable);
      }
    } finally {
      _closing = false;
      if (mounted) _updatePlayback();
    }
  }

  Future<void> _pausePlayback() async {
    try {
      await flowAudioHandler.pause();
      await _video?.pause();
    } catch (error) {
      debugPrint('Auto-close could not pause playback: $error');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    HardwareKeyboard.instance.removeHandler(_onKeyEvent);
    _song.removeListener(_updateVideo);
    _video?.removeListener(_updatePlayback);
    unawaited(_audioSubscription.cancel());
    _timer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _timer.recordInteraction(),
      onPointerMove: (_) => _timer.recordInteraction(),
      onPointerSignal: (_) => _timer.recordInteraction(),
      onPointerPanZoomUpdate: (_) => _timer.recordInteraction(),
      child: widget.child,
    );
  }
}
