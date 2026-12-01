import 'dart:async';

import 'package:chessground/chessground.dart';
import 'package:dartchess/dartchess.dart';
import 'package:fast_immutable_collections/fast_immutable_collections.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';
import '../../model/auth/lichess_account.dart';
import '../../model/bot/bot_character.dart';
import '../../model/game/bot_game_controller.dart' show toValidMoves;
import '../../model/game/material_diff.dart';
import '../../model/settings/board_theme_provider.dart';
import '../../network/lichess_client.dart';
import '../../model/game/opponent_presentation.dart';
import '../../utils/bot_l10n.dart';
import 'bot_reaction.dart';
import 'game_over_dialog.dart';
import 'material_diff_display.dart';
import 'opponent_effects_scope.dart';

/// Online game screen — streams a Lichess board API game and handles moves.
class OnlineGameScreen extends ConsumerStatefulWidget {
  const OnlineGameScreen({
    super.key,
    required this.gameId,
    required this.playerSide,
    this.from = 'play',         // 'bot' or 'play' — determines back destination
    this.characterIndex,        // set when coming from bot select
    this.client,
  });

  final String gameId;
  final String playerSide;
  final String from;
  final int? characterIndex;
  /// Optional transport injection; production uses the normal Lichess client.
  final LichessClient? client;

  @override
  ConsumerState<OnlineGameScreen> createState() => _OnlineGameScreenState();
}

class _OnlineGameScreenState extends ConsumerState<OnlineGameScreen> {
  Position _position = Chess.initial;
  NormalMove? _lastMove;
  NormalMove? _pendingPromotion;
  Side _playerSide = Side.white;
  bool _gameOver = false;
  String? _gameResult;
  bool _connected = false;
  String? _error;
  int _totalMoves = 0; // total half-moves played (from server move list)
  List<NormalMove> _moveHistory = [];
  bool _dialogShown = false;
  StreamSubscription<Map<String, dynamic>>? _gameSub;
  late final LichessClient _client;
  OpponentPresentation? _presentation;

  // ─── Move submission state ─────────────────────────────────────────────────
  /// Move waiting to be confirmed by the server stream. Set on submission,
  /// cleared when the server echoes a gameState with a higher move count.
  NormalMove? _pendingMove;
  int? _pendingMovePly;
  bool _moveError = false; // true while a move failed and is being retried

  // ─── Bot thinking delay ────────────────────────────────────────────────────
  Timer? _botThinkTimer;
  bool _botThinking = false;
  int? _delayedBotPly;

  // ─── Stream liveness watchdog ──────────────────────────────────────────────
  // Reconnects if no event is received for this long while game is live.
  static const _watchdogTimeout = Duration(seconds: 30);
  Timer? _watchdogTimer;

  // ─── Initial connect timeout ───────────────────────────────────────────────
  // A bot challenge can be created (POST returns 200) yet never accepted — the
  // bot is offline, busy, or declines the time control. In that case gameFull
  // never arrives and the screen would hang on "Connecting" forever. If we are
  // not connected within this budget, fall back to the Stockfish AI (bot games)
  // or surface an error (human games) so the child is never stuck.
  static const _connectTimeout = Duration(seconds: 12);
  Timer? _connectTimer;
  bool _fallbackAttempted = false;

  // ─── Clock state ───────────────────────────────────────────────────────────
  int _whiteTimeMs = 0;
  int _blackTimeMs = 0;
  bool _hasClocks = false;
  Timer? _clockTimer;
  DateTime? _lastClockTick;

  // ─── Draw offer state ──────────────────────────────────────────────────────
  bool _drawOfferedByMe = false;
  bool _opponentOfferedDraw = false;

  // ─── Opponent gone state ───────────────────────────────────────────────────
  bool _opponentGone = false;
  int _claimWinInSeconds = 0;

  // ─── Opponent info ─────────────────────────────────────────────────────────
  String? _opponentName;
  int? _opponentRating;

