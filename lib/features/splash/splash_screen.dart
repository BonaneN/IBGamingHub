import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';


import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/game.dart';
import '../../core/widgets/shapes.dart';

const _stages = [
  (0.0, 'WARMING UP THE CONSOLES'),
  (.28, 'COUNTING THE CASH'),
  (.52, 'CHECKING THE LEADERBOARD'),
  (.78, 'SETTING UP YOUR LOBBY'),
];

const _tips = [
  'Enter today\'s income before you close the doors.',
  'Both owners see the same books. Enter an entry and your partner has it in seconds.',
  'Tap a customer to collect a payment in two taps.',
  'Mark loans the moment they happen. Small notes save big arguments.',
  'Loans left unpaid into a new month are flagged overdue for you.',
];

/// Boot screen: hub banner, a game-style loading bar, then a KICK OFF button.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.ready, required this.onKickOff, this.user});

  /// The app has finished restoring its saved state.
  final bool ready;
  final String? user;
  final VoidCallback onKickOff;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late final AnimationController _load = AnimationController(vsync: this, duration: const Duration(milliseconds: 2300));
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 2600))..repeat();
  late final AnimationController _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))..forward();
  bool _tapped = false, _finishing = false;
  int _tip = 0;

  @override
  void initState() {
    super.initState();
    _load.animateTo(.92, curve: Curves.easeInOutCubic).whenComplete(_finishIfReady);
    _rotateTips();
  }

  Future<void> _rotateTips() async {
    while (mounted) {
      await Future<void>.delayed(const Duration(milliseconds: 2600));
      if (mounted) setState(() => _tip = (_tip + 1) % _tips.length);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _load.duration = const Duration(milliseconds: 200);
      _intro.value = 1;
    }
  }

  @override
  void didUpdateWidget(SplashScreen old) {
    super.didUpdateWidget(old);
    _finishIfReady();
  }

  void _finishIfReady() {
    if (mounted && widget.ready && !_finishing && _load.value >= .92) {
      _finishing = true;
      _load.animateTo(1, duration: const Duration(milliseconds: 420), curve: Curves.easeOut);
    }
  }

  @override
  void dispose() {
    _load.dispose();
    _loop.dispose();
    _intro.dispose();
    super.dispose();
  }

  void _kick() {
    if (_tapped) return;
    _tapped = true;
    burstShapes(context, from: Offset(MediaQuery.of(context).size.width / 2, MediaQuery.of(context).size.height * .78));
    Future<void>.delayed(const Duration(milliseconds: 380), widget.onKickOff);
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Theme(
        data: buildTheme(Brightness.dark),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: AnimatedBuilder(
            animation: Listenable.merge([_load, _loop, _intro]),
            builder: (context, _) {
              final p = _load.value;
              final done = p >= 1;
              return Stack(children: [
                const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(0, -.2), radius: 1.0, colors: [Color(0xFF141416), Colors.black])))),
                Positioned.fill(child: CustomPaint(painter: _SpeedLines(_loop.value))),
                SafeArea(
                  child: Column(children: [
                    const SizedBox(height: 18),
                    _Tag(t: _loop.value),
                    Expanded(child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: _Banner(intro: _intro.value, shine: _loop.value)))),
                    SizedBox(
                      height: 150,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 420), switchInCurve: Curves.easeOutBack, switchOutCurve: Curves.easeIn,
                        transitionBuilder: (w, a) => FadeTransition(opacity: a, child: ScaleTransition(scale: Tween(begin: .85, end: 1.0).animate(a), child: w)),
                        child: done
                            ? _KickOff(key: const ValueKey('kick'), user: widget.user, glow: _loop.value, onTap: _kick)
                            : _LoadBlock(key: const ValueKey('load'), p: p),
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      height: 44,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 36),
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 500), switchInCurve: const Interval(.5, 1), switchOutCurve: const Interval(.5, 1),
                          child: Text('TIP  ·  ${_tips[_tip]}', key: ValueKey(_tip), textAlign: TextAlign.center, style: TextStyle(color: b.muted, fontSize: 12.5, fontWeight: FontWeight.w600, height: 1.35, letterSpacing: .3)),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ]),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.t});
  final double t;
  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    final glow = .5 + .5 * math.sin(t * math.pi * 2);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .07), borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(shape: BoxShape.circle, color: b.t, boxShadow: [BoxShadow(color: b.t.withValues(alpha: .4 + .5 * glow), blurRadius: 10)])),
        const SizedBox(width: 8),
        const Text('MANAGER MODE', style: TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: 2.2)),
      ]),
    );
  }
}

