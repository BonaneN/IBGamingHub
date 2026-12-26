import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/game.dart';
import '../../core/widgets/shapes.dart';
import '../../data/repositories/auth_repository.dart';
import '../../providers.dart';

/// The code is four taps on the four symbols, like unlocking a PlayStation.
/// Behind the scenes each symbol is one digit of the PIN: △ 1, ○ 2, ✕ 3, □ 4.
const symbolDigit = {'t': '1', 'o': '2', 'x': '3', 's': '4'};

class PinScreen extends ConsumerStatefulWidget {
  const PinScreen({super.key});
  @override
  ConsumerState<PinScreen> createState() => _PinScreenState();
}

class _PinScreenState extends ConsumerState<PinScreen> with TickerProviderStateMixin {
  String code = '';
  bool busy = false, bad = false, ok = false;
  String? message;
  /// enter = normal sign-in; invite, choose, confirm = first-time setup with the owner's setup code.
  String step = 'pick', first = '', invite = '';
  /// Who is signing in. The two profiles are RWIGEMA and IBRAH; each has their own symbols.
  String? who;
  final _inviteCtl = TextEditingController();

  @override
  void initState() {
    super.initState();
    who = ref.read(authControllerProvider).user; // locked screen: same person, straight to the symbols
    if (who != null) step = 'enter';
  }

  void _pick(Profile p) => setState(() { who = p.name; step = p.ready ? 'enter' : 'invite'; code = ''; message = null; bad = false; });

  void _notYou() {
    ref.read(authControllerProvider.notifier).switchPerson();
    setState(() { who = null; step = 'pick'; code = ''; first = ''; invite = ''; _inviteCtl.clear(); message = null; bad = false; });
  }
  late final AnimationController _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));

  @override
  void dispose() {
    _shake.dispose();
    _inviteCtl.dispose();
    super.dispose();
  }

  Future<void> _tap(String kind) async {
    if (busy || code.length >= 4) return;
    HapticFeedback.lightImpact();
    setState(() { code += symbolDigit[kind]!; bad = false; message = null; });
    if (code.length < 4) return;
    if (step == 'choose') {
      setState(() { first = code; code = ''; step = 'confirm'; });
      return;
    }
    if (step == 'confirm' && code != first) {
      HapticFeedback.heavyImpact();
      _shake.forward(from: 0);
      setState(() { code = ''; first = ''; step = 'choose'; message = 'Those two did not match. Choose again.'; bad = true; });
      return;
    }
    setState(() => busy = true);
    final ctl = ref.read(authControllerProvider.notifier);
    final r = step == 'confirm' ? await ctl.setup(invite, code, name: who) : await ctl.signIn(code, name: who);
    if (!mounted) return;
    if (r.ok) {
      setState(() => ok = true);
      return;
    }
    HapticFeedback.heavyImpact();
    _shake.forward(from: 0);
    final err = r.error ?? '';
    setState(() {
      busy = false; code = ''; message = err; bad = true;
      if (step == 'confirm') step = err.contains('setup code') ? 'invite' : 'choose';
    });
  }

  void _toInvite() => setState(() { step = 'invite'; code = ''; message = null; bad = false; });

  void _cancelSetup() => setState(() { step = who == null ? 'pick' : 'enter'; code = ''; first = ''; invite = ''; _inviteCtl.clear(); message = null; bad = false; });

  void _inviteNext() {
    final v = _inviteCtl.text.trim();
    if (!RegExp(r'^\d{8}$').hasMatch(v)) {
      setState(() { message = 'The setup code is 8 digits.'; bad = true; });
      return;
    }
    setState(() { invite = v; step = 'choose'; message = null; bad = false; });
  }

  String? get _hint => switch (step) {
        'choose' => 'Choose your own four symbols',
        'confirm' => 'Tap the same four symbols again',
        _ => null,
      };

  void _back() {
    if (busy || code.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => code = code.substring(0, code.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    final user = who;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Theme(
        data: buildTheme(Brightness.dark),
        child: Scaffold(
          backgroundColor: b.bg,
          body: Stack(children: [
            Positioned.fill(
              child: DecoratedBox(decoration: BoxDecoration(gradient: RadialGradient(center: const Alignment(0, -.7), radius: 1.25, colors: [b.heroA.withValues(alpha: .6), b.bg]))),
            ),
            const Positioned.fill(child: DriftingShapes()),
            SafeArea(
              child: Column(children: [
                const Spacer(flex: 2),
                Entrance(
                  dy: 30,
                  child: Column(children: [
                    if (user != null && step != 'pick') Avatar(user, size: 64) else _Logo(),
                    const SizedBox(height: 14),
                    Text(step == 'pick' ? kAppName : step == 'enter' ? user! : 'Set up your code for $user', style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w900, letterSpacing: -.8)),
                  ]),
                ),
                const SizedBox(height: 22),
                AnimatedBuilder(
                  animation: _shake,
                  builder: (_, child) => Transform.translate(offset: Offset(_shakeX(_shake.value), 0), child: child),
                  child: step == 'pick' ? const SizedBox(height: 26) : CodeSlots(length: code.length, bad: bad, ok: ok),
                ),
                SizedBox(
                  height: 54,
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: message == null && _hint == null
                          ? const SizedBox(key: ValueKey('none'))
                          : Padding(
                              key: ValueKey('$message$_hint'), padding: const EdgeInsets.symmetric(horizontal: 28),
                              child: Text(message ?? _hint!, textAlign: TextAlign.center, style: TextStyle(color: message != null ? b.o : b.muted, fontWeight: FontWeight.w800, fontSize: 14.5)),
                            ),
                    ),
                  ),
                ),
                const Spacer(),
                if (step == 'pick')
                  _Profiles(onPick: _pick)
                else if (step == 'invite')
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 36),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('Type the 8 digit setup code the owner gave you.', textAlign: TextAlign.center, style: TextStyle(color: b.muted, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _inviteCtl, autofocus: true, maxLength: 8, textAlign: TextAlign.center,
                        keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                        onSubmitted: (_) => _inviteNext(),
                        style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.w800, letterSpacing: 4),
                        decoration: const InputDecoration(counterText: '', hintText: '00000000'),
                      ),
                      const SizedBox(height: 12),
                      AppButton(label: 'Continue', onTap: _inviteNext),
                    ]),
                  )
                else
                  Entrance(
                    delay: const Duration(milliseconds: 120), dy: 40,
                    child: SymbolPad(onTap: _tap, onBack: _back, enabled: !busy),
                  ),
                if (step == 'enter' && !busy)
                  Wrap(alignment: WrapAlignment.center, children: [
                    TextButton(onPressed: _toInvite, child: Text('First time here? Set up your code', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700))),
                    TextButton(onPressed: _notYou, child: Text('Not $who?', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700))),
                  ])
                else if (step != 'enter' && step != 'pick' && !busy)
                  TextButton(onPressed: _cancelSetup, child: Text('Cancel', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700))),
                const Spacer(),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  double _shakeX(double t) => t == 0 || t == 1 ? 0 : (t < .2 ? -10 : t < .4 ? 10 : t < .6 ? -10 : t < .8 ? 10 : 0).toDouble() * (1 - t);
}

