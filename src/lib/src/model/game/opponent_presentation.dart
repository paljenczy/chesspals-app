import 'dart:async';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/foundation.dart';
import '../bot/animal_sound.dart';
import '../bot/bot_reaction.dart';
import '../../service/reaction_audio.dart';

/// Reactions are from the opponent animal's perspective, not the player's.
enum OpponentReaction {
  surprised(BotReaction.scared, AnimalSound.surprise, 1),
  happy(BotReaction.happy, AnimalSound.happy, 1),
  check(BotReaction.scared, AnimalSound.surprise, 2),
  furious(BotReaction.furious, AnimalSound.furious, 3),
  lost(BotReaction.sad, AnimalSound.goodgame, 4),
  won(BotReaction.happy, AnimalSound.happy, 4),
  draw(BotReaction.happy, AnimalSound.encourage, 4);

  const OpponentReaction(this.emotion, this.sound, this.priority);
  final BotReaction emotion;
  final AnimalSound sound;
  final int priority;
  bool get isPositive => this == happy || this == won || this == draw;
}

enum OpponentResult { playerWon, opponentWon, draw, aborted }

/// One instance per game. Consumes confirmed history, never an optimistically
/// updated board snapshot. Replays, takebacks and divergent histories rebase
/// silently. Shorter non-replay packets are stale and ignored.
class OpponentPresentation extends ChangeNotifier {
  OpponentPresentation({
    required this.animalId,
    this.initialPosition = Chess.initial,
    ReactionAudio? audio,
  })  : _position = initialPosition,
        _audio = audio ?? AnimalReactionAudio(animalId: animalId);

  final String animalId;
  final Position initialPosition;
  Position _position;
  List<NormalMove> _history = [];
  OpponentReaction? _reaction;
  int _revision = 0;
  bool _finished = false;
  bool _disposed = false;
  final ReactionAudio _audio;
  Timer? _settleTimer;
  bool _active = true;
  bool _soundEnabled = false;
  double _volume = .35;

  OpponentReaction? get reaction => _reaction;
  int get revision => _revision;
  bool get active => _active;

  void setSoundPreferences({required bool enabled, required double volume}) {
    if (_disposed) return;
    final nextVolume =
        volume.isFinite ? volume.clamp(0.0, 1.0).toDouble() : 0.0;
    if (enabled == _soundEnabled && nextVolume == _volume) return;
    _soundEnabled = enabled;
    _volume = nextVolume;
    // Don't replay a reaction just because a preference changed.
    _audioTask(_audio.stop);
  }

  void setActive(bool active) {
    if (_disposed || active == _active) return;
    _active = active;
    if (!active) _clear();
    notifyListeners();
  }

  void _audioTask(Future<void> Function() task) {
    unawaited(Future<void>.sync(task).catchError((Object _) {
      // Optional playback must never affect legal-move input or stream handling.
    }));
  }

  void observe({
    required List<NormalMove> moves,
    required Side playerSide,
    OpponentResult? result,
    bool replay = false,
  }) {
    if (_disposed) return;
    if (replay) {
      _synchronize(moves, result);
      return;
    }
    if (_finished || moves.length < _history.length) return;
    for (var i = 0; i < _history.length; i++) {
      if (_history[i] != moves[i]) {
        _synchronize(moves, result);
        return;
      }
    }

    var position = _position;
    OpponentReaction? candidate;
    for (final move in moves.skip(_history.length)) {
      if (!position.isLegal(move)) {
        return; // malformed history never half-commits
      }
      final after = position.play(move);
      final detected =
          detectReaction(position, after, move, playerSide: playerSide);
      final next = switch (detected) {
        BotReaction.furious => OpponentReaction.furious,
        BotReaction.scared => OpponentReaction.check,
        BotReaction.sad => OpponentReaction.surprised,
        BotReaction.happy => OpponentReaction.happy,
        null => null,
      };
      if (next != null &&
          (candidate == null || next.priority >= candidate.priority)) {
        candidate = next;
      }
      position = after;
    }
    _position = position;
    _history = List.of(moves);
    final outcome = result ?? _outcome(position, playerSide);
    if (outcome != null) {
      _finished = true;
      candidate = switch (outcome) {
        OpponentResult.playerWon => OpponentReaction.lost,
        OpponentResult.opponentWon => OpponentReaction.won,
        OpponentResult.draw => OpponentReaction.draw,
        OpponentResult.aborted => null,
      };
      if (outcome == OpponentResult.aborted) _clear();
    }
    if (candidate != null) _present(candidate);
  }

  OpponentResult? _outcome(Position position, Side playerSide) {
    if (position.isCheckmate) {
      return position.turn == playerSide
          ? OpponentResult.opponentWon
          : OpponentResult.playerWon;
    }
    if (position.isStalemate || position.isInsufficientMaterial) {
      return OpponentResult.draw;
    }
    return null;
  }

  void _synchronize(List<NormalMove> moves, OpponentResult? result) {
    var position = initialPosition;
    for (final move in moves) {
      if (!position.isLegal(move)) return;
      position = position.play(move);
    }
    _position = position;
    _history = List.of(moves);
    _finished = result != null ||
        position.isCheckmate ||
        position.isStalemate ||
        position.isInsufficientMaterial;
    _clear();
  }

  void _present(OpponentReaction next) {
    if (!_active ||
        (_reaction != null && _reaction!.priority > next.priority)) {
      return;
    }
    _settleTimer?.cancel();
    _reaction = next;
    _revision++;
    if (_soundEnabled && _volume > 0) {
      _audioTask(() => _audio.play(next.sound, volume: _volume));
    }
    notifyListeners();
    _settleTimer = Timer(const Duration(milliseconds: 2200), () {
      if (_disposed) return;
      _reaction = null;
      notifyListeners();
    });
  }

  void _clear() {
    _settleTimer?.cancel();
    _audioTask(_audio.stop);
    if (_reaction == null) return;
    _reaction = null;
    notifyListeners();
  }

  void reset() {
    if (_disposed) return;
    _position = initialPosition;
    _history = [];
    _finished = false;
    _clear();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _settleTimer?.cancel();
    _audioTask(_audio.dispose);
    super.dispose();
  }
}
