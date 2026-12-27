import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/charts.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/debt_widgets.dart';
import '../../core/widgets/game.dart';
import '../../core/widgets/shapes.dart';
import '../../domain/models.dart';
import '../../domain/report.dart';
import '../../providers.dart';
import '../day/day_sheet.dart';
import '../debts/person_sheet.dart';
import '../shell/sync_chip.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hp = ref.watch(homeProvider);
    final data = hp.value;
    final user = ref.watch(authControllerProvider).user ?? '';
    if (data == null && hp.hasError) return TabPage(tab: 0, children: [const ScreenHeader(title: 'Home'), LoadFailed(error: hp.error)]);
    if (data == null) {
      return const TabPage(tab: 0, children: [Skeleton(height: 44, width: 220), Skeleton(height: 210, radius: 28), Skeleton(height: 160), Skeleton(height: 180)]);
    }
    final b = context.brand;
    final d = data.day, w = data.week, mo = data.month, t = mo.totals;
    final monthName = monthsLong[parseYmd(data.today).month - 1];
    final today = data.today, dt = parseYmd(today);
    final missing = d.missingIncome.contains(today);
    final hour = nowFn().hour;
    final greet = hour < 12 ? 'Good morning' : hour < 18 ? 'Good afternoon' : 'Good evening';

    final cols = [
      for (var i = 0; i < 7; i++)
        () {
          final y = addDays(w.from, i);
          final row = w.days.where((x) => x.date == y).firstOrNull;
          return WeekDay(weekdays2[weekdayIndex(y)], row?.income, today: y == today, future: y.compareTo(today) > 0, date: y);
        }()
    ];

    return TabPage(tab: 0, children: [
      ScreenHeader(eyebrow: '${weekdaysLong[weekdayIndex(today)]} ${dt.day} ${monthsLong[dt.month - 1]}', title: '$greet, $user'),
      _Hero(day: d, center: data.center),
      if (missing)
        Callout(
          tone: CalloutTone.warn, title: "Today's income is not entered yet",
          lines: const ['Cash and balance are understated until you do.'],
          onTap: () {
            ref.read(addPrefillProvider.notifier).set(AddPrefill(EntryType.income, date: today, stamp: DateTime.now().microsecondsSinceEpoch));
            ref.read(tabProvider.notifier).go(2);
          },
        ),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionHead(monthName, trailing: Text('so far this month', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 13))),
        GridView(
          shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), padding: EdgeInsets.zero,
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, mainAxisExtent: 78),
          children: [
            _Stat('x', 'Income', t.income),
            _Stat('o', 'On credit', t.loans),
            _Stat('t', 'Collected', t.collected),
            _Stat('s', 'Expenses', t.expenses),
          ],
        ),
        const SizedBox(height: 10),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Flexible(child: Text('Net cash in $monthName', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 15))),
            Row(mainAxisSize: MainAxisSize.min, children: [
              if (t.net != 0) Icon(t.net > 0 ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded, size: 20, color: t.net > 0 ? b.t : b.o),
              Text(signed(t.net), style: num(TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.5, color: t.net > 0 ? b.t : t.net < 0 ? b.o : b.ink))),
            ]),
          ]),
        ),
        const SizedBox(height: 10),
        AppCard(
          onTap: () => showDaySheet(context, today),
          padding: const EdgeInsets.fromLTRB(18, 14, 12, 14),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text("Today's records", style: TextStyle(color: b.ink, fontWeight: FontWeight.w800, fontSize: 16)),
                const SizedBox(height: 2),
                Text(
                  missing ? 'Income not entered yet' : 'Income ${fmt(d.totals.income)} · credit ${fmt(d.totals.loans)} · net ${signed(d.totals.net)}',
                  style: TextStyle(color: b.muted, fontWeight: FontWeight.w600, fontSize: 13.5),
                ),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: b.accent.withValues(alpha: .12), borderRadius: BorderRadius.circular(14)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.edit_note_rounded, size: 20, color: b.accent),
                const SizedBox(width: 4),
                Text('Edit', style: TextStyle(color: b.accent, fontWeight: FontWeight.w800)),
              ]),
            ),
          ]),
        ),
      ]),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SectionHead('This week · tap a day', trailing: Text('${fmt(w.totals.income)} RWF', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700))),
          WeekBars(days: cols, onDay: (y) => showDaySheet(context, y)),
        ]),
      ),
      _WhoOwes(owing: d.owing, onSeeAll: () => ref.read(tabProvider.notifier).go(3)),
    ]);
  }
}

