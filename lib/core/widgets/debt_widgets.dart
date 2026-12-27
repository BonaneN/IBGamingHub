import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';
import '../utils/format.dart';
import 'common.dart';

/// The amber used for "getting old" money, between green (fresh) and coral (overdue).
const kAgingColor = Color(0xFFE9A23B);

enum AgeStage { fresh, aging, overdue }

/// Not yet overdue, but older than two weeks, counts as getting old.
AgeStage ageStage(int? days, bool overdue) =>
    overdue ? AgeStage.overdue : (days ?? 0) > 14 ? AgeStage.aging : AgeStage.fresh;

Color stageColor(Brand b, AgeStage s) => switch (s) { AgeStage.fresh => b.t, AgeStage.aging => kAgingColor, AgeStage.overdue => b.o };

IconData stageIcon(AgeStage s) => switch (s) {
      AgeStage.fresh => Icons.schedule_rounded,
      AgeStage.aging => Icons.hourglass_bottom_rounded,
      AgeStage.overdue => Icons.error_rounded,
    };

/// Coral that is readable as text on a card in both themes.
Color overdueInk(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? context.brand.o : const Color(0xFFC63A25);

/// Green that is readable as text on a card in both themes.
Color paidInk(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? context.brand.t : const Color(0xFF0B7A48);

/// Money split by how old the debt is.
class AgeBuckets {
  const AgeBuckets(this.fresh, this.aging, this.late, this.lateCount);
  final int fresh, aging, late, lateCount;
  int get total => fresh + aging + late;
}

AgeBuckets ageBuckets(Iterable<({int owed, int? days, bool overdue, int overdueAmount})> rows) {
  var f = 0, a = 0, l = 0, n = 0;
  for (final r in rows) {
    if (r.owed <= 0) continue;
    // Each loan has its own due date: only the late part is overdue, the rest of what they owe is still on time.
    if (r.overdue && r.overdueAmount > 0) {
      l += r.overdueAmount;
      f += r.owed - r.overdueAmount;
      n++;
    } else if (ageStage(r.days, false) == AgeStage.aging) {
      a += r.owed;
    } else {
      f += r.owed;
    }
  }
  return AgeBuckets(f, a, l, n);
}

/// Who owes the most first, down to the least; settled people last, by name.
int compareDebtors(({String name, int owed, bool overdue}) a, ({String name, int owed, bool overdue}) b) {
  if ((a.owed > 0) != (b.owed > 0)) return a.owed > 0 ? -1 : 1;
  if (a.owed != b.owed) return b.owed.compareTo(a.owed);
  return a.name.toLowerCase().compareTo(b.name.toLowerCase());
}

/// One slim bar showing how old the money is. Segments glide to their new size when the data changes.
class AgeingBar extends StatefulWidget {
  const AgeingBar({super.key, required this.buckets, this.compact = false, this.onOverdueTap});
  final AgeBuckets buckets;
  /// Thin bar without the legend.
  final bool compact;
  final VoidCallback? onOverdueTap;

  @override
  State<AgeingBar> createState() => _AgeingBarState();
}

class _AgeingBarState extends State<AgeingBar> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));
  late List<double> _from = const [0, 0, 0];
  late List<double> _to = _fracs(widget.buckets);
  bool _started = false;

  static List<double> _fracs(AgeBuckets k) => k.total <= 0 ? const [0, 0, 0] : [k.fresh / k.total, k.aging / k.total, k.late / k.total];

  List<double> _now() {
    final t = Curves.easeOutCubic.transform(_c.value);
    return [for (var i = 0; i < 3; i++) lerpDouble(_from[i], _to[i], t)!];
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _c.duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 700);
    if (!_started) {
      _started = true;
      _c.forward();
    }
  }

  @override
  void didUpdateWidget(AgeingBar old) {
    super.didUpdateWidget(old);
    final next = _fracs(widget.buckets);
    if (next.toString() != _to.toString()) {
      _from = _now();
      _to = next;
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final k = widget.buckets;
    final h = widget.compact ? 10.0 : 14.0;
    final colors = [b.t, kAgingColor, b.o];
    final bar = AnimatedBuilder(
      animation: _c,
      builder: (_, _) {
        final f = _now();
        final shown = [for (var i = 0; i < 3; i++) if (f[i] > .0005) i];
        return ClipRRect(
          borderRadius: BorderRadius.circular(h),
          child: SizedBox(
            height: h,
            child: k.total <= 0
                ? ColoredBox(color: b.surface2)
                : Row(children: [
                    for (final i in shown)
                      Expanded(
                        flex: (f[i] * 10000).round().clamp(1, 10000),
                        child: Padding(
                          padding: EdgeInsets.only(right: i == shown.last ? 0 : 3),
                          child: DecoratedBox(decoration: BoxDecoration(color: colors[i], borderRadius: BorderRadius.circular(h))),
                        ),
                      ),
                  ]),
          ),
        );
      },
    );
    if (widget.compact) return bar;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      bar,
      const SizedBox(height: 10),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: _Legend(AgeStage.fresh, 'Fresh', k.fresh)),
        Expanded(child: _Legend(AgeStage.aging, 'Getting old', k.aging)),
        Expanded(child: _Legend(AgeStage.overdue, 'Overdue', k.late, onTap: k.late > 0 ? widget.onOverdueTap : null)),
      ]),
    ]);
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.stage, this.label, this.value, {this.onTap});
  final AgeStage stage;
  final String label;
  final int value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final child = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(
          fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(stageIcon(stage), size: 15, color: stageColor(b, stage)),
            const SizedBox(width: 4),
            Text(label, style: TextStyle(color: b.muted, fontSize: 12.5, fontWeight: FontWeight.w600)),
          ]),
        ),
        const SizedBox(height: 2),
        Text(value > 0 ? short(value) : '–', style: num(TextStyle(color: b.ink, fontSize: 17, fontWeight: FontWeight.w800, letterSpacing: -.2))),
      ]),
    );
    return Semantics(
      container: true, button: onTap != null,
      label: '$label ${value > 0 ? '${fmt(value)} RWF' : 'none'}',
      excludeSemantics: true,
      onTap: onTap,
      child: onTap == null ? child : Pressable(onTap: onTap, scale: .94, child: child),
    );
  }
}

