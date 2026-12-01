// THROWAWAY: animate the EXISTING animal portraits, within the existing slot.
// Flat PNGs cannot provide independently articulated eyes, wings, or ears.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../model/bot/bot_character.dart';
import '../game/bot_reaction.dart';

class AnimalAvatarPrototype extends StatefulWidget {
  const AnimalAvatarPrototype(
      {super.key,
      required this.character,
      required this.mood,
      required this.event,
      required this.motion,
      this.thinking = false,
      this.intensity = 1,
      this.size = 64});
  final BotCharacter character;
  final String mood;
  final int event;
  final bool motion, thinking;
  final double intensity, size;

  @override
  State<AnimalAvatarPrototype> createState() => _AnimalAvatarPrototypeState();
}

class _AnimalAvatarPrototypeState extends State<AnimalAvatarPrototype>
    with TickerProviderStateMixin {
  late final _idle =
      AnimationController(vsync: this, duration: const Duration(seconds: 5));
  late final _reaction = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 850));

  @override
  void initState() {
    super.initState();
    if (widget.motion) _idle.repeat();
  }

  @override
  void didUpdateWidget(covariant AnimalAvatarPrototype old) {
    super.didUpdateWidget(old);
    if (old.motion != widget.motion) {
      if (widget.motion) {
        _idle.repeat();
      } else {
        _idle.stop();
        _reaction.reset();
      }
    }
    if (old.event != widget.event &&
        widget.motion &&
        widget.mood != 'neutral') {
      _reaction.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _idle.dispose();
    _reaction.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final emotion = switch (widget.mood) {
      'happy' || 'celebrate' => BotReaction.happy,
      'furious' => BotReaction.furious,
      'surprised' => BotReaction.scared,
      'disappointed' => BotReaction.sad,
      _ => null,
    };
    final portrait = ClipOval(
        child: AnimatedSwitcher(
      duration: Duration(milliseconds: widget.motion ? 170 : 0),
      child: Image.asset(
        widget.character.emotionAsset(emotion),
        key: ValueKey('${widget.character.id}:${emotion?.name}'),
        width: widget.size,
        height: widget.size,
        fit: BoxFit.cover,
        cacheWidth:
            (widget.size * MediaQuery.devicePixelRatioOf(context)).round(),
      ),
    ));
    return Semantics(
      image: true,
      label:
          '${widget.character.name}: ${widget.thinking ? 'thinking' : widget.mood}',
      child: RepaintBoundary(
          child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: Listenable.merge([_idle, _reaction]),
          child: portrait,
          builder: (context, child) {
            final t = widget.motion ? _idle.value : 0.0;
            final r = widget.motion ? _reaction.value : 0.0;
            final envelope = math.sin(r * math.pi);
            final spring = math.sin(r * math.pi * 3) * (1 - r);
            final flyer = [
              BotCharacter.bee,
              BotCharacter.butterfly,
              BotCharacter.hummingbird
            ].contains(widget.character);
            final hopper = [BotCharacter.rabbit, BotCharacter.kangaroo]
                .contains(widget.character);
            final strength = widget.intensity;
            final idle = widget.motion
                ? math.sin(t * math.pi * 2) * (flyer ? 1.3 : .45) * strength
                : 0.0;
            final happy = ['happy', 'celebrate'].contains(widget.mood);
            final furious = widget.mood == 'furious';
            // A brief frustrated wobble, not a happy hop or flashing tint.
            final dx = furious
                ? math.sin(r * math.pi * 6) * (1 - r) * 3 * strength
                : 0.0;
            final dy = idle +
                (happy
                    ? -spring.abs() * (hopper ? 6 : 3) * strength
                    : widget.mood == 'disappointed'
                        ? envelope * 2.5 * strength
                        : 0);
            final tilt = furious
                ? spring * .06 * strength
                : widget.thinking
                    ? math.sin(t * math.pi * 2) * .055 * strength
                    : happy
                        ? spring * .07 * strength
                        : widget.mood == 'surprised'
                            ? -envelope * .065 * strength
                            : 0.0;
            final scale = 1 +
                (widget.mood == 'surprised'
                        ? envelope * .07
                        : happy
                            ? envelope * .04
                            : 0) *
                    strength;
            return Stack(clipBehavior: Clip.none, children: [
              Positioned.fill(
                  child: Transform.translate(
                      offset: Offset(dx, dy),
                      child: Transform.rotate(
                          angle: tilt,
                          child: Transform.scale(scale: scale, child: child)))),
              if (widget.motion && happy && r > 0 && r < 1)
                Positioned.fill(
                    child: IgnorePointer(
                        child: CustomPaint(painter: _AvatarSparkles(r)))),
              if (widget.thinking)
                Positioned(
                    right: -2,
                    bottom: -2,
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
                                            widget.motion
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
        ),
      )),
    );
  }
}

class _AvatarSparkles extends CustomPainter {
  const _AvatarSparkles(this.progress);
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = const Color(0xFFF6B93B).withValues(alpha: (1 - progress) * .9);
    for (var i = 0; i < 6; i++) {
      final angle = i * math.pi / 3 - .4;
      final radius = size.width * (.39 + .21 * progress);
      final center = Offset(size.width / 2 + math.cos(angle) * radius,
          size.height / 2 + math.sin(angle) * radius);
      final r = (size.width * .05) * (1 - progress);
      final path = Path()
        ..moveTo(center.dx, center.dy - r)
        ..lineTo(center.dx + r * .4, center.dy - r * .3)
        ..lineTo(center.dx + r, center.dy)
        ..lineTo(center.dx + r * .3, center.dy + r * .3)
        ..lineTo(center.dx, center.dy + r)
        ..lineTo(center.dx - r * .3, center.dy + r * .3)
        ..lineTo(center.dx - r, center.dy)
        ..lineTo(center.dx - r * .3, center.dy - r * .3)
        ..close();
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _AvatarSparkles old) => progress != old.progress;
}
