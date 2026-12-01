import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../l10n/app_localizations.dart';
import '../../model/bot/bot_character.dart';
import '../../model/bot/bot_reaction.dart';
import '../../model/game/opponent_presentation.dart';
import '../../utils/bot_l10n.dart';
import 'opponent_effects_scope.dart';

export '../../model/bot/bot_reaction.dart';

/// The approved portrait animation, confined to the existing gameplay slot.
/// Game events, sound ownership and expression lifetime live in [presentation].
class BotCharacterAvatar extends StatefulWidget {
  const BotCharacterAvatar(
      {super.key,
      required this.character,
      required this.presentation,
      this.isThinking = false,
      this.size = 64});
  final BotCharacter character;
  final OpponentPresentation presentation;
  final bool isThinking;
  final double size;

  @override
  State<BotCharacterAvatar> createState() => _BotCharacterAvatarState();
}

class _BotCharacterAvatarState extends State<BotCharacterAvatar>
    with TickerProviderStateMixin {
  late final _idle =
      AnimationController(vsync: this, duration: const Duration(seconds: 5));
  late final _reaction = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 850));
  late int _seenRevision;
  bool _environmentMotion = false;
  bool _canAnimate = false;
  bool _motion = false;
  int? _pendingAnimationRevision;
  int _pixels = 64;
  String? _precacheKey;

  @override
  void initState() {
    super.initState();
    _seenRevision = widget.presentation.revision;
    widget.presentation.addListener(_presentationChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Keep compatibility with Flutter versions preceding TickerMode.valuesOf.
    // ignore: deprecated_member_use
    final tickersEnabled = TickerMode.of(context);
    _canAnimate = !OpponentEffectsScope.reduceMotionOf(context) &&
        tickersEnabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _environmentMotion =
        OpponentEffectsScope.motionEnabledOf(context) && _canAnimate;
    _pixels = (widget.size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(1, 1024);
    _syncMotion();
    _precache();
  }

  @override
  void didUpdateWidget(covariant BotCharacterAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.presentation != widget.presentation) {
      oldWidget.presentation.removeListener(_presentationChanged);
      widget.presentation.addListener(_presentationChanged);
      _seenRevision = widget.presentation.revision;
      _pendingAnimationRevision = null;
      _reaction.reset();
    }
    if (oldWidget.character != widget.character ||
        oldWidget.size != widget.size) {
      _pixels = (widget.size * MediaQuery.devicePixelRatioOf(context))
          .round()
          .clamp(1, 1024);
      _precache();
    }
    _syncMotion();
  }

  void _precache() {
    final key = '${widget.character.id}:$_pixels';
    if (_precacheKey == key) return;
    _precacheKey = key;
    // Only the selected animal, decoded at the display size. Static neutral art
    // remains the fallback for an unavailable expression.
    for (final emotion in [null, ...BotReaction.values]) {
      precacheImage(
        ResizeImage.resizeIfNeeded(_pixels, _pixels,
            AssetImage(widget.character.emotionAsset(emotion))),
        context,
        onError: (_, __) {},
      );
    }
  }

  void _syncMotion() {
    if (!_canAnimate || !widget.presentation.active) {
      _pendingAnimationRevision = null;
    }
    final enabled = _environmentMotion && widget.presentation.active;
    if (_motion == enabled) return;
    _motion = enabled;
    if (enabled) {
      _idle.repeat();
      // Board callbacks can commit a move before the pointer-up rebuild. Defer
      // that new reaction until release, but never replay hidden/reduced motion.
      if (_pendingAnimationRevision == widget.presentation.revision &&
          widget.presentation.reaction != null) {
        _reaction.forward(from: 0);
      }
      _pendingAnimationRevision = null;
    } else {
      _idle.stop();
      _reaction.reset();
    }
  }

  void _presentationChanged() {
    if (!mounted) return;
    _syncMotion();
    if (_seenRevision != widget.presentation.revision) {
      _seenRevision = widget.presentation.revision;
      if (_motion && widget.presentation.reaction != null) {
        _reaction.forward(from: 0);
      } else if (_canAnimate && widget.presentation.active) {
        _pendingAnimationRevision = _seenRevision;
      }
    }
    if (widget.presentation.reaction == null) _pendingAnimationRevision = null;
    setState(() {});
  }

  @override
  void dispose() {
    widget.presentation.removeListener(_presentationChanged);
    _idle.dispose();
    _reaction.dispose();
    super.dispose();
  }

  Widget _image(BotReaction? emotion, {bool fallback = false}) => Image.asset(
        widget.character.emotionAsset(emotion),
        key: ValueKey('${widget.character.id}:${emotion?.name}'),
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        cacheWidth: _pixels,
        cacheHeight: _pixels,
        errorBuilder: (_, __, ___) => fallback
            ? Center(
                child: Text(widget.character.emoji,
                    style: TextStyle(fontSize: widget.size * .6)))
            : _image(null, fallback: true),
      );

  @override
  Widget build(BuildContext context) {
    final reaction = widget.presentation.reaction;
    final emotion = reaction?.emotion;
    final thinking = widget.isThinking && reaction == null;
    final l = AppLocalizations.of(context);
    final label = thinking
        ? l.animalReactionThinking
        : switch (emotion) {
            BotReaction.happy => l.animalReactionHappy,
            BotReaction.sad => l.animalReactionSad,
            BotReaction.scared => l.animalReactionSurprised,
            BotReaction.furious => l.animalReactionFurious,
            null => l.animalReactionReady,
          };
    final portrait = ClipOval(
        child: AnimatedSwitcher(
      key: ValueKey(_motion),
      duration: Duration(milliseconds: _motion ? 170 : 0),
      child: _image(emotion),
    ));
    return Semantics(
      image: true,
      label: '${localizedBotName(l, widget.character)}, $label',
      excludeSemantics: true,
      child: RepaintBoundary(
          child: SizedBox.square(
        dimension: widget.size,
        child: ClipRect(
            child: AnimatedBuilder(
          animation: Listenable.merge([_idle, _reaction]),
          child: portrait,
          builder: (context, child) {
            final t = _motion ? _idle.value : 0.0;
            final r = _motion ? _reaction.value : 0.0;
            final envelope = math.sin(r * math.pi);
            final spring = math.sin(r * math.pi * 3) * (1 - r);
            final flyer = [
              BotCharacter.bee,
              BotCharacter.butterfly,
              BotCharacter.hummingbird
            ].contains(widget.character);
            final hopper = [BotCharacter.rabbit, BotCharacter.kangaroo]
                .contains(widget.character);
            final idle =
                _motion ? math.sin(t * math.pi * 2) * (flyer ? 1.3 : .45) : 0.0;
            final happy = reaction?.isPositive ?? false;
            final furious = reaction == OpponentReaction.furious;
            final surprised = emotion == BotReaction.scared;
            final dx = furious ? math.sin(r * math.pi * 6) * (1 - r) * 3 : 0.0;
            final dy = idle +
                (happy
                    ? -spring.abs() * (hopper ? 6 : 3)
                    : emotion == BotReaction.sad
                        ? envelope * 2.5
                        : 0);
            final tilt = furious
                ? spring * .06
                : thinking
                    ? math.sin(t * math.pi * 2) * .055
                    : happy
                        ? spring * .07
                        : surprised
                            ? -envelope * .065
                            : 0.0;
            final scale = 1.0 +
                (surprised
                    ? envelope * .07
                    : happy
                        ? envelope * .04
                        : 0.0);
            return Stack(children: [
              Positioned.fill(
                  child: Transform.translate(
                      offset: Offset(dx, dy),
                      child: Transform.rotate(
                          angle: tilt,
                          child: Transform.scale(scale: scale, child: child)))),
              if (_motion && happy && r > 0 && r < 1)
                Positioned.fill(
                    child: IgnorePointer(
                        child: CustomPaint(painter: _AvatarSparkles(r)))),
              if (thinking)
                Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 4),
                      decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.green.shade200)),
                      child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: List.generate(
                              3,
                              (i) => Padding(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 1),
                                    child: Transform.translate(
                                        offset: Offset(
                                            0,
                                            _motion
                                                ? -math.max(
                                                        0,
                                                        math.sin(
                                                            t * math.pi * 8 -
                                                                i)) *
                                                    2
                                                : 0),
                                        child: Container(
                                            width: 3,
                                            height: 3,
                                            decoration: const BoxDecoration(
                                                color: Color(0xFF388E3C),
                                                shape: BoxShape.circle))),
                                  ))),
                    )),
            ]);
          },
        )),
      )),
    );
  }
}

class _AvatarSparkles extends CustomPainter {
  const _AvatarSparkles(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFF6B93B).withValues(alpha: (1 - progress) * .9);
    for (var i = 0; i < 6; i++) {
      final angle = i * math.pi / 3 - .4;
      final radius = size.width * (.34 + .14 * progress);
      final center = Offset(size.width / 2 + math.cos(angle) * radius,
          size.height / 2 + math.sin(angle) * radius);
      final r = size.width * .05 * (1 - progress);
      final path = Path()
        ..moveTo(center.dx, center.dy - r)
        ..lineTo(center.dx + r * .35, center.dy - r * .35)
        ..lineTo(center.dx + r, center.dy)
        ..lineTo(center.dx + r * .35, center.dy + r * .35)
        ..lineTo(center.dx, center.dy + r)
        ..lineTo(center.dx - r * .35, center.dy + r * .35)
        ..lineTo(center.dx - r, center.dy)
        ..lineTo(center.dx - r * .35, center.dy - r * .35)
        ..close();
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _AvatarSparkles oldDelegate) =>
      progress != oldDelegate.progress;
}
