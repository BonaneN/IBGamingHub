import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'package:url_launcher/url_launcher.dart';

import '../../core/config.dart';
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
  /// Only the website offers the Android file, and not to iPhones, which cannot install it.
  final bool _offerApk = kIsWeb && defaultTargetPlatform != TargetPlatform.iOS;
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
          backgroundColor: b.bg,
          body: AnimatedBuilder(
            animation: Listenable.merge([_load, _loop, _intro]),
            builder: (context, _) {
              final p = _load.value;
              final done = p >= 1;
              return Stack(children: [
                const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: Alignment(0, -.5), radius: 1.2, colors: [Color(0xFF26338F), Color(0xFF0B0F20)])))),
                Positioned.fill(child: CustomPaint(painter: _SpeedLines(_loop.value))),
                const Positioned.fill(child: DriftingShapes()),
                SafeArea(
                  child: Column(children: [
                    const SizedBox(height: 18),
                    _Tag(t: _loop.value),
                    const Spacer(flex: 3),
                    _Banner(intro: _intro.value, shine: _loop.value),
                    const Spacer(flex: 3),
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
                    if (_offerApk)
                      TextButton.icon(
                        onPressed: () => launchUrl(Uri.base.resolve(kApkPath)),
                        icon: Icon(Icons.android_rounded, size: 18, color: b.muted),
                        label: Text('Get the Android app', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 13)),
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

/// The hub's banner: the four shapes pop in one by one, then the name with a moving shine.
class _Banner extends StatelessWidget {
  const _Banner({required this.intro, required this.shine});
  final double intro, shine;

  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    const kinds = ['t', 'o', 'x', 's'];
    double step(int i) => Curves.elasticOut.transform(((intro * 1.6 - i * .22)).clamp(0.0, 1.0));
    final title = Curves.easeOut.transform(((intro - .45) / .55).clamp(0.0, 1.0));
    return Column(children: [
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < 4; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            child: Transform.scale(
              scale: step(i).clamp(0.0, 1.3),
              child: Container(
                width: 62, height: 62, alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, color: b.shape(kinds[i]).withValues(alpha: .16), boxShadow: [BoxShadow(color: b.shape(kinds[i]).withValues(alpha: .35), blurRadius: 22)]),
                child: Transform.translate(offset: Offset(0, math.sin((shine * 2 + i * .25) * math.pi * 2) * 2.5), child: ShapeMark(kinds[i], size: 36)),
              ),
            ),
          ),
      ]),
      const SizedBox(height: 26),
      Opacity(
        opacity: title,
        child: Transform.translate(
          offset: Offset(0, (1 - title) * 18),
          child: ShaderMask(
            blendMode: BlendMode.srcIn,
            shaderCallback: (r) {
              final x = -1 + shine * 3;
              return LinearGradient(begin: Alignment(x - .6, 0), end: Alignment(x + .6, 0), colors: const [Colors.white, Color(0xFF9FB4FF), Colors.white], stops: const [0, .5, 1]).createShader(r);
            },
            child: const Text('IB GAMING HUB', style: TextStyle(fontSize: 36, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic, letterSpacing: 1.5, color: Colors.white, height: 1)),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Opacity(opacity: title, child: Container(height: 3, width: 150 * title, decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), gradient: LinearGradient(colors: [b.t, b.x, b.o, b.s])))),
      const SizedBox(height: 12),
      Opacity(opacity: title, child: const Text('MANAGEMENT EDITION', style: TextStyle(color: Colors.white54, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 4))),
    ]);
  }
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
              Icon(Icons.play_arrow_rounded, color: Color(0xFF0B0F20), size: 32),
              SizedBox(width: 6),
              Text('KICK OFF', style: TextStyle(color: Color(0xFF0B0F20), fontSize: 21, fontWeight: FontWeight.w900, fontStyle: FontStyle.italic, letterSpacing: 2.4)),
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
