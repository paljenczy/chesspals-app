import 'package:chesspals/src/model/game/bot_game_controller.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
      'new game cancels the old bot reply and cannot react in the new game',
      (tester) async {
    final container = ProviderContainer();
    final subscription = container.listen(botGameProvider(1), (_, __) {});
    await tester.pump();
    final controller = container.read(botGameProvider(1).notifier);
    await controller.onMove(NormalMove.fromUci('e2e4'));
    await tester.pump(const Duration(seconds: 1));
    controller.newGame();
    await tester.pump(const Duration(seconds: 3));
    expect(container.read(botGameProvider(1)).value!.fen, Chess.initial.fen);
    subscription.close();
    container.dispose();
  });

  testWidgets('disposing a game cancels its pending reply', (tester) async {
    final container = ProviderContainer();
    container.listen(botGameProvider(1), (_, __) {});
    await tester.pump();
    await container
        .read(botGameProvider(1).notifier)
        .onMove(NormalMove.fromUci('e2e4'));
    container.dispose();
    await tester.pump(const Duration(seconds: 4));
    expect(tester.takeException(), isNull);
  });
}
