// THROWAWAY POC: existing gameplay layout and artwork; ONLY the opponent
// animal's presentation changes. Controls outside the phone are review tools.
import 'dart:async';
import 'package:audioplayers/audioplayers.dart';
import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../model/bot/bot_character.dart';
import '../../model/game/bot_game_controller.dart' show toValidMoves;
import '../../model/game/material_diff.dart';
import '../game/material_diff_display.dart';
import 'animation_prototype_baseline.dart';
import 'animation_prototype_art.dart';
import 'animation_prototype_motion.dart'
    if (dart.library.js_interop) 'animation_prototype_motion_web.dart';

class AnimalGameplayPrototype extends StatefulWidget {
  const AnimalGameplayPrototype({super.key, required this.initialCharacter});
  final String initialCharacter;
  @override
  State<AnimalGameplayPrototype> createState() =>
      _AnimalGameplayPrototypeState();
}

class _AnimalGameplayPrototypeState extends State<AnimalGameplayPrototype> {
  late BotCharacter _animal;
  final _baseline = GlobalKey<BotCharacterAvatarState>();
  final _baselineDetail = GlobalKey<BotCharacterAvatarState>();
  final _audio = AudioPlayer();
  final _platformMotion = PrototypeMotionPreference();
  Position _position = Chess.initial;
  NormalMove? _lastMove;
  Timer? _replyTimer, _reactionTimer, _sceneTimer;
  bool _enhanced = true,
      _sound = false,
      _reduceMotion = false,
      _thinking = false;
  bool _scene = false, _staging = false, _ended = false;
  double _volume = .35, _intensity = 1;
  int _eventId = 0, _generation = 0;
  String _event = 'idle', _mood = 'neutral';
  String _description = 'Make a move, or preview a reaction below.';
  String? _audioError;
  final _moves = <String>[];

  bool get _systemReducedMotion =>
      _platformMotion.value || MediaQuery.disableAnimationsOf(context);
  bool get _motion => !_reduceMotion && !_systemReducedMotion;
  bool get _gameOver =>
      _ended ||
      _position.isCheckmate ||
      _position.isStalemate ||
      _position.isInsufficientMaterial ||
      _position.halfmoves >= 100;
  @override
  void initState() {
    super.initState();
    _animal = _findAnimal(widget.initialCharacter);
    _platformMotion.addListener(_motionChanged);
  }

  void _motionChanged() {
    if (mounted) setState(() {});
  }

  BotCharacter _findAnimal(String id) => BotCharacter.values
      .firstWhere((a) => a.id == id, orElse: () => BotCharacter.bee);
  @override
  void didUpdateWidget(covariant AnimalGameplayPrototype old) {
    super.didUpdateWidget(old);
    if (old.initialCharacter != widget.initialCharacter) {
      _animal = _findAnimal(widget.initialCharacter);
      _reactionTimer?.cancel();
      _mood = 'neutral';
      _event = 'idle';
      _eventId++;
      unawaited(_audio.stop());
    }
  }

  @override
  void dispose() {
    _cancel();
    _platformMotion.removeListener(_motionChanged);
    _platformMotion.dispose();
    unawaited(_audio.dispose());
    super.dispose();
  }

  void _cancel() {
    _generation++;
    _replyTimer?.cancel();
    _reactionTimer?.cancel();
    _sceneTimer?.cancel();
  }

  void _reset() {
    _cancel();
    unawaited(_audio.stop());
    setState(() {
      _position = Chess.initial;
      _lastMove = null;
      _moves.clear();
      _thinking = false;
      _scene = false;
      _staging = false;
      _ended = false;
      _event = 'idle';
      _mood = 'neutral';
      _eventId++;
      _description =
          'Fresh local game. You play White; no account or network opponent.';
    });
    _log();
  }

  Future<void> _playSound(String cue, BotReaction? baseline) async {
    if (!_sound) return;
    final path = _enhanced
        ? 'animal_reactions/${_animal.id}_$cue.wav'
        : baseline == null
            ? null
            : 'sounds/reaction_${baseline.name}.wav';
    if (path == null) return;
    try {
      await _audio.play(AssetSource(path), volume: _volume);
      if (!mounted || !_sound) await _audio.stop();
    } catch (_) {
      if (mounted) {
        setState(() =>
            _audioError = 'Audio unavailable; visual reactions still work.');
      }
    }
  }