  /// Resolved once from widget.characterIndex — null for human vs human games.
  BotCharacter? get _character {
    final i = widget.characterIndex;
    if (i == null || i < 0 || i >= BotCharacter.values.length) return null;
    return BotCharacter.values[i];
  }

  @override
  void initState() {
    super.initState();
    _client = widget.client ?? LichessClient();
    final character = _character;
    if (character != null) _presentation = OpponentPresentation(animalId: character.id);
    if (widget.playerSide == 'black') {
      _playerSide = Side.black;
    } else {
      // 'white', 'random', or anything else defaults to white until gameFull corrects it
      _playerSide = Side.white;
    }
    _subscribeToGame();
    _startConnectTimer();
  }

  void _startConnectTimer() {
    _connectTimer?.cancel();
    if (_connected) return;
    _connectTimer = Timer(_connectTimeout, _handleConnectTimeout);
  }

  Future<void> _handleConnectTimeout() async {
    if (!mounted || _connected || _gameOver) return;
    final character = _character;
    if (character == null) {
      // Human game — don't silently hang; show a retryable error.
      setState(() => _error = 'Timed out waiting for the game to start.');
      return;
    }
    if (_fallbackAttempted) {
      setState(() => _error = 'Could not reach the bot.');
      return;
    }
    _fallbackAttempted = true;

    // Tear down the stalled stream and cancel the pending (unaccepted) challenge.
    _gameSub?.cancel();
    _watchdogTimer?.cancel();
    try {
      await _client.abort(widget.gameId);
    } catch (_) {
      // Challenge may not be abortable (never became a game) — ignore.
    }

    try {
      final newId = await _client.challengeAi(
        level: character.stockfishFallbackLevel,
        color: widget.playerSide,
        clockLimit: BotService.aiClockLimitSeconds,
        clockIncrement: BotService.aiClockIncrementSeconds,
      );
      if (!mounted) return;
      context.go(
        '/game/$newId?side=${widget.playerSide}&from=${widget.from}&char=${widget.characterIndex}',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    }
  }

  void _subscribeToGame({int retryCount = 0}) {
    _watchdogTimer?.cancel();
    _gameSub?.cancel();

    _gameSub = _client.streamGame(widget.gameId).listen(
      (event) {
        _resetWatchdog();
        _handleGameEvent(event);
      },
      onError: (e) {
        if (!mounted) return;
        if (retryCount < 10) {
          final delay = Duration(seconds: (retryCount < 4) ? (1 << retryCount) : 16);
          Future.delayed(delay, () {
            if (mounted) _subscribeToGame(retryCount: retryCount + 1);
          });
        } else {
          setState(() => _error = e.toString());
        }
      },
      onDone: () {
        // Stream closed cleanly — may happen on reconnect; reopen if game still live
        if (mounted && !_gameOver) {
          Future.delayed(const Duration(seconds: 2), () {
            if (mounted && !_gameOver) _subscribeToGame(retryCount: retryCount);
          });
        }
      },
    );

    if (!_gameOver) _resetWatchdog();
  }

  void _resetWatchdog() {
    if (_gameOver) return;
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer(_watchdogTimeout, () {
      if (mounted && !_gameOver) _subscribeToGame();
    });
  }

  void _handleGameEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final type = event['type'] as String?;
    if (type == 'gameFull') {
      final white = event['white'] as Map<String, dynamic>?;
      final black = event['black'] as Map<String, dynamic>?;
      final account = ref.read(accountProvider).value;
      if (account != null) {
        final whiteId = (white?['id'] as String?)?.toLowerCase();
        final myId = account.id.toLowerCase();
        final isWhite = whiteId == myId;
        final opponent = isWhite ? black : white;
        _connectTimer?.cancel();
        setState(() {
          _playerSide = isWhite ? Side.white : Side.black;
          _connected = true;
          _opponentName = opponent?['username'] as String?;
          _opponentRating = (opponent?['rating'] as num?)?.toInt();
        });
      } else {
        _connectTimer?.cancel();
        setState(() => _connected = true);
      }
      final state = event['state'] as Map<String, dynamic>?;
      if (state != null) _applyState(state, replay: true);
    } else if (type == 'gameState') {
      _applyState(event);
    } else if (type == 'opponentGone') {
      final gone = event['gone'] as bool? ?? false;
      setState(() {
        _opponentGone = gone;
        _claimWinInSeconds = gone ? (event['claimWinInSeconds'] as int? ?? 0) : 0;
      });
    }
  }

