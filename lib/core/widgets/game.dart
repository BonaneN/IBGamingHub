import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'shapes.dart';

/// A number that rolls up to its value (and rolls again when it changes).
class CountUp extends StatelessWidget {
  const CountUp(this.value, {super.key, this.style, this.prefix = '', this.duration = const Duration(milliseconds: 900)});
  final double value;
  final TextStyle? style;
  final String prefix;
  final Duration duration;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: value), duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration, curve: Curves.easeOutCubic,
        builder: (_, v, _) => Text('$prefix${fmt(v)}', style: num(style)),
      );
}

/// Fades and slides a child in after [delay]. Re-plays whenever [play] changes.
class Entrance extends StatefulWidget {
  const Entrance({super.key, required this.child, this.delay = Duration.zero, this.play = 0, this.dy = 22});
  final Widget child;
  final Duration delay;
  final int play;
  final double dy;
  @override
  State<Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<Entrance> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final Animation<double> _t = CurvedAnimation(parent: _c, curve: Curves.easeOutBack);

  @override
  void initState() {
    super.initState();
    _go();
  }

  Future<void> _go() async {
    _c.value = 0;
    if (widget.delay > Duration.zero) await Future<void>.delayed(widget.delay);
    if (mounted) _c.forward();
  }

  @override
  void didUpdateWidget(Entrance old) {
    super.didUpdateWidget(old);
    if (old.play != widget.play) _go();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context) ? widget.child : AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final o = Curves.easeOut.transform(_c.value.clamp(0, 1));
          return Opacity(opacity: o, child: Transform.translate(offset: Offset(0, (1 - _t.value) * widget.dy), child: child));
        },
        child: widget.child,
      );
}

/// A text field inside a game frame that lights up when focused.
class GameField extends StatefulWidget {
  const GameField({super.key, required this.field, this.glow});
  final Widget field;
  final Color? glow;
  @override
  State<GameField> createState() => _GameFieldState();
}

class _GameFieldState extends State<GameField> {
  bool _focus = false;
  @override
  Widget build(BuildContext context) {
    final c = widget.glow ?? context.brand.accent;
    return Focus(
      onFocusChange: (v) => setState(() => _focus = v),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 220), curve: Curves.easeOut,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: _focus ? [BoxShadow(color: c.withValues(alpha: .38), blurRadius: 18, spreadRadius: 1)] : const [],
        ),
        child: widget.field,
      ),
    );
  }
}

/// Thin progress bar that fills with a spring and a shine.
class XpBar extends StatelessWidget {
  const XpBar({super.key, required this.value, this.color, this.height = 12, this.track});
  final double value; // 0..1
  final Color? color;
  final double height;
  final Color? track;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.brand.t;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value.clamp(0, 1)), duration: const Duration(milliseconds: 900), curve: Curves.easeOutBack,
      builder: (_, v, _) => Container(
        height: height, width: double.infinity,
        decoration: BoxDecoration(color: track ?? Colors.black.withValues(alpha: .22), borderRadius: BorderRadius.circular(99)),
        child: FractionallySizedBox(
          alignment: Alignment.centerLeft, widthFactor: v.clamp(.0, 1.0),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: LinearGradient(colors: [Color.lerp(c, Colors.white, .35)!, c]),
              boxShadow: [BoxShadow(color: c.withValues(alpha: .5), blurRadius: 8)],
            ),
          ),
        ),
      ),
    );
  }
}

/// A flame-style streak badge.
class StreakBadge extends StatelessWidget {
  const StreakBadge(this.days, {super.key, this.onDark = false});
  final int days;
  final bool onDark;
  @override
  Widget build(BuildContext context) {
    final on = days > 0;
    final c = on ? const Color(0xFFFFA23A) : context.brand.muted;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: c.withValues(alpha: .16), borderRadius: BorderRadius.circular(99), border: Border.all(color: c.withValues(alpha: .5), width: 1.4)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        _Flicker(on: on, child: Icon(Icons.local_fire_department_rounded, size: 20, color: c)),
        const SizedBox(width: 3),
        Text('$days', style: num(TextStyle(color: onDark ? Colors.white : c, fontWeight: FontWeight.w900, fontSize: 16))),
      ]),
    );
  }
}