  void _react(String event) {
    _reactionTimer?.cancel();
    final (mood, description, cue, baseline) = switch (event) {
      'playerCapture' => (
          'surprised',
          'You captured a piece: a quick double-take, then recovery.',
          'surprise',
          BotReaction.sad
        ),
      'botCapture' => (
          'happy',
          'The animal found a capture: a small pleased nod, not a taunt.',
          'happy',
          BotReaction.happy
        ),
      'check' => (
          'surprised',
          'The animal is in check: alert expression, no flashing or panic shake.',
          'surprise',
          BotReaction.scared
        ),
      'promotion' => (
          'furious',
          'You promoted: the animal is furious! A frustrated wobble and animal-like cue, then recovery.',
          'furious',
          BotReaction.furious
        ),
      'playerWin' => (
          'disappointed',
          'You won: a gentle bow and a warm good-game cue.',
          'goodgame',
          BotReaction.sad
        ),
      'botWin' => (
          'celebrate',
          'The animal won: a brief celebration and a friendly finish.',
          'happy',
          BotReaction.happy
        ),
      'encourage' => (
          'happy',
          'Encouragement: a friendly expression; not an engine judgement.',
          'encourage',
          BotReaction.happy
        ),
      'thinking' => (
          'neutral',
          'Thinking: species-specific hover, hop or head tilt, with quiet dots.',
          'thinking',
          null
        ),
      _ => ('neutral', 'Back to a calm, neutral expression.', 'thinking', null),
    };
    setState(() {
      _event = event;
      _mood = mood;
      _description = description;
      _eventId++;
    });
    if (!_enhanced && _motion && baseline != null) {
      _baseline.currentState?.trigger(baseline);
      _baselineDetail.currentState?.trigger(baseline);
    }
    // No looping thinking audio; quiet time is intentional.
    if (event != 'thinking' && event != 'idle') {
      unawaited(_playSound(cue, baseline));
    }
    final id = _eventId;
    _reactionTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted && id == _eventId) {
        setState(() => _mood = 'neutral');
      }
    });
    _log();
  }

  void _log() => debugPrint(
      'ANIMAL_POC animal=${_animal.id} enhanced=$_enhanced event=$_event mood=$_mood motion=$_motion sound=$_sound scene=$_scene moves=${_moves.join(',')} fen=${_position.fen}');

  void _onMove(Move raw, {bool? viaDragAndDrop}) {
    if (raw is! NormalMove ||
        _thinking ||
        _staging ||
        _scene ||
        _gameOver ||
        _position.turn != Side.white) {
      return;
    }
    final promotion = _position.board.pieceAt(raw.from)?.role == Role.pawn &&
        raw.to.rank == 7;
    final move = promotion
        ? NormalMove(from: raw.from, to: raw.to, promotion: Role.queen)
        : raw;
    if (!_position.isLegal(move)) return;
    _apply(move);
    if (!_gameOver) _reply();
  }

  void _apply(NormalMove move) {
    final before = _position, after = _position.play(move);
    final player = before.turn == Side.white;
    setState(() {
      _position = after;
      _lastMove = move;
      _moves.add(move.uci);
      _thinking = false;
    });
    if (after.isCheckmate) {
      _react(player ? 'playerWin' : 'botWin');
    } else if (_gameOver) {
      _react('encourage');
    } else if (player && move.promotion != null) {
      _react('promotion');
    } else if (player && after.isCheck) {
      _react('check');
    } else if (before.board.occupied.size > after.board.occupied.size) {
      _react(player ? 'playerCapture' : 'botCapture');
    } else {
      _react('idle');
    }
  }

  void _reply() {
    final generation = _generation;
    setState(() => _thinking = true);
    if (_event == 'idle') _react('thinking');
    _replyTimer = Timer(const Duration(milliseconds: 1600), () {
      if (!mounted ||
          generation != _generation ||
          _position.turn != Side.black ||
          _gameOver) {
        return;
      }
      final moves = [
        for (final e in _position.legalMoves.entries)
          for (final to in e.value.squares)
            NormalMove(
                from: e.key,
                to: to,
                promotion: _position.board.pieceAt(e.key)?.role == Role.pawn &&
                        to.rank == 0
                    ? Role.queen
                    : null)
      ];
      moves.shuffle();
      moves.sort((a, b) => _score(b).compareTo(_score(a)));
      if (moves.isNotEmpty) _apply(moves.first);
    });
  }

  int _score(NormalMove m) {
    final target = _position.board.pieceAt(m.to);
    return (target != null && target.color != _position.turn ? 10 : 0) +
        (m.promotion != null ? 15 : 0);
  }

  void _sceneFor(String event) {
    _cancel();
    unawaited(_audio.stop());
    if (['thinking', 'encourage', 'botWin', 'botCapture'].contains(event)) {
      setState(() {
        _thinking = event == 'thinking';
        _scene = true;
        _staging = false;
      });
      _react(event);
      if (event == 'thinking') {
        final generation = _generation;
        _sceneTimer = Timer(const Duration(seconds: 4), () {
          if (mounted && generation == _generation) {
            setState(() => _thinking = false);
            _react('idle');
          }
        });
      }
      return;
    }
    final (fen, uci) = switch (event) {
      'playerCapture' => (
          'rnbqkbnr/ppp1pppp/8/3p4/4P3/8/PPPP1PPP/RNBQKBNR w KQkq d6 0 2',
          'e4d5'
        ),
      'check' => ('4k3/8/8/8/8/8/R7/4K3 w - - 0 1', 'a2e2'),
      'promotion' => ('7k/P7/8/8/8/8/8/4K3 w - - 0 1', 'a7a8q'),
      _ => ('7k/5Q2/6K1/8/8/8/8/8 w - - 0 1', 'f7g7'),
    };
    setState(() {
      _position = Chess.fromSetup(Setup.parseFen(fen));
      _lastMove = null;
      _moves.clear();
      _scene = true;
      _staging = true;
      _thinking = false;
      _ended = false;
      _mood = 'neutral';
      _description =
          'Loading a legal scene; watch the opponent avatar, not the board.';
    });
    final generation = _generation;
    _sceneTimer = Timer(const Duration(milliseconds: 550), () {
      if (!mounted || generation != _generation) return;
      setState(() => _staging = false);
      _apply(NormalMove.fromUci(uci));
    });
  }

  Widget _avatar(double size, {bool detail = false}) {
    if (_enhanced) {
      return AnimalAvatarPrototype(
        key: ValueKey('${_animal.id}:$detail'),
        character: _animal,
        mood: _mood,
        event: _eventId,
        motion: _motion,
        thinking: _thinking,
        intensity: _intensity,
        size: size,
      );
    }
    if (!_motion) {
      return ClipOval(
          child: Image.asset(_animal.emotionAsset(null),
              width: size, height: size));
    }
    return BotCharacterAvatar(
        key: detail ? _baselineDetail : _baseline,
        character: _animal,
        isThinking: _thinking,
        size: size);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFEFF1ED),
        body: SafeArea(child: LayoutBuilder(builder: (context, box) {
          final wide = box.maxWidth >= 900;
          return SingleChildScrollView(
              padding: EdgeInsets.all(wide ? 28 : 12),
              child: Center(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1020),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Opponent animals · gameplay POC',
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        const Text(
                            'Same app. Same board. Same animals. Only their reactions and sounds change.'),
                        const SizedBox(height: 22),
                        if (wide)
                          Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(width: 420, child: _phone(420)),
                                const SizedBox(width: 28),
                                Expanded(child: _inspector()),
                              ])
                        else ...[
                          _phone(box.maxWidth - 24),
                          const SizedBox(height: 22),
                          _inspector()
                        ],
                        const SizedBox(height: 16),
                        const Text(
                            'Throwaway prototype • local chess only • no login, saved progress, or live-game changes.',
                            style:
                                TextStyle(fontSize: 12, color: Colors.black54)),
                      ],
                    )),
              ));
        })),
      );

  Widget _phone(double width) {
    final diff = MaterialDiff.fromPosition(_position);
    final title = _gameOver
        ? 'Game over'
        : _thinking
            ? '${_animal.name.split(' ').first} is thinking…'
            : 'Your turn';
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text('GAMEPLAY  ·  existing 64 px opponent avatar',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: Colors.black54))),
      Container(
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFCBD3C7)),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x18000000),
                  blurRadius: 20,
                  offset: Offset(0, 6))
            ]),
        child: ClipRRect(
            borderRadius: BorderRadius.circular(17),
            child: SizedBox(
              height: width + 222,
              child: Scaffold(
                appBar: AppBar(
                  automaticallyImplyLeading: false,
                  leading: IconButton(
                      tooltip: 'Restart local preview',
                      onPressed: _reset,
                      icon: const Icon(Icons.arrow_back)),
                  title: Row(mainAxisSize: MainAxisSize.min, children: [
                    Image.asset(_animal.emotionAsset(null),
                        width: 36, height: 36),
                    const SizedBox(width: 6),
                    Flexible(
                        child: Text(title,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 17))),
                  ]),
                  centerTitle: true,
                  actions: [
                    IconButton(
                        tooltip: 'End local practice',
                        onPressed: () {
                          _cancel();
                          setState(() {
                            _ended = true;
                            _thinking = false;
                          });
                          _react('botWin');
                        },
                        icon: const Icon(Icons.flag_outlined))
                  ],
                ),
                body: Column(children: [
                  Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 6),
                      child: Row(children: [
                        _avatar(64),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              Text(_animal.name,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14)),
                              Text('~${_animal.approxRating} rapid',
                                  style: TextStyle(
                                      fontSize: 12, color: Colors.grey[600])),
                              MaterialDiffDisplay(side: diff.black),
                            ])),
                      ])),
                  LayoutBuilder(
                      builder: (context, c) => RepaintBoundary(
                              child: Chessboard(
                            size: c.maxWidth,
                            fen: _position.fen,
                            orientation: Side.white,
                            lastMove: _lastMove,
                            game: GameData(
                              playerSide: _scene || _thinking || _gameOver
                                  ? PlayerSide.none
                                  : PlayerSide.white,
                              sideToMove: _position.turn,
                              isCheck: _position.isCheck,
                              validMoves: _scene || _thinking || _gameOver
                                  ? IMap()
                                  : toValidMoves(
                                      _position.legalMoves, _position),
                              promotionMove: null,
                              onMove: _onMove,
                              onPromotionSelection: (_) {},
                            ),
                            settings: ChessboardSettings(
                                colorScheme: ChessboardColorScheme.brown,
                                pieceAssets: PieceSet.cburnett.assets,
                                animationDuration:
                                    Duration(milliseconds: _motion ? 250 : 0),
                                autoQueenPromotion: true),
                          ))),
                  Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 6),
                      child: Row(children: [
                        ClipOval(
                            child: Image.asset(
                                'assets/kid_avatars/kid_avatar_1.png',
                                width: 48,
                                height: 48)),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                              const Text('You',
                                  style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700)),
                              MaterialDiffDisplay(side: diff.white),
                            ])),
                      ])),
                ]),
              ),
            )),
      ),
      const SizedBox(height: 12),
      Text(
          _scene
              ? 'Scene preview — press New local game to play again.'
              : 'Tap or drag the white pieces. The practice bot replies locally.',
          style: const TextStyle(fontSize: 12)),
      const SizedBox(height: 10),
      OutlinedButton.icon(
          onPressed: _reset,
          icon: const Icon(Icons.replay),
          label: const Text('New local game')),
    ]);
  }

  Widget _inspector() => Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFDAE0D6))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('PROTOTYPE CONTROLS · NOT PART OF THE APP',
              style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  color: Colors.black54)),
          const SizedBox(height: 12),
          DropdownButtonFormField<BotCharacter>(
            initialValue: _animal,
            isExpanded: true,
            decoration: const InputDecoration(
                labelText: 'Opponent animal', border: OutlineInputBorder()),
            items: [
              for (final a in BotCharacter.values)
                DropdownMenuItem(value: a, child: Text(a.name))
            ],
            onChanged: (a) {
              if (a != null) context.go('/bot/game/1?animal=${a.id}');
            },
          ),
          const SizedBox(height: 16),
          Row(children: [
            Padding(
                padding: const EdgeInsets.all(10),
                child: _avatar(120, detail: true)),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(_enhanced ? 'Enhanced' : 'Current implementation',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800, fontSize: 17)),
                  const Text('Enlarged detail preview',
                      style: TextStyle(fontSize: 11, color: Colors.black54)),
                  const SizedBox(height: 8),
                  Text(_animalPersonality(),
                      style: const TextStyle(fontSize: 12)),
                ])),
          ]),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Enhanced animal reactions',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
              subtitle: const Text(
                  'Off compares the existing avatar implementation.',
                  style: TextStyle(fontSize: 11)),
              value: _enhanced,
              onChanged: (v) {
                unawaited(_audio.stop());
                setState(() {
                  _enhanced = v;
                  _mood = 'neutral';
                  _eventId++;
                });
                _log();
              }),
          const Divider(),
          const Text('Try a moment',
              style: TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          const Text(
              'Capture, check, promotion and your win load a legal scene. Other buttons preview only the animal.',
              style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final entry in [
              ('thinking', 'Thinking'),
              ('playerCapture', 'You capture'),
              ('botCapture', 'Animal captures'),
              ('check', 'Check'),
              ('promotion', 'Promotion'),
              ('playerWin', 'You win'),
              ('botWin', 'Animal wins'),
              ('encourage', 'Encouragement')
            ])
              OutlinedButton(
                  onPressed: () => _sceneFor(entry.$1),
                  child: Text(entry.$2, style: const TextStyle(fontSize: 12))),
          ]),
          const SizedBox(height: 14),
          Semantics(
              liveRegion: true,
              child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: const Color(0xFFF1F7EB),
                      borderRadius: BorderRadius.circular(12)),
                  child: Text(_description,
                      style: const TextStyle(fontSize: 13)))),
          const SizedBox(height: 10),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Sound', style: TextStyle(fontSize: 14)),
              value: _sound,
              subtitle: const Text(
                  'Off by default · animal-like sound sketches, not recordings. Ready to audition later.',
                  style: TextStyle(fontSize: 11)),
              onChanged: (v) {
                setState(() => _sound = v);
                if (v) {
                  _react('encourage');
                } else {
                  unawaited(_audio.stop());
                }
                _log();
              }),
          Row(children: [
            const Icon(Icons.volume_down_outlined),
            Expanded(
                child: Slider(
                    value: _volume,
                    label: '${(_volume * 100).round()}%',
                    onChanged: (v) {
                      setState(() => _volume = v);
                      unawaited(_audio.setVolume(v));
                    })),
            Text('${(_volume * 100).round()}%')
          ]),
          SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title:
                  const Text('Reduce motion', style: TextStyle(fontSize: 14)),
              subtitle: Text(
                  _systemReducedMotion
                      ? 'Your device requests reduced motion.'
                      : 'Static expressions; no bobbing, tilt or sparkles.',
                  style: const TextStyle(fontSize: 11)),
              value: !_motion,
              onChanged: _systemReducedMotion
                  ? null
                  : (v) {
                      setState(() => _reduceMotion = v);
                      _log();
                    }),
          if (_enhanced && _motion)
            Row(children: [
              const Text('Subtle', style: TextStyle(fontSize: 11)),
              Expanded(
                  child: Slider(
                      value: _intensity,
                      min: .4,
                      max: 1.3,
                      label: _intensity.toStringAsFixed(1),
                      onChanged: (v) => setState(() => _intensity = v))),
              const Text('Lively', style: TextStyle(fontSize: 11))
            ]),
          if (_audioError != null)
            Text(_audioError!, style: const TextStyle(color: Colors.red)),
          ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: const Text('Live state & POC limits',
                  style: TextStyle(fontSize: 12)),
              children: [
                Text(
                    'Animal: ${_animal.id} · event: $_event · pose: $_mood\nEnhanced: $_enhanced · motion: $_motion · sound: $_sound\n'
                    'Moves: ${_moves.join(' ')}\nFEN: ${_position.fen}\n\n'
                    'The portrait art is unchanged. Motion is whole-image posing and expression crossfades, not a rig. '
                    'A production Rive rig would add real blinking, ears and wings inside the same avatar slot. '
                    'Local bot is a shuffled legal-move heuristic, not Stockfish. Auto-queen; no repetition claims. '
                    'Controls and copy are review-only, not localized production UI.',
                    style: const TextStyle(fontSize: 11, height: 1.5)),
              ]),
        ]),
      );
  String _animalPersonality() => switch (_animal) {
        BotCharacter.bee => 'Light hover · buzzy wing hum',
        BotCharacter.butterfly => 'Floating pose · imagined soft wing rustle',
        BotCharacter.hummingbird => 'Quick lift · tiny chirps and trills',
        BotCharacter.rabbit => 'Small hop · sniffs and soft nasal grumbles',
        BotCharacter.kangaroo => 'Springy hop · breathy throat grunts',
        BotCharacter.deer => 'Gentle nod · short breathy snorts',
        BotCharacter.giraffe => 'Slow tilt · stylized breathy hum',
        BotCharacter.tiger => 'Grounded nod · soft chuffs and low grumbles',
      };
}