/// The hub's banner: a real DualSense floating in an orbit ring. A light circles the ring and wakes each symbol as it passes.
class _Banner extends StatelessWidget {
  const _Banner({required this.intro, required this.shine});
  final double intro, shine;

  static const _kinds = ['t', 'o', 'x', 's'];
  static const _angles = [-math.pi / 2, 0.0, math.pi / 2, math.pi]; // top, right, bottom, left
  static const _w = 340.0, _h = 352.0, _r = 146.0;
  static const _c = Offset(_w / 2, 178);

  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    double step(int i) => Curves.elasticOut.transform((intro * 1.6 - i * .22).clamp(0.0, 1.0));
    final pad = Curves.easeOutCubic.transform((intro * 1.7).clamp(0.0, 1.0));
    final ring = Curves.easeOut.transform((intro * 2).clamp(0.0, 1.0));
    final title = Curves.easeOut.transform(((intro - .45) / .55).clamp(0.0, 1.0));
    final head = -math.pi / 2 + shine * math.pi * 2;
    const wm = TextStyle(fontFamily: 'Orbitron', fontVariations: [FontVariation('wght', 900)], fontSize: 28, letterSpacing: 2, height: 1, color: Colors.white);
    return Column(children: [
      SizedBox(
        width: _w, height: _h,
        child: Stack(children: [
          Positioned.fill(child: CustomPaint(painter: _Orbit(head: head, ring: ring, c: _c, r: _r, glow: b.x))),
          Positioned(
            left: _c.dx - 120, top: _c.dy - 109 + math.sin(shine * math.pi * 2) * -5, width: 240,
            child: Opacity(
              opacity: pad,
              child: Transform.rotate(
                angle: math.sin(shine * math.pi * 2) * .022 - .03,
                child: Transform.scale(
                  scale: .86 + .14 * pad,
                  child: Image.asset('assets/brand/controller.png', width: 240, filterQuality: FilterQuality.high, semanticLabel: 'PlayStation controller'),
                ),
              ),
            ),
          ),
          for (var i = 0; i < 4; i++)
            Positioned(
              left: _c.dx + math.cos(_angles[i]) * _r - 24, top: _c.dy + math.sin(_angles[i]) * _r - 24,
              child: Builder(builder: (_) {
                final d = (head - _angles[i]) % (math.pi * 2);
                final k = math.exp(-d * 1.7);
                final col = b.shape(_kinds[i]);
                return Transform.scale(
                  scale: step(i).clamp(0.0, 1.3) * (.94 + .12 * k),
                  child: Container(
                    width: 48, height: 48, alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle, color: const Color(0xFF09090B),
                      border: Border.all(color: col.withValues(alpha: .28 + .72 * k), width: 1.8),
                      boxShadow: [BoxShadow(color: col.withValues(alpha: .1 + .5 * k), blurRadius: 10 + 20 * k, spreadRadius: -1)],
                    ),
                    child: Opacity(opacity: .5 + .5 * k, child: ShapeMark(_kinds[i], size: 24)),
                  ),
                );
              }),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      Opacity(
        opacity: title,
        child: Transform.translate(
          offset: Offset(0, (1 - title) * 18),
          child: Transform(
            transform: Matrix4.skewX(-.12),
            alignment: Alignment.center,
            child: Text.rich(
              TextSpan(children: [TextSpan(text: 'IB', style: wm.copyWith(color: const Color(0xFF5B8CFF))), const TextSpan(text: ' GAMING HUB')]),
              style: wm.copyWith(shadows: [Shadow(color: const Color(0xFF4682FF).withValues(alpha: .45 + .25 * math.sin(shine * math.pi * 2)), blurRadius: 16)]),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      Opacity(opacity: title, child: Container(height: 3, width: 150 * title, decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), gradient: LinearGradient(colors: [b.t, b.x, b.o, b.s])))),
      const SizedBox(height: 12),
      Opacity(opacity: title, child: const Text('MANAGEMENT EDITION', style: TextStyle(color: Colors.white54, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 4))),
    ]);
  }
}

/// Spotlight, floor glow, the orbit ring and the light that travels round it.
class _Orbit extends CustomPainter {
  _Orbit({required this.head, required this.ring, required this.c, required this.r, required this.glow});
  final double head, ring, r;
  final Offset c;
  final Color glow;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(c, r * .98, Paint()..shader = RadialGradient(colors: [Colors.white.withValues(alpha: .09 * ring), glow.withValues(alpha: .05 * ring), Colors.transparent], stops: const [0, .55, 1]).createShader(rect));
    final floor = Rect.fromCenter(center: c + const Offset(0, 112), width: 230, height: 30);
    canvas.drawOval(floor, Paint()..color = glow.withValues(alpha: .35 * ring)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 16));
    canvas.drawCircle(c, r, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.4..color = Colors.white.withValues(alpha: .14 * ring));
    canvas.drawCircle(c, r - 10, Paint()..style = PaintingStyle.stroke..strokeWidth = .8..color = Colors.white.withValues(alpha: .06 * ring));
    const sweep = 1.25;
    final arc = SweepGradient(startAngle: 0, endAngle: sweep, colors: [glow.withValues(alpha: 0), glow, Colors.white], stops: const [0, .8, 1], transform: GradientRotation(head - sweep));
    for (final (w, blur) in [(9.0, 9.0), (2.6, 0.0)]) {
      canvas.drawArc(rect, head - sweep, sweep, false, Paint()
        ..style = PaintingStyle.stroke..strokeWidth = w..strokeCap = StrokeCap.round
        ..shader = arc.createShader(rect)..maskFilter = blur > 0 ? MaskFilter.blur(BlurStyle.normal, blur) : null
        ..color = Colors.white.withValues(alpha: ring));
    }
  }

  @override
  bool shouldRepaint(_Orbit o) => o.head != head || o.ring != ring;
}

/// Segmented loading bar, percentage and a status line that changes as it fills.
class _LoadBlock extends StatelessWidget {
  const _LoadBlock({super.key, required this.p});
  final double p;

  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    final stage = _stages.lastWhere((s) => p >= s.$1).$2;
    const segs = 22;
    final lit = (p * segs).floor();
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 34),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Row(children: [
          Expanded(child: AnimatedSwitcher(duration: const Duration(milliseconds: 260), switchInCurve: const Interval(.5, 1), switchOutCurve: const Interval(.5, 1), child: Text(stage, key: ValueKey(stage), style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.6)))),
          Text('${(p * 100).round()}%', style: num(const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w900))),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          for (var i = 0; i < segs; i++)
            Expanded(
              child: Container(
                height: 14, margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(3),
                  color: i < lit ? Color.lerp(b.x, b.t, i / segs) : Colors.white.withValues(alpha: .09),
                  boxShadow: i == lit - 1 ? [BoxShadow(color: b.x.withValues(alpha: .8), blurRadius: 12)] : const [],
                ),
              ),
            ),
        ]),
      ]),
    );
  }
}