/// "Who's playing?": big avatars in a row like a PlayStation start-up. The one under your finger (or mouse) lights up.
class _Profiles extends ConsumerStatefulWidget {
  const _Profiles({required this.onPick});
  final void Function(Profile) onPick;
  @override
  ConsumerState<_Profiles> createState() => _ProfilesState();
}

class _ProfilesState extends ConsumerState<_Profiles> {
  String? focus;

  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    final list = ref.watch(profilesProvider);
    return list.when(
      loading: () => const SizedBox(height: 150, child: Center(child: CircularProgressIndicator())),
      error: (_, _) => _retry(ref, b),
      data: (people) {
        if (people == null) return _retry(ref, b);
        final on = focus ?? (people.isEmpty ? null : people.first.name);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Text("Who's playing?", style: TextStyle(color: b.muted, fontWeight: FontWeight.w800, fontSize: 15, letterSpacing: .4)),
          const SizedBox(height: 20),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final p in people)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Semantics(
                  button: true, label: p.name,
                  child: MouseRegion(
                    onEnter: (_) => setState(() => focus = p.name),
                    child: GestureDetector(
                      onTapDown: (_) => setState(() => focus = p.name),
                      onTap: () { HapticFeedback.selectionClick(); widget.onPick(p); },
                      child: ExcludeSemantics(child: _Tile(p, focused: on == p.name)),
                    ),
                  ),
                ),
              ),
          ]),
        ]);
      },
    );
  }

  Widget _retry(WidgetRef ref, Brand b) => Column(mainAxisSize: MainAxisSize.min, children: [
        Text('Could not reach the server. Check your internet.', style: TextStyle(color: b.o, fontWeight: FontWeight.w800)),
        TextButton(onPressed: () => ref.invalidate(profilesProvider), child: const Text('Try again')),
      ]);
}

class _Tile extends StatelessWidget {
  const _Tile(this.p, {required this.focused});
  final Profile p;
  final bool focused;

  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    return AnimatedScale(
      scale: focused ? 1.1 : .92, duration: const Duration(milliseconds: 220), curve: Curves.easeOutBack,
      child: Column(children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: focused ? Colors.white : Colors.transparent, width: 3),
            boxShadow: focused ? [BoxShadow(color: b.accent.withValues(alpha: .55), blurRadius: 30, spreadRadius: 2)] : const [],
          ),
          child: AvatarView(p.name, p.avatar, size: 104),
        ),
        const SizedBox(height: 12),
        Text(p.name, style: TextStyle(color: focused ? Colors.white : b.muted, fontWeight: FontWeight.w900, fontSize: focused ? 18 : 16)),
        SizedBox(height: 18, child: p.ready ? null : Text('New · tap to set up', style: TextStyle(color: b.muted, fontSize: 12, fontWeight: FontWeight.w700))),
      ]),
    );
  }
}

