// THROWAWAY, local-only gameplay animal experiment. Never imported by main.dart.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'src/styles/theme.dart';
import 'src/view/kid/animation_prototype_screen.dart';

void main() => runApp(const AnimalPrototypeApp());

class AnimalPrototypeApp extends StatefulWidget {
  const AnimalPrototypeApp({super.key});
  @override
  State<AnimalPrototypeApp> createState() => _AnimalPrototypeAppState();
}

class _AnimalPrototypeAppState extends State<AnimalPrototypeApp> {
  late final _router = GoRouter(initialLocation: '/bot/game/1', routes: [
    GoRoute(path: '/', redirect: (_, __) => '/bot/game/1'),
    GoRoute(
        path: '/bot/game/:level',
        builder: (context, state) => AnimalGameplayPrototype(
              initialCharacter: state.uri.queryParameters['animal'] ?? 'bee',
            )),
  ]);
  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'ChessPals · Opponent animal POC',
        debugShowCheckedModeBanner: false,
        theme: ChessPalsTheme.light,
        routerConfig: _router,
      );
}