  void _applyState(Map<String, dynamic> state, {bool replay = false}) {
    final moves = (state['moves'] as String?)?.trim() ?? '';
    final status = state['status'] as String?;
    Position pos = Chess.initial;
    NormalMove? lastMove;
    int moveCount = 0;
    final parsedMoves = <NormalMove>[];
    if (moves.isNotEmpty) {
      for (final uci in moves.split(' ')) {
        if (uci.isEmpty) continue;
        final move = _parseUci(uci);
        if (move == null) break;
        try {
          pos = pos.play(move);
          lastMove = move;
          moveCount++;
          parsedMoves.add(move);
        } catch (_) {
          break;
        }
      }
    }

    // Parse clock times from server (authoritative)
    final wtime = state['wtime'] as int?;
    final btime = state['btime'] as int?;

    // Parse draw offers
    final wdraw = state['wdraw'] as bool? ?? false;
    final bdraw = state['bdraw'] as bool? ?? false;
    final myDraw = _playerSide == Side.white ? wdraw : bdraw;
    final theirDraw = _playerSide == Side.white ? bdraw : wdraw;

    String? result;
    bool gameOver = false;
    if (status != null && status != 'started' && status != 'created') {
      gameOver = true;
      final winner = state['winner'] as String?;
      final account = ref.read(accountProvider).value;
      if (winner != null) {
        // Determine win/loss from winner field; prefer account id but fall
        // back to _playerSide when account hasn't loaded yet.
        final iWon = account != null
            ? (winner == 'white') == (_playerSide == Side.white)
            : (winner == 'white') == (_playerSide == Side.white);
        result = iWon ? 'win' : 'loss';
      } else if (status == 'draw' || status == 'stalemate') {
        result = 'draw';
      } else if (status == 'resign') {
        // Fallback: no winner field — if we resigned, it's a loss
        result = 'loss';
      }
    }

    if (!mounted) return;
    // The stream is ordered: history shorter than the committed board is a
    // takeback, not a new move. Rebase it without replaying animal reactions.
    replay = replay || moveCount < _totalMoves;
    if (!replay && !gameOver) {
      // A clock echo must not undo a pending move or cancel a bot reveal.
      if ((_delayedBotPly != null && moveCount < _delayedBotPly!) ||
          (_pendingMovePly != null && moveCount < _pendingMovePly!)) {
        return;
      }
    }

    if (wtime != null && wtime > 0 || btime != null && btime > 0) {
      _hasClocks = true;
    }

    // For bot games: delay showing the bot's move by 3 seconds
    final botJustMoved = _character != null &&
        !replay && !gameOver &&
        moveCount > _totalMoves &&
        pos.turn == _playerSide;

    if (botJustMoved) {
      // Confirm the child's move immediately, even when one stream packet
      // contains both it and the bot reply. React to the reply only on reveal.
      _presentation?.observe(
        moves: parsedMoves.sublist(0, moveCount - 1), playerSide: _playerSide,
      );
      if (_pendingMovePly != null && moveCount >= _pendingMovePly!) {
        // Stream acknowledgement is authoritative even while the bot reveal
        // is delayed. A late HTTP failure must not roll this move back.
        _pendingMove = null;
        _pendingMovePly = null;
        _moveError = false;
      }
      // Only start the thinking timer once per bot move. Duplicate stream
      // events (clock updates) must not cancel and restart the timer, as
      // that causes the game to stall indefinitely.
      if (!_botThinking) {
        _delayedBotPly = moveCount;
        setState(() => _botThinking = true);
        _botThinkTimer = Timer(const Duration(seconds: 3), () {
          if (!mounted) return;
          _commitState(pos, lastMove, moveCount, parsedMoves, wtime, btime,
              myDraw, theirDraw, gameOver, result, status);
          _delayedBotPly = null;
          setState(() => _botThinking = false);
        });
      }
      return;
    }

    _botThinkTimer?.cancel();
    _delayedBotPly = null;
    if (_botThinking) setState(() => _botThinking = false);
    _commitState(pos, lastMove, moveCount, parsedMoves, wtime, btime,
        myDraw, theirDraw, gameOver, result, status, replay: replay);
  }