class _Logo extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SizedBox(
        width: 64, height: 64,
        child: GridView.count(crossAxisCount: 2, mainAxisSpacing: 4, crossAxisSpacing: 4, padding: EdgeInsets.zero, physics: const NeverScrollableScrollPhysics(), children: [for (final k in const ['x', 'o', 't', 's']) ShapeMark(k, size: 30)]),
      );
}

/// Four slots. Each fills with a glowing orb as you tap (the symbols stay secret).
class CodeSlots extends StatelessWidget {
  const CodeSlots({super.key, required this.length, required this.bad, required this.ok});
  final int length;
  final bool bad, ok;
  @override
  Widget build(BuildContext context) {
    final b = Brand.dark;
    final c = bad ? b.o : ok ? b.t : b.accent;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < 4; i++)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220), curve: Curves.easeOut,
            width: i < length ? 26 : 18, height: i < length ? 26 : 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i < length ? c : Colors.transparent,
              border: Border.all(color: i < length ? c : b.muted.withValues(alpha: .6), width: 2.4),
              boxShadow: i < length ? [BoxShadow(color: c.withValues(alpha: .75), blurRadius: 16, spreadRadius: 1)] : const [],
            ),
          ),
        ),
    ]);
  }
}

/// The controller: △ above, □ left, ○ right, ✕ below, with delete in the middle.
class SymbolPad extends StatelessWidget {
  const SymbolPad({super.key, required this.onTap, required this.onBack, required this.enabled});
  final void Function(String) onTap;
  final VoidCallback onBack;
  final bool enabled;

  static const double _size = 94;

  @override
  Widget build(BuildContext context) {
    const box = 310.0, mid = box / 2;
    Widget at(double dx, double dy, Widget w) => Positioned(left: mid + dx - _size / 2, top: mid + dy - _size / 2, child: w);
    const d = 100.0;
    return SizedBox(
      width: box, height: box,
      child: Stack(children: [
        Positioned.fill(child: CustomPaint(painter: _PadRing())),
        at(0, -d, _Button('t', 'Triangle', onTap, enabled)),
        at(-d, 0, _Button('s', 'Square', onTap, enabled)),
        at(d, 0, _Button('o', 'Circle', onTap, enabled)),
        at(0, d, _Button('x', 'Cross', onTap, enabled)),
        Positioned(
          left: mid - 30, top: mid - 30,
          child: Semantics(
            button: true, label: 'Delete last',
            child: GestureDetector(
              onTap: onBack,
              child: Container(
                width: 60, height: 60,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: .06), border: Border.all(color: Colors.white.withValues(alpha: .14), width: 1.5)),
                child: Icon(Icons.backspace_rounded, color: Brand.dark.muted, size: 24),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}

class _PadRing extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, size.width / 2 - 4, Paint()..color = Colors.white.withValues(alpha: .04));
    canvas.drawCircle(c, size.width / 2 - 4, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5..color = Colors.white.withValues(alpha: .08));
  }

  @override
  bool shouldRepaint(_) => false;
}

class _Button extends StatefulWidget {
  const _Button(this.kind, this.label, this.onTap, this.enabled);
  final String kind, label;
  final void Function(String) onTap;
  final bool enabled;
  @override
  State<_Button> createState() => _ButtonState();
}

class _ButtonState extends State<_Button> with SingleTickerProviderStateMixin {
  late final AnimationController _ping = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  bool _down = false;

  @override
  void dispose() {
    _ping.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = Brand.dark.shape(widget.kind);
    return Semantics(
      button: true, label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _down = true),
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: () {
          if (!widget.enabled) return;
          _ping.forward(from: 0);
          widget.onTap(widget.kind);
        },
        child: SizedBox(
          width: SymbolPad._size, height: SymbolPad._size,
          child: AnimatedBuilder(
            animation: _ping,
            builder: (_, _) => Stack(alignment: Alignment.center, children: [
              Opacity(
                opacity: (1 - _ping.value) * (_ping.isAnimating ? 1 : 0),
                child: Container(width: 78 + 40 * _ping.value, height: 78 + 40 * _ping.value, decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: c, width: 3))),
              ),
              AnimatedScale(
                scale: _down ? .88 : 1, duration: Duration(milliseconds: _down ? 70 : 280), curve: _down ? Curves.easeOut : Curves.elasticOut,
                child: Container(
                  width: 78, height: 78,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(center: const Alignment(-.3, -.4), colors: [Color.lerp(c, Colors.white, .12)!.withValues(alpha: .35), c.withValues(alpha: .12)]),
                    border: Border.all(color: c.withValues(alpha: _down ? 1 : .75), width: 2.6),
                    boxShadow: [BoxShadow(color: c.withValues(alpha: _down ? .7 : .28), blurRadius: _down ? 26 : 16)],
                  ),
                  child: Center(child: ShapeMark(widget.kind, size: 46, color: c)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

