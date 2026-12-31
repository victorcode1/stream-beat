import 'dart:async';

import 'package:audioplayers_platform_interface/audioplayers_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

/// Implementacion de audioplayers sobre libmpv.
class LibmpvAudioplayers extends AudioplayersPlatformInterface {
  final _players = <String, _LibmpvPlayer>{};

  _LibmpvPlayer _player(String playerId) {
    final player = _players[playerId];
    if (player != null) return player;
    throw PlatformException(
      code: 'WindowsAudioError',
      message: 'El reproductor $playerId no existe.',
    );
  }

  @override
  Future<void> create(String playerId) async {
    _players[playerId] ??= _LibmpvPlayer();
  }

  @override
  Future<void> dispose(String playerId) async {
    await _players.remove(playerId)?.dispose();
  }

  @override
  Stream<AudioEvent> getEventStream(String playerId) =>
      _player(playerId).events.stream;

  @override
  Future<void> setSourceUrl(
    String playerId,
    String url, {
    bool? isLocal,
    String? mimeType,
  }) => _player(playerId).open(url);

  @override
  Future<void> setSourceBytes(
    String playerId,
    Uint8List bytes, {
    String? mimeType,
  }) => throw UnsupportedError('setSourceBytes');

  @override
  Future<void> resume(String playerId) => _player(playerId).resume();

  @override
  Future<void> pause(String playerId) => _player(playerId).engine.pause();

  @override
  Future<void> stop(String playerId) => _player(playerId).stop();

  @override
  Future<void> release(String playerId) => _player(playerId).stop();

  @override
  Future<void> seek(String playerId, Duration position) =>
      _player(playerId).seek(position);

  @override
  Future<void> setVolume(String playerId, double volume) =>
      _player(playerId).engine.setVolume(volume * 100);

  @override
  Future<void> setPlaybackRate(String playerId, double playbackRate) =>
      _player(playerId).engine.setRate(playbackRate);

  @override
  Future<void> setReleaseMode(String playerId, ReleaseMode releaseMode) =>
      _player(playerId).engine.setPlaylistMode(
        releaseMode == ReleaseMode.loop
            ? PlaylistMode.single
            : PlaylistMode.none,
      );

  @override
  Future<int?> getDuration(String playerId) async {
    final duration = _player(playerId).engine.state.duration;
    return duration > Duration.zero ? duration.inMilliseconds : null;
  }

  @override
  Future<int?> getCurrentPosition(String playerId) async =>
      _player(playerId).engine.state.position.inMilliseconds;

  // Windows no usa estos ajustes.
  @override
  Future<void> setBalance(String playerId, double balance) async {}

  @override
  Future<void> setAudioContext(String playerId, AudioContext context) async {}

  @override
  Future<void> setPlayerMode(String playerId, PlayerMode playerMode) async {}

  @override
  Future<void> emitLog(String playerId, String message) async => _player(
    playerId,
  ).events.add(AudioEvent(eventType: AudioEventType.log, logMessage: message));

  @override
  Future<void> emitError(String playerId, String code, String message) async =>
      _player(
        playerId,
      ).events.addError(PlatformException(code: code, message: message));
}

enum _SourceState { empty, loading, ready }

class _LibmpvPlayer {
  _LibmpvPlayer() {
    final stream = engine.stream;
    _subscriptions = [
      stream.audioParams.listen(_onAudioParams),
      stream.duration.listen(_onDuration),
      stream.completed.listen(_onCompleted),
      stream.error.listen(_onError),
    ];
  }

  final engine = Player(
    configuration: const PlayerConfiguration(title: 'StreamBeat Radio'),
  );
  final events = StreamController<AudioEvent>.broadcast();
  late final List<StreamSubscription<Object?>> _subscriptions;
  _SourceState _source = _SourceState.empty;
  String? _url;

  Future<void> open(String url, {bool play = false}) async {
    _url = url;
    _source = _SourceState.empty;
    await engine.stop();
    _source = _SourceState.loading;
    await engine.open(Media(url), play: play);
  }

  /// Despues de [stop] vuelve a abrir la fuente, como en las demas plataformas:
  /// una emisora sigue en directo y no desde donde se detuvo.
  Future<void> resume() async {
    final url = _url;
    if (_source == _SourceState.empty && url != null) {
      return open(url, play: true);
    }
    await engine.play();
  }

  Future<void> stop() async {
    _source = _SourceState.empty;
    await engine.stop();
  }

  Future<void> seek(Duration position) async {
    await engine.seek(position);
    events.add(const AudioEvent(eventType: AudioEventType.seekComplete));
  }

  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await engine.dispose();
    await events.close();
  }

  /// libmpv conoce el formato del sonido cuando ya abrio y decodifico la
  /// fuente.
  void _onAudioParams(AudioParams params) {
    if (_source != _SourceState.loading || params.sampleRate == null) return;
    _source = _SourceState.ready;
    events.add(
      const AudioEvent(eventType: AudioEventType.prepared, isPrepared: true),
    );
  }

  void _onDuration(Duration duration) {
    if (duration <= Duration.zero) return;
    events.add(
      AudioEvent(eventType: AudioEventType.duration, duration: duration),
    );
  }

  /// Una emisora no tiene duracion: si termina es que se corto la conexion.
  void _onCompleted(bool completed) {
    if (!completed || _source != _SourceState.ready) return;
    if (engine.state.duration > Duration.zero) {
      events.add(const AudioEvent(eventType: AudioEventType.complete));
    } else {
      _fail('Se corto la conexion con la emisora.');
    }
  }

  /// Con la fuente ya sonando, libmpv se recupera solo de los errores.
  void _onError(String message) {
    if (_source == _SourceState.loading) _fail(message);
  }

  void _fail(String message) {
    _source = _SourceState.empty;
    events.addError(
      PlatformException(code: 'WindowsAudioError', message: message),
    );
  }
}