  void _commitState(
    Position pos,
    NormalMove? lastMove,
    int moveCount,
    List<NormalMove> parsedMoves,
    int? wtime,
    int? btime,
    bool myDraw,
    bool theirDraw,
    bool gameOver,
    String? result,
    String? status, {
    bool replay = false,
  }) {
    _presentation?.observe(
      moves: parsedMoves, playerSide: _playerSide, replay: replay,
      result: status == 'aborted' ? OpponentResult.aborted : switch (result) {
        'win' => OpponentResult.playerWon,
        'loss' => OpponentResult.opponentWon,
        'draw' => OpponentResult.draw,
        _ => null,
      },
    );

    final wasGameOver = _gameOver;

    setState(() {
      _position = pos;
      _lastMove = lastMove;
      _pendingPromotion = null;
      _gameOver = gameOver;
      _gameResult = result;
      _totalMoves = moveCount;
      _moveHistory = parsedMoves;
      if (wtime != null) _whiteTimeMs = wtime;
      if (btime != null) _blackTimeMs = btime;
      _drawOfferedByMe = myDraw;
      _opponentOfferedDraw = theirDraw;
      // Server echoed a state with our move in it — clear the pending indicator
      if (replay || (_pendingMovePly != null && moveCount >= _pendingMovePly!)) {
        _pendingMove = null;
        _pendingMovePly = null;
        _moveError = false;
      }
    });

    if (_hasClocks) _restartClockTimer();

    // Aborted games: just navigate home silently
    if (status == 'aborted' && !wasGameOver) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) context.go('/${widget.from}');
      });
      return;
    }

    // Show game-over dialog when game just ended
    if (gameOver && !wasGameOver) {
      _showGameOverDialog();
    }
  }

  NormalMove? _parseUci(String uci) {
    if (uci.length < 4) return null;
    try {
      final from = Square.fromName(uci.substring(0, 2));
      final to = Square.fromName(uci.substring(2, 4));
      Role? promotion;
      if (uci.length == 5) promotion = Role.fromChar(uci[4]);
      return NormalMove(from: from, to: to, promotion: promotion);
    } catch (_) {
      return null;
    }
  }

  bool _needsPromotion(NormalMove move) {
    final piece = _position.board.pieceAt(move.from);
    if (piece?.role != Role.pawn || move.promotion != null) return false;
    final toRank = move.to.rank;
    return (_playerSide == Side.white && toRank == Rank.eighth) ||
        (_playerSide == Side.black && toRank == Rank.first);
  }

  Future<void> _onMove(Move rawMove, {bool? viaDragAndDrop}) async {
    if (rawMove is! NormalMove || _gameOver || _pendingMove != null || _botThinking) return;
    if (_position.turn != _playerSide) return;

    if (_needsPromotion(rawMove)) {
      // Pause and show promotion picker
      setState(() => _pendingPromotion = rawMove);
      return;
    }

    await _submitMove(rawMove);
  }

  Future<void> _onPromotionSelection(Role? role) async {
    final pending = _pendingPromotion;
    setState(() => _pendingPromotion = null);
    if (pending == null || role == null) return;
    final move = NormalMove(from: pending.from, to: pending.to, promotion: role);
    await _submitMove(move);
  }

  Future<void> _submitMove(NormalMove move) async {
    final oldPos = _position;
    final oldLastMove = _lastMove;
    final submittedPly = _totalMoves + 1;
    try {
      final newPos = oldPos.play(move);
      setState(() {
        _position = newPos;
        _lastMove = move;
        _pendingMove = move;
        _pendingMovePly = submittedPly;
        _moveError = false;
      });
      // Board input remains optimistic; animal reactions wait for confirmed
      // history, so a rejected move never produces a false reaction/sound.
      await _client.makeMove(widget.gameId, move.uci);
    } catch (_) {
      // A stream confirmation may beat a failed HTTP response. Never roll back
      // a move the server already accepted, or a newer position.
      if (mounted && _pendingMove == move && _totalMoves < submittedPly) {
        setState(() {
          _position = oldPos;
          _lastMove = oldLastMove;
          _moveError = true;
          _pendingMove = null;
          _pendingMovePly = null;
        });
      }
    }
  }

  Future<void> _resign() async {
    try {
      await _client.resign(widget.gameId);
    } catch (_) {}
  }

  Future<void> _abort() async {
    try {
      await _client.abort(widget.gameId);
    } catch (_) {}
  }

  Future<void> _offerDraw() async {
    try {
      await _client.offerDraw(widget.gameId);
      setState(() => _drawOfferedByMe = true);
    } catch (_) {}
  }

  Future<void> _acceptDraw() async {
    try {
      await _client.offerDraw(widget.gameId); // same endpoint accepts
    } catch (_) {}
  }

  Future<void> _declineDraw() async {
    try {
      await _client.declineDraw(widget.gameId);
      setState(() => _opponentOfferedDraw = false);
    } catch (_) {}
  }

  Future<void> _claimVictory() async {
    try {
      await _client.claimVictory(widget.gameId);
    } catch (_) {}
  }

  // ─── Clock timer ───────────────────────────────────────────────────────────

  void _restartClockTimer() {
    _clockTimer?.cancel();
    if (_gameOver) return;
    _lastClockTick = DateTime.now();
    _clockTimer = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final now = DateTime.now();
      final elapsed = now.difference(_lastClockTick!).inMilliseconds;
      _lastClockTick = now;
      setState(() {
        if (_position.turn == Side.white) {
          _whiteTimeMs = (_whiteTimeMs - elapsed).clamp(0, 999999999);
        } else {
          _blackTimeMs = (_blackTimeMs - elapsed).clamp(0, 999999999);
        }
      });
    });
  }

  /// Shows the leave dialog. Returns true if the user confirmed and the
  /// game was properly closed (resigned or aborted). Returns false if cancelled.
  ///
  /// For resignations, does NOT navigate away — the incoming gameState from the
  /// stream will trigger _showGameOverDialog() so the user can still Review.
  /// For aborts, navigates away immediately (no game-over dialog needed).
  Future<bool> _confirmLeave() async {
    if (_gameOver) return true; // already over, just navigate
    final l = AppLocalizations.of(context);
    final canAbort = _totalMoves < 2; // fewer than one full move each
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(canAbort ? l.onlineAbortTitle : l.onlineResignTitle),
        content: Text(canAbort ? l.onlineAbortContent : l.onlineResignContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l.onlineKeepPlaying),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: Text(canAbort ? l.onlineCancelGame : l.onlineResignButton),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;
    if (canAbort) {
      await _abort();
      return true; // abort: caller navigates away immediately
    } else {
      await _resign();
      // Resignation: don't navigate — the stream delivers a gameState with
      // status=resigned which fires _showGameOverDialog() so Review works.
      return false;
    }
  }

  void _showGameOverDialog() {
    if (_dialogShown) return;
    _dialogShown = true;

    final l = AppLocalizations.of(context);
    final resultText = _resultLabel(l);
    final resultColor = switch (_gameResult) {
      'win' => Colors.green[800]!,
      'loss' => Colors.red[700]!,
      _ => Colors.blue[700]!,
    };

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final choice = await showGameOverDialog(
        context,
        resultText: resultText,
        resultColor: resultColor,
      );
      if (!mounted) return;
      if (choice == 'analyze') {
        context.push('/analysis', extra: {
          'moves': _moveHistory,
          'fen': Chess.initial.fen,
          'side': _playerSide,
        });
      } else {
        context.go('/${widget.from}');
      }
    });
  }

  @override
  void dispose() {
    _gameSub?.cancel();
    _clockTimer?.cancel();
    _botThinkTimer?.cancel();
    _watchdogTimer?.cancel();
    _connectTimer?.cancel();
    _presentation?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final isMyTurn = !_gameOver && !_botThinking && _position.turn == _playerSide;
    final validMoves = (!_gameOver && isMyTurn)
        ? toValidMoves(_position.legalMoves, _position)
        : IMap<Square, ISet<Square>>();

    // Determine which clock belongs to opponent vs player
    final opponentTimeMs = _playerSide == Side.white ? _blackTimeMs : _whiteTimeMs;
    final playerTimeMs = _playerSide == Side.white ? _whiteTimeMs : _blackTimeMs;
    final opponentActive = !_gameOver && _position.turn != _playerSide;
    final playerActive = !_gameOver && _position.turn == _playerSide;
    final isBotGame = _character != null;
    final showOpponentClock = _hasClocks && !isBotGame;
    // In bot games, hide the clock until <= 5 minutes remain
    final showPlayerClock = _hasClocks &&
        (!isBotGame || playerTimeMs <= 5 * 60 * 1000);

    final game = PopScope(
      canPop: false, // always intercept — we handle it ourselves
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final leave = await _confirmLeave();
        if (leave && context.mounted) context.go('/${widget.from}');
      },
      child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () async {
            final leave = await _confirmLeave();
            if (leave && context.mounted) context.go('/${widget.from}');
          },
        ),
        title: _buildTitle(isMyTurn, l),
        centerTitle: true,
        actions: [
          if (!_gameOver && _totalMoves >= 2)
            IconButton(
              icon: Icon(
                Icons.handshake_outlined,
                color: _drawOfferedByMe ? Colors.orange : null,
              ),
              tooltip: _drawOfferedByMe ? l.onlineDrawOfferSent : l.onlineDrawOfferTooltip,
              onPressed: _drawOfferedByMe ? null : _offerDraw,
            ),
          if (!_gameOver)
            IconButton(
              icon: const Icon(Icons.flag_outlined),
              tooltip: l.onlineResignTooltip,
              onPressed: () async {
                final leave = await _confirmLeave();
                if (leave && context.mounted) context.go('/${widget.from}');
              },
            ),
        ],
      ),
      body: !_connected
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? _buildError(l)
              : LayoutBuilder(
                  builder: (context, constraints) {
                    const chromHeight = 180.0;
                    final maxBoardFromHeight = (constraints.maxHeight - chromHeight).clamp(200.0, double.infinity);
                    final boardSize = constraints.maxWidth < maxBoardFromHeight
                        ? constraints.maxWidth
                        : maxBoardFromHeight;

                    return Column(
                      children: [
                        _buildOpponentRow(isMyTurn, l, opponentTimeMs, opponentActive, showOpponentClock),

                        if (_opponentOfferedDraw && !_gameOver)
                          _DrawOfferBanner(
                            onAccept: _acceptDraw,
                            onDecline: _declineDraw,
                          ),

                        if (_opponentGone && !_gameOver)
                          _OpponentGoneBanner(
                            claimWinInSeconds: _claimWinInSeconds,
                            onClaimVictory: _claimVictory,
                            onOfferDraw: _offerDraw,
                          ),

                        if (_moveError && !_gameOver)
                          _MoveErrorBanner(onRetry: () {
                            setState(() => _moveError = false);
                            _subscribeToGame();
                          }),

                        Center(
                          child: SizedBox(
                            width: boardSize,
                            height: boardSize,
                            child: Chessboard(
                              size: boardSize,
                              fen: _position.fen,
                              orientation: _playerSide,
                              lastMove: _lastMove != null
                                  ? NormalMove(
                                      from: _lastMove!.from,
                                      to: _lastMove!.to,
                                    )
                                  : null,
                              game: GameData(
                                playerSide: _playerSide == Side.white
                                    ? PlayerSide.white
                                    : PlayerSide.black,
                                isCheck: _position.isCheck,
                                sideToMove: _position.turn,
                                validMoves: validMoves,
                                promotionMove: _pendingPromotion,
                                onMove: _onMove,
                                onPromotionSelection: _onPromotionSelection,
                              ),
                              settings: ChessboardSettings(
                                colorScheme: ref.watch(boardThemeProvider).colorScheme,
                                pieceAssets: PieceSet.cburnett.assets,
                                animationDuration: isBotGame && OpponentEffectsScope.reduceMotionOf(context)
                                    ? Duration.zero : const Duration(milliseconds: 250),
                              ),
                            ),
                          ),
                        ),

                        _buildPlayerRow(l, playerTimeMs, playerActive, showPlayerClock),
                      ],
                    );
                  },
                ),
      ),  // Scaffold
    );   // PopScope
    final presentation = _presentation;
    return presentation == null ? game : OpponentEffectsScope(presentation: presentation, child: game);
  }

  String _resultLabel(AppLocalizations l) {
    return switch (_gameResult) {
      'win' => l.onlineResultWin,
      'loss' => l.onlineResultLoss,
      'draw' => l.onlineResultDraw,
      _ => l.onlineResultGameOver,
    };
  }

  Widget _buildTitle(bool isMyTurn, AppLocalizations l) {
    final character = _character;

    if (!_connected) return Text(l.onlineConnecting);

    if (_gameOver) {
      return Text(_resultLabel(l), style: const TextStyle(fontWeight: FontWeight.w700));
    }

    if (character != null) {
      final localizedName = localizedBotName(l, character);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          character.hasPngEmotions
              ? Image.asset(character.emotionAsset(null), width: 36, height: 36, fit: BoxFit.contain)
              : SvgPicture.asset(character.emotionAsset(null), width: 36, height: 36),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              isMyTurn ? l.onlineYourTurn : l.botThinking(localizedName),
              style: const TextStyle(fontWeight: FontWeight.w700),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      );
    }

    return Text(
      isMyTurn ? l.onlineYourTurn : l.onlineOpponentsTurn,
      style: const TextStyle(fontWeight: FontWeight.w700),
    );
  }

  Widget _buildOpponentRow(bool isMyTurn, AppLocalizations l, int timeMs, bool active, bool showClocks) {
    final character = _character;
    final thinking = !_gameOver && (!isMyTurn || _botThinking);
    final diff = MaterialDiff.fromPosition(_position);
    final opponentSide = _playerSide == Side.white ? diff.black : diff.white;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          // Avatar — animated when a bot character is present
          if (character != null)
            BotCharacterAvatar(
              presentation: _presentation!,
              character: character,
              isThinking: thinking,
            )
          else
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: Colors.grey[200],
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: Text('\u{1F464}', style: TextStyle(fontSize: 28)),
              ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  character != null
                      ? localizedBotName(l, character)
                      : (_opponentName ?? l.onlineOpponentLabel),
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                Text(
                  character != null
                      ? '~${roundedRating(character.approxRating)} ${l.onlineRapidSuffix}'
                      : _opponentRating != null
                          ? '$_opponentRating ${l.onlineRapidSuffix}'
                          : '',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
                MaterialDiffDisplay(side: opponentSide),
              ],
            ),
          ),
          if (showClocks) _ChessClock(timeMs: timeMs, active: active),
        ],
      ),
    );
  }

  Widget _buildPlayerRow(AppLocalizations l, int timeMs, bool active, bool showClocks) {
    final account = ref.watch(accountProvider).value;
    final avatarIndex = account?.avatarIndex ?? 0;
    final username = account?.username ?? l.onlineYouLabel;
    final rapid = account?.rapidRating;
    final diff = MaterialDiff.fromPosition(_position);
    final playerSide = _playerSide == Side.white ? diff.white : diff.black;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          KidAvatarWidget(
            avatarIndex: avatarIndex,
            size: 48,
            onTap: () => ref.read(accountProvider.notifier).cycleAvatar(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  username,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                Text(
                  rapid != null ? '$rapid ${l.onlineRapidSuffix}' : '',
                  style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                ),
                MaterialDiffDisplay(side: playerSide),
              ],
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 600),
            child: showClocks
                ? _ChessClock(key: const ValueKey('clock'), timeMs: timeMs, active: active)
                : const SizedBox.shrink(key: ValueKey('empty')),
          ),
        ],
      ),
    );
  }

  Widget _buildError(AppLocalizations l) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text('😕', style: TextStyle(fontSize: 48)),
            const SizedBox(height: 16),
            Text(
              l.onlineConnectionError(_error!),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: () {
                setState(() => _error = null);
                _subscribeToGame();
              },
              icon: const Icon(Icons.refresh),
              label: Text(l.onlineRetry),
            ),
          ],
        ),
      ),
    );
  }
}

