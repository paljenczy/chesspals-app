import 'package:chesspals/l10n/app_localizations.dart';
import 'package:chesspals/src/model/bot/bot_character.dart';
import 'package:chesspals/src/model/game/opponent_presentation.dart';
import 'package:chesspals/src/view/game/bot_reaction.dart';
import 'package:chesspals/src/view/game/opponent_effects_scope.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget app(OpponentPresentation presentation, {bool reduced = false}) =>
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: const [AppLocalizations.delegate],
          locale: const Locale('en'),
          navigatorObservers: [animalGameRouteObserver],
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: OpponentEffectsScope(
              presentation: presentation,
              child: Scaffold(
                  body: Center(
                      child: BotCharacterAvatar(
                character: BotCharacter.bee,
                presentation: presentation,
                size: 64,
              ))),
            ),
          ),
        ),
      );

  testWidgets(
      'promotion renders furious artwork in the existing 64px avatar slot',
      (tester) async {
    final presentation = OpponentPresentation(
        animalId: 'bee',
        initialPosition:
            Chess.fromSetup(Setup.parseFen('7k/P7/8/8/8/8/8/4K3 w - - 0 1')));
    addTearDown(presentation.dispose);
    await tester.pumpWidget(app(presentation));
    presentation
        .observe(moves: [NormalMove.fromUci('a7a8q')], playerSide: Side.white);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final image =
        tester.widget<Image>(find.byKey(const ValueKey('bee:furious')));
    final provider = image.image is ResizeImage
        ? (image.image as ResizeImage).imageProvider
        : image.image;
    expect((provider as AssetImage).assetName,
        'assets/bot_avatars/bee/furious.png');
    expect(tester.getSize(find.byType(BotCharacterAvatar)), const Size(64, 64));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    presentation.dispose();
  });

  testWidgets(
      'system reduced motion keeps the furious face without decorative tickers',
      (tester) async {
    final presentation = OpponentPresentation(
        animalId: 'bee',
        initialPosition:
            Chess.fromSetup(Setup.parseFen('7k/P7/8/8/8/8/8/4K3 w - - 0 1')));
    addTearDown(presentation.dispose);
    await tester.pumpWidget(app(presentation, reduced: true));
    presentation
        .observe(moves: [NormalMove.fromUci('a7a8q')], playerSide: Side.white);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('bee:furious')), findsOneWidget);
    expect(
        OpponentEffectsScope.reduceMotionOf(
            tester.element(find.byType(BotCharacterAvatar))),
        isTrue);
    final stillFrame = _avatarTransforms(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(_avatarTransforms(tester), stillFrame);
    await tester.pumpWidget(const SizedBox());
    presentation.dispose();
  });

  testWidgets(
      'page navigation pauses effects and returning does not replay them',
      (tester) async {
    final presentation = OpponentPresentation(animalId: 'bee');
    addTearDown(presentation.dispose);
    await tester.pumpWidget(app(presentation));
    presentation.observe(
        moves: ['e2e4', 'd7d5', 'e4d5'].map(NormalMove.fromUci).toList(),
        playerSide: Side.white);
    await tester.pump();
    final navigator =
        Navigator.of(tester.element(find.byType(BotCharacterAvatar)));
    navigator.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Settings page'))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(presentation.active, isFalse);
    expect(presentation.reaction, isNull);
    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(presentation.active, isTrue);
    expect(presentation.reaction, isNull);
    await tester.pumpWidget(const SizedBox());
    presentation.dispose();
  });

  testWidgets(
      'holding a pointer pauses decorative motion without disabling presentation',
      (tester) async {
    final presentation = OpponentPresentation(animalId: 'bee');
    addTearDown(presentation.dispose);
    await tester.pumpWidget(app(presentation));
    await tester.pump(const Duration(milliseconds: 200));
    final gesture = await tester
        .startGesture(tester.getCenter(find.byType(BotCharacterAvatar)));
    await tester.pump();
    expect(presentation.active, isTrue);
    expect(
        OpponentEffectsScope.motionEnabledOf(
            tester.element(find.byType(BotCharacterAvatar))),
        isFalse);
    final stillFrame = _avatarTransforms(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(_avatarTransforms(tester), stillFrame);
    await gesture.up();
    await tester.pump();
    expect(
        OpponentEffectsScope.motionEnabledOf(
            tester.element(find.byType(BotCharacterAvatar))),
        isTrue);
    await tester.pumpWidget(const SizedBox());
    presentation.dispose();
  });

  testWidgets(
      'a move committed during pointer release still animates after the hold ends',
      (tester) async {
    final presentation = OpponentPresentation(
        animalId: 'bee',
        initialPosition:
            Chess.fromSetup(Setup.parseFen('7k/P7/8/8/8/8/8/4K3 w - - 0 1')));
    addTearDown(presentation.dispose);
    await tester.pumpWidget(app(presentation));
    final gesture = await tester
        .startGesture(tester.getCenter(find.byType(BotCharacterAvatar)));
    await tester.pump();
    presentation
        .observe(moves: [NormalMove.fromUci('a7a8q')], playerSide: Side.white);
    await tester.pump();
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    final transform = tester
        .widgetList<Transform>(find.descendant(
            of: find.byType(BotCharacterAvatar),
            matching: find.byType(Transform)))
        .first;
    expect(transform.transform.getTranslation().x.abs(), greaterThan(.1),
        reason:
            'the furious horizontal wobble must not be lost while interaction is paused');
    await tester.pumpWidget(const SizedBox());
    presentation.dispose();
  });

  testWidgets(
      'background/resume cancels presentation rather than replaying a reaction',
      (tester) async {
    final presentation = OpponentPresentation(animalId: 'bee');
    addTearDown(presentation.dispose);
    await tester.pumpWidget(app(presentation));
    presentation.observe(
        moves: ['e2e4', 'd7d5', 'e4d5'].map(NormalMove.fromUci).toList(),
        playerSide: Side.white);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(presentation.active, isFalse);
    expect(presentation.reaction, isNull);
    final stillFrame = _avatarTransforms(tester);
    await tester.pump(const Duration(milliseconds: 500));
    expect(_avatarTransforms(tester), stillFrame);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(presentation.active, isTrue);
    expect(presentation.reaction, isNull);
    await tester.pumpWidget(const SizedBox());
    presentation.dispose();
  });
}

List<List<double>> _avatarTransforms(WidgetTester tester) => tester
    .widgetList<Transform>(
      find.descendant(
          of: find.byType(BotCharacterAvatar),
          matching: find.byType(Transform)),
    )
    .map((widget) => widget.transform.storage.toList())
    .toList();
