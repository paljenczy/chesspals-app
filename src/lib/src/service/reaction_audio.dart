import 'dart:async';

import 'package:audioplayers/audioplayers.dart';

import '../model/bot/animal_sound.dart';

/// Game-scoped reaction audio. The presentation layer decides when to mute.
abstract interface class ReactionAudio {
  Future<void> play(AnimalSound sound, {required double volume});
  Future<void> stop();
  Future<void> dispose();
}

/// One owned player for short, synthetic animal cues; never music or idle loops.
///
/// Only one request may prepare/play at a time, with one replaceable pending
/// request. Stop bypasses preparation so mute/background/reset silence promptly.
/// The injected player, if supplied, is also owned and disposed by this service.
class AnimalReactionAudio implements ReactionAudio {
  AnimalReactionAudio({required this.animalId, AudioPlayer? player})
      : _player = player;

  // Late reaction cues are no longer useful. Also bounds public teardown waits.
  static const _operationTimeout = Duration(seconds: 3);

  final String animalId;
  AudioPlayer? _player;
  final _sources = <AnimalSound, AssetSource>{};
  AnimalSound? _loadedSound;
  bool _configured = false;
  bool _disposed = false;
  _PlayRequest? _current;
  _PlayRequest? _pending;
  Future<void>? _draining;
  Future<bool>? _stopping;
  Future<void>? _disposal;

  /// Completes when started, superseded, canceled, failed, or expired; not when
  /// the clip finishes. Non-finite volume fails closed to silence.
  @override
  Future<void> play(AnimalSound sound, {required double volume}) {
    if (_disposed) return Future<void>.value();
    _current?.complete();
    final request = _PlayRequest(
      sound,
      volume.isFinite ? volume.clamp(0.0, 1.0) : 0.0,
    );
    _current = _pending = request;
    // Interrupt an old clip even when its resume/prepare future is still pending.
    if (_player != null) unawaited(_silence());
    _startDrain();
    return request.done.future.timeout(_operationTimeout, onTimeout: () {
      if (_isCurrent(request)) unawaited(stop());
    });
  }

  // Request identity acts as a generation token across every async boundary.
  bool _isCurrent(_PlayRequest request) =>
      !_disposed && identical(_current, request);

  void _startDrain() {
    if (_draining != null) return;
    _draining = _drain().whenComplete(() {
      _draining = null;
      if (!_disposed && _pending != null) _startDrain();
    });
  }

  Future<void> _drain() async {
    while (!_disposed && _pending != null) {
      final request = _pending!;
      _pending = null;
      try {
        await _prepareAndPlay(request);
      } catch (_) {
        // A missing asset/plugin failure must not fail gameplay or poison the
        // next cue. Do not trust the cached source after a partial failure.
        _loadedSound = null;
        await _silence();
      } finally {
        request.complete();
      }
    }
  }

  Future<void> _prepareAndPlay(_PlayRequest request) async {
    if (!_isCurrent(request)) return;
    final player = _player ??= AudioPlayer();
    if (!await _silence() || !_isCurrent(request)) return;

    if (!_configured) {
      await player.setReleaseMode(ReleaseMode.stop);
      _configured = true;
      if (!_isCurrent(request)) return;
    }

    if (_loadedSound != request.sound) {
      _loadedSound = null;
      final source = _sources.putIfAbsent(
        request.sound,
        () => AssetSource(
          'animal_reactions/${animalId}_${request.sound.name}.wav',
        ),
      );
      // Never use player.play(source): it can resume internally after a canceled
      // load. Keep preparation separate and check the token before resuming.
      await player.setSource(source);
      _loadedSound = request.sound;
      if (!_isCurrent(request)) return;
    }

    await player.setVolume(request.volume);
    if (!_isCurrent(request)) return;
    await player.resume();
    if (!_isCurrent(request)) {
      // A native resume already in flight can finish after the interrupting
      // stop. Wait for that stop, then silence again before draining another cue.
      await _stopping;
      await _silence();
    }
  }

  // Keep the *real* plugin future as a barrier. Timing it out here would let a
  // newer preparation race a still-running native operation on the same player.
  Future<bool> _silence() {
    final player = _player;
    if (player == null) return Future<bool>.value(true);
    return _stopping ??= _tryStop(player).whenComplete(() => _stopping = null);
  }

  Future<bool> _tryStop(AudioPlayer player) async {
    try {
      await player.stop();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _cancel() {
    _current?.complete();
    _current = _pending = null;
  }

  @override
  Future<void> stop() {
    if (_disposed) return Future<void>.value();
    _cancel();
    return _silence()
        .then<void>((_) {})
        .timeout(_operationTimeout, onTimeout: () {});
  }

  /// Idempotent and bounded, even if the platform never finishes loading.
  ///
  /// AudioPlayer cannot cancel setSource. If the bound expires, physical cleanup
  /// stays attached to the real in-flight futures; disposing the player earlier
  /// would allow their internal continuations to use an already disposed player.
  /// No new work or canceled resume is allowed while cleanup is deferred.
  @override
  Future<void> dispose() {
    if (_disposal != null) return _disposal!;
    _disposed = true;
    _cancel();
    final stopping = _silence();
    _disposal = _tearDown(stopping, _draining)
        .timeout(_operationTimeout, onTimeout: () {});
    return _disposal!;
  }

  Future<void> _tearDown(Future<bool> stopping, Future<void>? draining) async {
    await stopping;
    await draining;
    final player = _player;
    _player = null;
    _sources.clear();
    try {
      await player?.dispose();
    } catch (_) {
      // Best-effort teardown; callers can safely fire and forget it.
    }
  }
}

class _PlayRequest {
  _PlayRequest(this.sound, this.volume);

  final AnimalSound sound;
  final double volume;
  final done = Completer<void>();

  void complete() {
    if (!done.isCompleted) done.complete();
  }
}