class _Flicker extends StatefulWidget {
  const _Flicker({required this.child, required this.on});
  final Widget child;
  final bool on;
  @override
  State<_Flicker> createState() => _FlickerState();
}

class _FlickerState extends State<_Flicker> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 900))..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.on
      ? AnimatedBuilder(animation: _c, builder: (_, child) => Transform.scale(scale: 1 + .12 * _c.value, child: child), child: widget.child)
      : widget.child;
}

/// Shapes burst out of the screen centre and fall away. Fire and forget.
void burstShapes(BuildContext context, {Offset? from}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  HapticFeedback.mediumImpact();
  late OverlayEntry entry;
  final size = MediaQuery.of(context).size;
  entry = OverlayEntry(builder: (_) => IgnorePointer(child: _Burst(origin: from ?? Offset(size.width / 2, size.height * .62), onDone: () => entry.remove())));
  overlay.insert(entry);
}

class _Burst extends StatefulWidget {
  const _Burst({required this.origin, required this.onDone});
  final Offset origin;
  final VoidCallback onDone;
  @override
  State<_Burst> createState() => _BurstState();
}

class _BurstState extends State<_Burst> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))
    ..forward().whenComplete(widget.onDone);
  final _rnd = math.Random();
  late final List<({double angle, double speed, String kind, double spin, double size})> _p = [
    for (var i = 0; i < 26; i++)
      (angle: _rnd.nextDouble() * math.pi * 2, speed: 140 + _rnd.nextDouble() * 260, kind: 'xots'[i % 4], spin: (_rnd.nextDouble() - .5) * 8, size: 18 + _rnd.nextDouble() * 14),
  ];

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) {
          final t = Curves.easeOutCubic.transform(_c.value);
          final fade = (1 - ((_c.value - .55) / .45)).clamp(0.0, 1.0);
          return Stack(children: [
            for (final p in _p)
              Positioned(
                left: widget.origin.dx + math.cos(p.angle) * p.speed * t - p.size / 2,
                top: widget.origin.dy + math.sin(p.angle) * p.speed * t + 260 * _c.value * _c.value - p.size / 2,
                child: Opacity(opacity: fade, child: Transform.rotate(angle: p.spin * _c.value, child: ShapeMark(p.kind, size: p.size, filled: true))),
              ),
          ]);
        },
      );
}

/// Slow drifting shapes for the lock screen backdrop.
class DriftingShapes extends StatefulWidget {
  const DriftingShapes({super.key});
  @override
  State<DriftingShapes> createState() => _DriftingShapesState();
}

class _DriftingShapesState extends State<DriftingShapes> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(seconds: 24))..repeat();
  static const _seed = [
    (.12, .10, 'x', 34.0, 0.0), (.82, .16, 'o', 30.0, 1.4), (.30, .34, 't', 26.0, 2.6), (.90, .46, 's', 32.0, 3.9),
    (.08, .60, 'o', 28.0, 5.1), (.70, .74, 'x', 26.0, .7), (.22, .88, 's', 30.0, 2.2), (.86, .92, 't', 34.0, 4.4),
  ];
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    return LayoutBuilder(
      builder: (_, bc) => AnimatedBuilder(
        animation: _c,
        builder: (_, _) => Stack(children: [
          for (final s in _seed)
            Positioned(
              left: bc.maxWidth * s.$1 + math.sin(_c.value * math.pi * 2 + s.$5) * 14,
              top: bc.maxHeight * s.$2 + math.cos(_c.value * math.pi * 2 + s.$5) * 18,
              child: Transform.rotate(angle: math.sin(_c.value * math.pi * 2 + s.$5) * .5, child: Opacity(opacity: .16, child: ShapeMark(s.$3, size: s.$4, color: b.shape(s.$3)))),
            ),
        ]),
      ),
    );
  }
}
