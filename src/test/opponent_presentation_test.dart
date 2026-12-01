import 'package:dartchess/dartchess.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:chesspals/src/model/game/opponent_presentation.dart';
import 'package:chesspals/src/model/bot/animal_sound.dart';
import 'package:chesspals/src/service/reaction_audio.dart';

void main() {
  test(
      'a confirmed player promotion shows furious, including checking promotion',
      () {
    final presentation = OpponentPresentation(
      animalId: 'bee',
      initialPosition:
          Chess.fromSetup(Setup.parseFen('7k/P7/8/8/8/8/8/4K3 w - - 0 1')),
    );
    addTearDown(presentation.dispose);
    presentation
        .observe(moves: [NormalMove.fromUci('a7a8q')], playerSide: Side.white);
    expect(presentation.reaction, OpponentReaction.furious);
    expect(presentation.revision, 1);
  });

  test('clock echoes and replayed history do not repeat reactions', () {
    final presentation = OpponentPresentation(animalId: 'bee');
    addTearDown(presentation.dispose);
    final moves = ['e2e4', 'd7d5', 'e4d5'].map(NormalMove.fromUci).toList();
    presentation.observe(moves: moves, playerSide: Side.white, replay: true);
    expect(presentation.reaction, isNull);
    expect(presentation.revision, 0);
    final response = [...moves, NormalMove.fromUci('d8d5')];
    presentation.observe(moves: response, playerSide: Side.white);
    expect(presentation.reaction, OpponentReaction.happy);
    final revision = presentation.revision;
    presentation.observe(moves: response, playerSide: Side.white);
    presentation.observe(moves: moves, playerSide: Side.white); // stale packet
    presentation.observe(moves: response, playerSide: Side.white);
    expect(presentation.revision, revision);
  });

  test('both sides react correctly, including en passant', () {
    final presentation = OpponentPresentation(animalId: 'rabbit');
    addTearDown(presentation.dispose);
    presentation.observe(
      moves: ['e2e4', 'd7d5', 'e4e5', 'f7f5'].map(NormalMove.fromUci).toList(),
      playerSide: Side.white,
      replay: true,
    );
    presentation.observe(
      moves: ['e2e4', 'd7d5', 'e4e5', 'f7f5', 'e5f6']
          .map(NormalMove.fromUci)
          .toList(),
      playerSide: Side.white,
    );
    expect(presentation.reaction, OpponentReaction.surprised);
    final blackPlayer = OpponentPresentation(
        animalId: 'tiger',
        initialPosition:
            Chess.fromSetup(Setup.parseFen('4k3/8/8/8/8/8/p7/7K b - - 0 1')));
    addTearDown(blackPlayer.dispose);
    blackPlayer
        .observe(moves: [NormalMove.fromUci('a2a1q')], playerSide: Side.black);
    expect(blackPlayer.reaction, OpponentReaction.furious);
  });

  test('results supersede move reactions and are presented only once', () {
    final presentation = OpponentPresentation(
        animalId: 'bee',
        initialPosition:
            Chess.fromSetup(Setup.parseFen('7k/5Q2/6K1/8/8/8/8/8 w - - 0 1')));
    addTearDown(presentation.dispose);
    final moves = [NormalMove.fromUci('f7g7')];
    presentation.observe(moves: moves, playerSide: Side.white);
    expect(presentation.reaction, OpponentReaction.lost);
    final revision = presentation.revision;
    presentation.observe(
        moves: moves, playerSide: Side.white, result: OpponentResult.playerWon);
    expect(presentation.revision, revision);
    presentation.reset();
    presentation.observe(
        moves: [], playerSide: Side.white, result: OpponentResult.opponentWon);
    expect(presentation.reaction, OpponentReaction.won);
  });

  testWidgets(
      'reaction settles, muted events stay silent and leaving cancels audio',
      (tester) async {
    final audio = _RecordingAudio();
    final presentation = OpponentPresentation(animalId: 'bee', audio: audio);
    addTearDown(presentation.dispose);
    final capture = ['e2e4', 'd7d5', 'e4d5'].map(NormalMove.fromUci).toList();
    presentation.observe(moves: capture, playerSide: Side.white);
    expect(presentation.reaction, OpponentReaction.surprised);
    expect(audio.sounds, isEmpty);
    await tester.pump(const Duration(milliseconds: 2200));
    expect(presentation.reaction, isNull);
    presentation.setSoundPreferences(enabled: true, volume: .4);
    presentation.observe(
        moves: [...capture, NormalMove.fromUci('d8d5')],
        playerSide: Side.white);
    await tester.pump();
    expect(audio.sounds, [AnimalSound.happy]);
    expect(audio.volume, .4);
    presentation.setActive(false);
    await tester.pump();
    expect(audio.playing, isFalse);
    expect(presentation.reaction, isNull);
    final revision = presentation.revision;
    presentation.observe(
        moves: [...capture, NormalMove.fromUci('d8d5')],
        playerSide: Side.white,
        result: OpponentResult.opponentWon);
    presentation.setActive(true);
    await tester.pump(const Duration(seconds: 3));
    expect(presentation.revision, revision,
        reason: 'background events are consumed, not replayed on resume');
  });

  testWidgets(
      'reset invalidates the old expression timer and dispose stops sound',
      (tester) async {
    final audio = _RecordingAudio();
    final presentation = OpponentPresentation(
        animalId: 'bee',
        audio: audio,
        initialPosition:
            Chess.fromSetup(Setup.parseFen('7k/P7/8/8/8/8/8/4K3 w - - 0 1')));
    presentation.setSoundPreferences(enabled: true, volume: .3);
    presentation
        .observe(moves: [NormalMove.fromUci('a7a8q')], playerSide: Side.white);
    await tester.pump(const Duration(seconds: 1));
    presentation.reset();
    presentation
        .observe(moves: [NormalMove.fromUci('a7a8q')], playerSide: Side.white);
    await tester.pump(const Duration(milliseconds: 1300));
    expect(presentation.reaction, OpponentReaction.furious);
    presentation.dispose();
    await tester.pump(const Duration(seconds: 3));
    expect(audio.disposed, isTrue);
    expect(audio.playing, isFalse);
  });

  test('a checking capture produces one check reaction, not several effects',
      () {
    final presentation = OpponentPresentation(animalId: 'bee');
    addTearDown(presentation.dispose);
    final setup = ['e2e4', 'e7e5', 'g1f3', 'b8c6', 'f1c4', 'f8c5']
        .map(NormalMove.fromUci)
        .toList();
    presentation.observe(moves: setup, playerSide: Side.white, replay: true);
    presentation.observe(
        moves: [...setup, NormalMove.fromUci('c4f7')], playerSide: Side.white);
    expect(presentation.reaction, OpponentReaction.check);
    expect(presentation.revision, 1);
  });
}

class _RecordingAudio implements ReactionAudio {
  final sounds = <AnimalSound>[];
  bool playing = false, disposed = false;
  double? volume;
  @override
  Future<void> play(AnimalSound sound, {required double volume}) async {
    sounds.add(sound);
    playing = true;
    this.volume = volume;
  }

  @override
  Future<void> stop() async {
    playing = false;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
    playing = false;
  }
}
