// Manual review harness: renders PRODUCTION widgets with local chess fixtures.
// No credentials, accounts, Lichess requests or production route changes.
// flutter run -d chrome --wasm -t test/support/animal_gameplay_review.dart --web-port 8092
import 'package:chesspals/l10n/app_localizations.dart';
import 'package:chesspals/src/model/auth/lichess_account.dart';
import 'package:chesspals/src/model/bot/bot_character.dart';
import 'package:chesspals/src/model/game/bot_game_controller.dart';
import 'package:chesspals/src/styles/theme.dart';
import 'package:chesspals/src/view/game/opponent_effects_scope.dart';
import 'package:chesspals/src/view/kid/bot_game_screen.dart';
import 'package:chesspals/src/view/settings/settings_screen.dart';
import 'package:dartchess/dartchess.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

void main() {
  runApp(ProviderScope(
      overrides: [accountProvider.overrideWith(_NoAccount.new)],
      child: const _ReviewApp()));
}

class _NoAccount extends AccountNotifier {
  @override
  Future<LichessAccount?> build() async => null;
}

class _FixtureGame extends BotGameNotifier {
  _FixtureGame(this.promotion) : super(1);
  final bool promotion;
  @override
  Future<BotGameState> build() async {
    final initial = await super.build();
    if (!promotion) return initial;
    final moves = 'a2a4 h7h5 a4a5 h5h4 a5a6 h4h3 a6b7 h3g2'
        .split(' ')
        .map(NormalMove.fromUci)
        .toList();
    Position position = Chess.initial;
    for (final move in moves) {
      position = position.play(move);
    }
    return BotGameState(
        position: position, status: GameStatus.playing, moveHistory: moves);
  }
}

class _ReviewApp extends StatefulWidget {
  const _ReviewApp();
  @override
  State<_ReviewApp> createState() => _ReviewAppState();
}

class _ReviewAppState extends State<_ReviewApp> {
  int _animal = 0, _scene = 0;
  bool _toolbarReady = false;

  @override
  void initState() {
    super.initState();
    // Flutter web can request initial focus before the first layout. Keep the
    // review-only controls out of focus traversal until that layout completes.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _toolbarReady = true);
    });
  }

  late final _router = GoRouter(initialLocation: '/bot/game/1', observers: [
    animalGameRouteObserver
  ], routes: [
    GoRoute(path: '/bot', redirect: (_, __) => '/bot/game/1'),
    GoRoute(path: '/analysis', redirect: (_, __) => '/bot/game/1'),
    GoRoute(path: '/settings', builder: (_, __) => const SettingsScreen()),
    GoRoute(
        path: '/bot/game/:level',
        builder: (_, state) => ProviderScope(
              key: ValueKey(state.uri.toString()),
              overrides: [
                botGameProvider(1).overrideWith(() => _FixtureGame(
                    state.uri.queryParameters['scene'] == 'promotion'))
              ],
              child: BotGameScreen(
                  level: 1,
                  characterIndex:
                      int.tryParse(state.uri.queryParameters['animal'] ?? '') ??
                          0),
            )),
  ]);

  void _load(bool promotion) {
    _scene++;
    _router.go(
        '/bot/game/1?animal=$_animal&scene=${promotion ? 'promotion' : 'initial'}&revision=$_scene');
  }

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        debugShowCheckedModeBanner: false,
        routerConfig: _router,
        theme: ChessPalsTheme.light,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => Column(children: [
          if (_toolbarReady)
            Material(
                color: const Color(0xFFE9EDE6),
                child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 6),
                      child: Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            const Text('REVIEW ONLY',
                                style: TextStyle(
                                    fontSize: 11, fontWeight: FontWeight.bold)),
                            DropdownButton<int>(
                                value: _animal,
                                items: [
                                  for (var i = 0;
                                      i < BotCharacter.values.length;
                                      i++)
                                    DropdownMenuItem(
                                        value: i,
                                        child: Text(BotCharacter.values[i].name,
                                            style:
                                                const TextStyle(fontSize: 12)))
                                ],
                                onChanged: (value) {
                                  setState(() => _animal = value!);
                                  _load(true);
                                }),
                            TextButton(
                                onPressed: () => _load(true),
                                child: const Text('Promotion scene')),
                            TextButton(
                                onPressed: () => _load(false),
                                child: const Text('New game')),
                            TextButton(
                                onPressed: () => _router.push('/settings'),
                                child: const Text('Settings')),
                          ]),
                    ))),
          Expanded(child: child!),
        ]),
      );
}