/// Chess clock widget: shows time remaining with color-coded background.
class _ChessClock extends StatelessWidget {
  const _ChessClock({super.key, required this.timeMs, required this.active});

  final int timeMs;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final totalSeconds = (timeMs / 1000).ceil();
    final lowTime = totalSeconds < 30;

    Color bgColor;
    Color textColor;
    if (active && lowTime) {
      bgColor = Colors.red[700]!;
      textColor = Colors.white;
    } else if (active) {
      bgColor = Colors.green[700]!;
      textColor = Colors.white;
    } else {
      bgColor = Colors.grey[300]!;
      textColor = Colors.black87;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        _formatTime(timeMs),
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 16,
          color: textColor,
          fontFeatures: const [FontFeature.tabularFigures()],
          fontFamily: 'monospace',
        ),
      ),
    );
  }

  String _formatTime(int ms) {
    if (ms <= 0) return '0:00';
    final totalSeconds = ms ~/ 1000;
    if (totalSeconds >= 60) {
      final minutes = totalSeconds ~/ 60;
      final seconds = totalSeconds % 60;
      return '$minutes:${seconds.toString().padLeft(2, '0')}';
    } else {
      final tenths = (ms % 1000) ~/ 100;
      return '$totalSeconds.$tenths';
    }
  }
}