class _WhoOwes extends StatelessWidget {
  const _WhoOwes({required this.owing, required this.onSeeAll});
  final List<Owing> owing;
  final VoidCallback onSeeAll;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final sorted = [...owing]..sort((x, y) => compareDebtors((name: x.name, owed: x.owed, overdue: x.overdue), (name: y.name, owed: y.owed, overdue: y.overdue)));
    final late = owing.where((o) => o.overdue).toList();
    final buckets = ageBuckets(owing.map((o) => (owed: o.owed, days: o.days, overdue: o.overdue, overdueAmount: o.overdueAmount)));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHead('Who owes us', trailing: LinkButton('See all', onTap: onSeeAll)),
      if (owing.isEmpty)
        AppCard(child: Row(children: [const ShapeBadge('t'), const SizedBox(width: 12), Expanded(child: Text('Nobody owes anything right now.', style: TextStyle(color: b.muted, fontWeight: FontWeight.w600)))]))
      else ...[
        AgeingBar(buckets: buckets, compact: true),
        const SizedBox(height: 8),
        if (late.isNotEmpty)
          OverdueChip(count: late.length, amount: late.fold(0, (a, o) => a + o.overdueAmount), onTap: onSeeAll)
        else
          Row(children: [
            Icon(Icons.check_circle_rounded, size: 18, color: paidInk(context)),
            const SizedBox(width: 6),
            Text('No one is overdue', style: TextStyle(color: paidInk(context), fontWeight: FontWeight.w700, fontSize: 14)),
          ]),
        const SizedBox(height: 4),
        for (final (i, o) in sorted.take(4).indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 6 : 10),
            child: CustomerRow(name: o.name, owed: o.owed, days: o.days, overdue: o.overdue, overdueAmount: o.overdueAmount, onTap: () => showPersonSheet(context, o.name)),
          ),
      ],
    ]);
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.day, required this.center});
  final dynamic day; // Report
  final String center;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final int cash = day.cashEnd, owed = day.debtsOwed, total = cash + owed;
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(30),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [b.heroA, b.heroB]),
        boxShadow: [BoxShadow(color: b.heroA.withValues(alpha: .35), blurRadius: 28, offset: const Offset(0, 14))],
      ),
      child: Stack(children: [
        const Positioned(right: -18, bottom: -22, child: Opacity(opacity: .10, child: ShapeMark('o', size: 150, color: Colors.white))),
        const Positioned(right: 70, top: -26, child: Opacity(opacity: .08, child: ShapeMark('t', size: 90, color: Colors.white))),
        _heroBody(cash, owed, total),
      ]),
    );
  }

  Widget _heroBody(int cash, int owed, int total) => Builder(builder: (context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          const Text('Total balance', style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 15)),
          const SizedBox(width: 12),
          Flexible(child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(color: Colors.white.withValues(alpha: .14), borderRadius: BorderRadius.circular(99)),
            child: Text(center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
          )),
        ]),
        const SizedBox(height: 6),
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: total.toDouble()), duration: const Duration(milliseconds: 800), curve: Curves.easeOutCubic,
          builder: (_, v, _) => Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(fmt(v), style: num(const TextStyle(color: Colors.white, fontSize: 50, fontWeight: FontWeight.w800, letterSpacing: -1.8))))),
            const SizedBox(width: 6),
            const Text('RWF', style: TextStyle(color: Colors.white60, fontSize: 18, fontWeight: FontWeight.w700)),
          ]),
        ),
        const SizedBox(height: 16),
        SplitBar(onDark: true, height: 16, parts: [SplitPart(cash.clamp(0, 1000000000000).toDouble(), Colors.white), SplitPart(owed.toDouble(), const Color(0xFFFF9C8A), hollow: true)]),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: _Leg('Cash in hand', cash, Colors.white, false)),
          Expanded(child: _Leg('Customers owe', owed, const Color(0xFFFF9C8A), true)),
        ]),
      ]);
  });
}

class _Leg extends StatelessWidget {
  const _Leg(this.label, this.value, this.color, this.hollow);
  final String label;
  final int value;
  final Color color;
  final bool hollow;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: hollow ? null : color, border: hollow ? Border.all(color: color, width: 2) : null, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 7),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 13.5))),
        ]),
        const SizedBox(height: 2),
        Text(fmt(value), style: num(TextStyle(color: value < 0 ? const Color(0xFFFFB4A8) : Colors.white, fontWeight: FontWeight.w800, fontSize: 21, letterSpacing: -.4))),
      ]);
}

class _Stat extends StatelessWidget {
  const _Stat(this.kind, this.label, this.value);
  final String kind, label;
  final int? value;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      radius: 22, glow: b.shape(kind),
      child: Row(children: [
        ShapeBadge(kind, size: 38),
        const SizedBox(width: 10),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: b.muted, fontWeight: FontWeight.w600, fontSize: 13)),
              if (value == null)
                Text('Not entered', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: b.muted))
              else
                CountUp(value!.toDouble(), style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.4)),
            ]),
          ),
        ),
      ]),
    );
  }
}
