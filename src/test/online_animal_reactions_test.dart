import 'dart:async';
import 'package:chessground/chessground.dart';
import 'package:chesspals/l10n/app_localizations.dart';
import 'package:chesspals/src/model/auth/lichess_account.dart';
import 'package:chesspals/src/model/game/opponent_presentation.dart';
import 'package:chesspals/src/network/lichess_client.dart';
import 'package:chesspals/src/view/game/bot_reaction.dart';
import 'package:chesspals/src/view/game/online_game_screen.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Client extends Mock implements LichessClient {}

class _NoAccount extends AccountNotifier {
  @override
  Future<LichessAccount?> build() async => null;
}

const _beforePromotion = 'a2a4 h7h5 a4a5 h5h4 a5a6 h4h3 a6b7 h3g2';
const _promotion = '$_beforePromotion b7a8q';
const _reply = '$_promotion g2h1q';

void main() {
  late _Client client;
  late StreamController<Map<String, dynamic>> stream;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    client = _Client();
    stream = StreamController<Map<String, dynamic>>.broadcast(sync: true);
    when(() => client.streamGame('test-game')).thenAnswer((_) => stream.stream);
    when(() => client.makeMove(any(), any())).thenAnswer((_) async {});
  });

  Future<void> start(WidgetTester tester,
      {bool animal = true, String moves = _beforePromotion}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(ProviderScope(
      overrides: [accountProvider.overrideWith(_NoAccount.new)],
      child: MaterialApp(
        localizationsDelegates: const [AppLocalizations.delegate],
        locale: const Locale('en'),
        home: OnlineGameScreen(
            gameId: 'test-game',
            playerSide: 'white',
            characterIndex: animal ? 0 : null,
            client: client),
      ),
    ));
    stream.add({
      'type': 'gameFull',
      'state': {'moves': moves, 'status': 'started'}
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await stream.close();
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  }

  OpponentPresentation presentation(WidgetTester tester) => tester
      .widget<BotCharacterAvatar>(find.byType(BotCharacterAvatar))
      .presentation;
  Chessboard board(WidgetTester tester) =>
      tester.widget<Chessboard>(find.byType(Chessboard));

  testWidgets(
      'optimistic promotion waits for confirmation and clock echoes do not replay it',
      (tester) async {
    final response = Completer<void>();
    when(() => client.makeMove('test-game', 'b7a8q'))
        .thenAnswer((_) => response.future);
    await start(tester);
    expect(presentation(tester).reaction, isNull,
        reason: 'initial history is silent');
    board(tester).game!.onMove(NormalMove.fromUci('b7a8q'));
    await tester.pump();
    expect(presentation(tester).reaction, isNull,
        reason: 'HTTP/stream not confirmed yet');
    final optimisticFen = board(tester).fen;
    stream.add(
        {'type': 'gameState', 'moves': _beforePromotion, 'status': 'started'});
    await tester.pump();
    expect(board(tester).fen, optimisticFen,
        reason: 'stale clock echo cannot undo pending move');
    stream.add({'type': 'gameState', 'moves': _promotion, 'status': 'started'});
    await tester.pump();
    expect(presentation(tester).reaction, OpponentReaction.furious);
    final revision = presentation(tester).revision;
    response.completeError(
        StateError('HTTP response lost, stream already confirmed'));
    await tester.pump();
    expect(board(tester).fen, optimisticFen);
    stream.add({'type': 'gameState', 'moves': _promotion, 'status': 'started'});
    await tester.pump();
    expect(presentation(tester).revision, revision);
    await finish(tester);
  });

  testWidgets(
      'failed promotion rolls back the board and never smiles or plays a reaction',
      (tester) async {
    final response = Completer<void>();
    when(() => client.makeMove('test-game', 'b7a8q'))
        .thenAnswer((_) => response.future);
    await start(tester);
    final before = board(tester).fen;
    board(tester).game!.onMove(NormalMove.fromUci('b7a8q'));
    await tester.pump();
    response.completeError(StateError('Rejected move'));
    await tester.pump();
    expect(board(tester).fen, before);
    expect(presentation(tester).revision, 0);
    expect(presentation(tester).reaction, isNull);
    await finish(tester);
  });

  testWidgets(
      'batched child/bot moves show furious before the delayed bot reaction',
      (tester) async {
    final response = Completer<void>();
    when(() => client.makeMove('test-game', 'b7a8q'))
        .thenAnswer((_) => response.future);
    await start(tester);
    board(tester).game!.onMove(NormalMove.fromUci('b7a8q'));
    await tester.pump();
    final childFen = board(tester).fen;
    stream.add({'type': 'gameState', 'moves': _reply, 'status': 'started'});
    await tester.pump();
    expect(presentation(tester).reaction, OpponentReaction.furious);
    expect(board(tester).fen, childFen);
    response.completeError(
        StateError('HTTP lost after batched stream confirmation'));
    await tester.pump();
    expect(board(tester).fen, childFen,
        reason: 'confirmed child move cannot roll back during bot delay');
    await tester.pump(const Duration(seconds: 1));
    // Older clock/player echo must not cancel or restart the reveal timer.
    stream.add({'type': 'gameState', 'moves': _promotion, 'status': 'started'});
    stream.add({'type': 'gameState', 'moves': _reply, 'status': 'started'});
    await tester.pump(const Duration(milliseconds: 2100));
    expect(presentation(tester).reaction, OpponentReaction.happy);
    expect(board(tester).fen, isNot(childFen));
    expect(presentation(tester).revision, 2);
    await finish(tester);
  });

  testWidgets('reconnecting with a promoted position is silent',
      (tester) async {
    await start(tester, moves: _promotion);
    expect(presentation(tester).revision, 0);
    stream.add({
      'type': 'gameFull',
      'state': {'moves': _promotion, 'status': 'started'}
    });
    await tester.pump();
    expect(presentation(tester).reaction, isNull);
    expect(presentation(tester).revision, 0);
    await finish(tester);
  });

  testWidgets(
      'an authoritative takeback rebases silently and the next promotion reacts again',
      (tester) async {
    await start(tester, moves: _promotion);
    final promotedFen = board(tester).fen;
    stream.add(
        {'type': 'gameState', 'moves': _beforePromotion, 'status': 'started'});
    await tester.pump();
    expect(board(tester).fen, isNot(promotedFen));
    expect(presentation(tester).reaction, isNull);
    expect(presentation(tester).revision, 0);
    stream.add({'type': 'gameState', 'moves': _promotion, 'status': 'started'});
    await tester.pump();
    expect(presentation(tester).reaction, OpponentReaction.furious);
    expect(presentation(tester).revision, 1);
    await finish(tester);
  });

  testWidgets('human games never create an animal presentation',
      (tester) async {
    await start(tester, animal: false);
    stream.add({'type': 'gameState', 'moves': _promotion, 'status': 'started'});
    await tester.pump();
    expect(find.byType(BotCharacterAvatar), findsNothing);
    await finish(tester);
  });
}