class _KickOff extends StatelessWidget {
  const _KickOff({super.key, required this.user, required this.glow, required this.onTap});
  final String? user;
  final double glow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    final pulse = .5 + .5 * math.sin(glow * math.pi * 2);
    return Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      if (user != null)
        Padding(padding: const EdgeInsets.only(bottom: 14), child: Text('WELCOME BACK, ${user!.toUpperCase()}', style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 1.8))),
      Semantics(
        button: true, label: 'Kick off',
        child: Pressable(
          onTap: onTap, scale: .94,
          child: ExcludeSemantics(child: Container(
            width: 250, height: 66, alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(99),
              gradient: LinearGradient(colors: [b.accent, Color.lerp(b.accent, b.s, .55)!]),
              boxShadow: [BoxShadow(color: b.accent.withValues(alpha: .35 + .3 * pulse), blurRadius: 22 + 14 * pulse, offset: const Offset(0, 8))],
            ),
            child: const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.play_arrow_rounded, color: Color(0xFF0A0A0A), size: 32),
              SizedBox(width: 6),
              Text('KICK OFF', style: TextStyle(color: Color(0xFF0A0A0A), fontSize: 21, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic, letterSpacing: 2.4)),
            ]),
          )),
        ),
      ),
    ]);
  }
}

/// Faint diagonal streaks that slide across the screen, like a racing-game menu.
class _SpeedLines extends CustomPainter {
  _SpeedLines(this.t);
  final double t;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeWidth = 2..strokeCap = StrokeCap.round;
    for (var i = 0; i < 9; i++) {
      final k = (i * .137 + t * (.35 + i % 3 * .12)) % 1.0;
      final x = size.width * (1.25 - k * 1.6) - i * 16;
      final y = size.height * ((i * .113 + .05) % 1.0);
      final len = 70.0 + i % 4 * 38;
      paint.color = Colors.white.withValues(alpha: .05 + (i % 3) * .015);
      canvas.drawLine(Offset(x, y), Offset(x + len, y - len * .42), paint);
    }
  }

  @override
  bool shouldRepaint(_SpeedLines o) => o.t != t;
}