/// "2 overdue · 45k" in coral, with an icon so it never relies on colour alone.
class OverdueChip extends StatelessWidget {
  const OverdueChip({super.key, required this.count, required this.amount, this.onTap});
  final int count, amount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final ink = overdueInk(context);
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(color: b.o.withValues(alpha: .14), borderRadius: BorderRadius.circular(99)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.error_rounded, size: 17, color: ink),
        const SizedBox(width: 6),
        Flexible(child: Text('$count overdue · ${short(amount)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: num(TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 13.5)))),
        if (onTap != null) Icon(Icons.chevron_right_rounded, size: 18, color: ink),
      ]),
    );
    if (onTap == null) return chip;
    return Semantics(
      button: true, label: '$count overdue, ${fmt(amount)} RWF. Show them.', excludeSemantics: true,
      child: Pressable(onTap: onTap, scale: .95, child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Align(alignment: Alignment.centerLeft, widthFactor: 1, child: chip))),
    );
  }
}

/// One customer: avatar, name, how long they have owed, amount. Used on Home, Debts and Reports.
class CustomerRow extends StatelessWidget {
  const CustomerRow({super.key, required this.name, required this.owed, required this.days, required this.overdue, this.overdueAmount, this.onTap});
  final String name;
  final int owed;
  final int? days;
  final bool overdue;
  /// The late part of [owed]; when it is less than [owed] the row says how much is late.
  final int? overdueAmount;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final settled = owed <= 0;
    final late = overdue && !settled;
    final stage = ageStage(days, late);
    final ink = overdueInk(context);
    final partial = late && overdueAmount != null && overdueAmount! > 0 && overdueAmount! < owed;
    final sub = settled ? 'Paid up' : days == null ? 'No date' : partial ? 'Overdue ${fmt(overdueAmount!)} · ${daysLabel(days)}' : late ? 'Overdue · ${daysLabel(days)}' : daysLabel(days);
    final icon = settled ? Icons.check_circle_rounded : stageIcon(stage);
    final iconColor = settled ? b.t : stageColor(b, stage);
    return Semantics(
      button: onTap != null, excludeSemantics: true,
      label: settled ? '$name, paid up' : '$name, owes ${fmt(owed)} RWF, $sub',
      child: AppCard(
        onTap: onTap, radius: 22, glow: late ? b.o : null,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(children: [
            Stack(clipBehavior: Clip.none, children: [
              Avatar(name, size: 46),
              if (late)
                Positioned(
                  right: -3, bottom: -3,
                  child: Container(width: 19, height: 19, decoration: BoxDecoration(color: b.o, shape: BoxShape.circle), child: const Icon(Icons.priority_high_rounded, size: 13, color: Colors.white)),
                ),
            ]),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16.5)),
                const SizedBox(height: 2),
                Row(children: [
                  Icon(icon, size: 14, color: late ? ink : iconColor),
                  const SizedBox(width: 5),
                  Flexible(child: Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: late ? ink : b.muted, fontSize: 13.5, fontWeight: late ? FontWeight.w700 : FontWeight.w500))),
                ]),
              ]),
            ),
            const SizedBox(width: 10),
            if (settled)
              Icon(Icons.check_rounded, color: b.t, size: 24)
            else
              Text(fmt(owed), style: num(const TextStyle(fontWeight: FontWeight.w800, fontSize: 17.5, letterSpacing: -.2))),
          ]),
        ),
      ),
    );
  }
}