/// Amber banner shown when the opponent offers a draw.
class _DrawOfferBanner extends StatelessWidget {
  const _DrawOfferBanner({required this.onAccept, required this.onDecline});

  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.amber[100],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.amber[400]!),
      ),
      child: Row(
        children: [
          const Icon(Icons.handshake, color: Colors.orange, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l.onlineDrawOfferReceived,
              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
            ),
          ),
          TextButton(
            onPressed: onDecline,
            style: TextButton.styleFrom(
              foregroundColor: Colors.red[700],
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(l.onlineDrawDecline),
          ),
          const SizedBox(width: 4),
          FilledButton(
            onPressed: onAccept,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.green[700],
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(l.onlineDrawAccept),
          ),
        ],
      ),
    );
  }
}

/// Red banner shown when a move failed to reach the server after all retries.
class _MoveErrorBanner extends StatelessWidget {
  const _MoveErrorBanner({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.red[50],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red[300]!),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_off, color: Colors.red[700], size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Move not sent — tap Reconnect to try again.',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13,
                color: Colors.red[900],
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: onRetry,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.red[700],
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text('Reconnect'),
          ),
        ],
      ),
    );
  }
}

class _OpponentGoneBanner extends StatelessWidget {  const _OpponentGoneBanner({
    required this.claimWinInSeconds,
    required this.onClaimVictory,
    required this.onOfferDraw,
  });

  final int claimWinInSeconds;
  final VoidCallback onClaimVictory;
  final VoidCallback onOfferDraw;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final canClaim = claimWinInSeconds <= 0;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.orange[100],
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orange[400]!),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.wifi_off, color: Colors.orange[800], size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  canClaim
                      ? l.onlineOpponentGone
                      : l.onlineOpponentGoneCountdown(claimWinInSeconds),
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ],
          ),
          if (canClaim) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  onPressed: onOfferDraw,
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(l.onlineOfferDrawButton),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: onClaimVictory,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.green[700],
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(l.onlineClaimVictory),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
