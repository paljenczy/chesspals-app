import 'package:dartchess/dartchess.dart';

/// The existing portrait expression assets, shared by gameplay and bot selection.
enum BotReaction { happy, sad, scared, furious }

/// Detects a single committed move. Result presentation is handled separately.
/// Promotion > check > capture. Both positions must describe this exact move.
BotReaction? detectReaction(
  Position oldPos,
  Position newPos,
  NormalMove? lastMove, {
  required Side playerSide,
}) {
  if (lastMove == null || oldPos.fen == newPos.fen) return null;
  final wasPlayerTurn = oldPos.turn == playerSide;
  if (wasPlayerTurn && lastMove.promotion != null) return BotReaction.furious;
  if (wasPlayerTurn && newPos.isCheck) return BotReaction.scared;
  if (oldPos.board.occupied.size > newPos.board.occupied.size) {
    return wasPlayerTurn ? BotReaction.sad : BotReaction.happy;
  }
  return null;
}
