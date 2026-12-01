import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../model/game/opponent_presentation.dart';
import '../../model/settings/animal_reaction_preferences.dart';
import '../../service/animal_motion_preference.dart'
    if (dart.library.js_interop) '../../service/animal_motion_preference_web.dart';

/// Page navigation suspends animal audio; result dialogs may still finish a
/// short result cue. The avatar separately stops ticking behind any modal.
final animalGameRouteObserver = RouteObserver<PageRoute<dynamic>>();

class OpponentEffectsScope extends ConsumerStatefulWidget {
  const OpponentEffectsScope(
      {super.key, required this.presentation, required this.child});
  final OpponentPresentation presentation;
  final Widget child;

  static bool reduceMotionOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_AnimalEffects>()
          ?.reduceMotion ??
      (MediaQuery.maybeOf(context)?.disableAnimations ?? false);

  static bool motionEnabledOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_AnimalEffects>()
          ?.motionEnabled ??
      !(MediaQuery.maybeOf(context)?.disableAnimations ?? false);

  @override
  ConsumerState<OpponentEffectsScope> createState() =>
      _OpponentEffectsScopeState();
}

class _OpponentEffectsScopeState extends ConsumerState<OpponentEffectsScope>
    with WidgetsBindingObserver, RouteAware {
  final _platformMotion = AnimalMotionPreference();
  final _pointers = <int>{};
  PageRoute<dynamic>? _route;
  bool _pageVisible = true;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _platformMotion.addListener(_motionChanged);
    _foreground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    _updateActivity();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route is PageRoute<dynamic> && route != _route) {
      animalGameRouteObserver.unsubscribe(this);
      _route = route;
      animalGameRouteObserver.subscribe(this, route);
    }
  }

  @override
  void didUpdateWidget(covariant OpponentEffectsScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.presentation != widget.presentation) _updateActivity();
  }

  void _motionChanged() {
    if (mounted) setState(() {});
  }

  void _updateActivity() =>
      widget.presentation.setActive(_foreground && _pageVisible);
  void _visible(bool visible) {
    if (!mounted) return;
    setState(() {
      _pageVisible = visible;
      _pointers.clear();
    });
    _updateActivity();
  }

  @override
  void didPushNext() => _visible(false);
  @override
  void didPopNext() => _visible(true);
  @override
  void didPop() => _visible(false);

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() {
      _foreground = state == AppLifecycleState.resumed;
      _pointers.clear();
    });
    _updateActivity();
  }

  @override
  void dispose() {
    animalGameRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _platformMotion.removeListener(_motionChanged);
    _platformMotion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preferences = ref.watch(animalReactionPreferencesProvider);
    widget.presentation.setSoundPreferences(
        enabled: preferences.soundEnabled, volume: preferences.volume);
    final reduced = preferences.reduceMotion ||
        _platformMotion.value ||
        MediaQuery.disableAnimationsOf(context);
    return _AnimalEffects(
      reduceMotion: reduced,
      motionEnabled:
          !reduced && _foreground && _pageVisible && _pointers.isEmpty,
      child: Listener(
        // Pause decorative motion while the child holds/drags a piece. This
        // listener never participates in the gesture arena or blocks the board.
        onPointerDown: (e) => setState(() => _pointers.add(e.pointer)),
        onPointerUp: (e) => setState(() => _pointers.remove(e.pointer)),
        onPointerCancel: (e) => setState(() => _pointers.remove(e.pointer)),
        child: widget.child,
      ),
    );
  }
}

class _AnimalEffects extends InheritedWidget {
  const _AnimalEffects(
      {required this.reduceMotion,
      required this.motionEnabled,
      required super.child});
  final bool reduceMotion, motionEnabled;
  @override
  bool updateShouldNotify(_AnimalEffects oldWidget) =>
      reduceMotion != oldWidget.reduceMotion ||
      motionEnabled != oldWidget.motionEnabled;
}
