import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/charts.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/debt_widgets.dart';
import '../../core/widgets/shapes.dart';
import '../../domain/models.dart';
import '../../domain/report.dart';
import '../../providers.dart';
import '../day/day_sheet.dart';
import '../debts/person_sheet.dart';
import '../shell/sync_chip.dart';

class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});
  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  Period period = Period.day;
  String date = todayYmd();

  bool get week => period == Period.week;
  bool get month => period == Period.month;
  ReportQuery get q => (period: period, date: date);

  ({String label, String sub}) _range() {
    final today = todayYmd();
    if (period == Period.day) {
      return (label: dayLabel(date, year: true), sub: date == today ? 'Today so far' : date == addDays(today, -1) ? 'Yesterday' : weekdaysLong[weekdayIndex(date)]);
    }
    if (month) {
      final d = parseYmd(date);
      final cur = date.substring(0, 7) == today.substring(0, 7);
      return (label: '${monthsLong[d.month - 1]} ${d.year}', sub: cur ? 'This month so far' : 'Whole month');
    }
    final from = mondayOf(date);
    var to = addDays(from, 6);
    final part = to.compareTo(today) > 0;
    if (part) to = today;
    return (label: '${dayLabel(from)} – ${dayLabel(to)}', sub: part ? 'This week so far' : from == mondayOf(addDays(today, -7)) ? 'Last week' : 'Monday to Sunday');
  }

  void _shift(int n) {
    final today = todayYmd();
    if (month) {
      final d = parseYmd(date);
      final next = ymd(DateTime(d.year, d.month + n, 1));
      if (next.substring(0, 7).compareTo(today.substring(0, 7)) > 0) return;
      if (ymd(DateTime(d.year, d.month + n + 1, 0)).compareTo(kWorkbookStart) < 0) return;
      haptic();
      setState(() => date = next.substring(0, 7) == today.substring(0, 7) ? today : next);
      return;
    }
    final next = addDays(date, week ? 7 * n : n);
    if (next.compareTo(today) > 0 && (!week || mondayOf(next).compareTo(today) > 0)) return;
    if (next.compareTo(kWorkbookStart) < 0 && (!week || addDays(mondayOf(next), 6).compareTo(kWorkbookStart) < 0)) return;
    haptic();
    setState(() => date = next.compareTo(today) > 0 ? today : next);
  }

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final today = todayYmd();
    final rg = _range();
    final data = ref.watch(reportProvider(q));
    final nextOk = month ? date.substring(0, 7).compareTo(today.substring(0, 7)) < 0 : week ? mondayOf(date).compareTo(mondayOf(today)) < 0 : date.compareTo(today) < 0;
    final prevOk = month ? monthSpan(date).from.compareTo(kWorkbookStart) > 0 : date.compareTo(kWorkbookStart) > 0;

    return TabPage(tab: 1, children: [
      const ScreenHeader(title: 'Stats'),
      _Segment(labels: const ['Day', 'Week', 'Month'], index: period.index, onChanged: (i) { haptic(); setState(() => period = Period.values[i]); }),
      Row(children: [
        _Nav(Icons.chevron_left_rounded, prevOk ? () => _shift(-1) : null),
        Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              final d = await showDatePicker(context: context, initialDate: parseYmd(date), firstDate: parseYmd(kWorkbookStart), lastDate: parseYmd(today));
              if (d != null) setState(() => date = ymd(d));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(children: [
                Text(rg.label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
                Text(rg.sub, style: TextStyle(color: b.muted, fontSize: 13)),
              ]),
            ),
          ),
        ),
        _Nav(Icons.chevron_right_rounded, nextOk ? () => _shift(1) : null),
      ]),
      ...data.when(
        data: (d) => _body(context, d),
        loading: () => [const Skeleton(height: 90, radius: 22), const Skeleton(height: 240), const Skeleton(height: 180)],
        error: (e, _) => [Callout(tone: CalloutTone.bad, title: 'Could not build this report.', lines: ['$e'])],
      ),
    ]);
  }

  List<Widget> _body(BuildContext context, ReportData d) {
    final b = context.brand;
    final r = d.report, t = r.totals;
    final share = t.income > 0 ? (t.loans / t.income * 100).round() : null;
    final prevInc = r.prev?.income ?? 0;
    final change = prevInc > 0 ? ((t.income - prevInc) / prevInc * 100).round() : null;
    Widget kpi(String label, String value, {Color? color, String? foot}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: TextStyle(color: b.muted, fontWeight: FontWeight.w600, fontSize: 13)),
              FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: num(TextStyle(fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.4, color: color)))),
              if (foot != null) Text(foot, style: TextStyle(color: b.muted, fontSize: 11.5, fontWeight: FontWeight.w600)),
            ]),
          ),
        );

    return [
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        child: Row(children: [
          kpi('Income', fmt(t.income), foot: change == null ? null : '${change >= 0 ? '▲' : '▼'} ${change.abs()}% vs before'),
          kpi('Net cash', signed(t.net), color: t.net > 0 ? b.t : t.net < 0 ? b.o : null),
          kpi('Balance', fmt(r.totalBalance)),
        ]),
      ),
      if (period == Period.day)
        AppCard(
          onTap: () => showDaySheet(context, date),
          padding: const EdgeInsets.fromLTRB(18, 14, 14, 14),
          child: Row(children: [
            Icon(Icons.edit_note_rounded, color: b.accent, size: 26),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text("This day's records", style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              Text('See every entry, fix an amount or remove one', style: TextStyle(color: b.muted, fontSize: 13)),
            ])),
            Icon(Icons.chevron_right_rounded, color: b.muted),
          ]),
        ),
      if (r.missingIncome.isNotEmpty)
        Callout(
          tone: CalloutTone.warn,
          title: period != Period.day ? 'Income missing for ${r.missingIncome.length} day${r.missingIncome.length > 1 ? 's' : ''}' : 'Income is not entered for this day',
          lines: const ['Cash and balance may be off.'],
          onTap: () {
            ref.read(addPrefillProvider.notifier).set(AddPrefill(EntryType.income, date: r.missingIncome.first, stamp: DateTime.now().microsecondsSinceEpoch));
            ref.read(tabProvider.notifier).go(2);
          },
        ),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionHead('Cash flow'),
        AppCard(
          child: Column(children: [
            SplitBar(parts: [SplitPart(t.cash.clamp(0, 1 << 40).toDouble(), b.x), SplitPart(t.loans.toDouble(), b.o)]),
            const SizedBox(height: 14),
            _Flow('x', 'Income', fmt(t.income)),
            _Flow('o', 'On credit${share == null ? '' : ' ($share%)'}', fmt(t.loans), indent: true),
            _Flow(null, 'Cash received', fmt(t.cash), indent: true),
            _Flow('t', 'Debts collected', '+${fmt(t.collected)}'),
            _Flow('s', 'Expenses', '−${fmt(t.expenses)}'),
            Divider(height: 22, thickness: 2, color: b.ink),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('Net cash', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              Text(signed(t.net), style: num(TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: t.net < 0 ? b.o : b.t))),
            ]),
          ]),
        ),
      ]),
      if (week) ...[
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SectionHead('Day by day'),
          AppCard(padding: const EdgeInsets.fromLTRB(14, 14, 14, 10), child: _DayTable(r, onDay: (y) => showDaySheet(context, y))),
        ]),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SectionHead('Each day'),
          AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              BarChart(
                labels: [for (final x in r.days) shortDay(x.date)],
                bars: [
                  Series('x', 'Income', [for (final x in r.days) (x.income ?? 0).toDouble()]),
                  Series('o', 'On credit', [for (final x in r.days) x.loans.toDouble()]),
                  Series('s', 'Expenses', [for (final x in r.days) x.expenses.toDouble()]),
                ],
                tips: [for (final x in r.days) '${shortDay(x.date)} · Income ${x.income == null ? 'not entered' : fmt(x.income!)} · Credit ${fmt(x.loans)} · Expenses ${fmt(x.expenses)}'],
              ),
              const SizedBox(height: 10),
              const Wrap(spacing: 16, runSpacing: 6, children: [_Key('x', 'Income'), _Key('o', 'On credit'), _Key('s', 'Expenses')]),
            ]),
          ),
        ]),
      ],
      if (d.trend != null && period != Period.day)
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SectionHead(month ? 'Last 6 months' : 'Last 6 weeks'),
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                BarChart(
                  labels: [for (final w in d.trend!) w.label],
                  bars: [Series('x', 'Income', [for (final w in d.trend!) w.income.toDouble()]), Series('s', 'Expenses', [for (final w in d.trend!) w.expenses.toDouble()])],
                  line: Series('o', 'Debts owed', [for (final w in d.trend!) w.debtsOwed.toDouble()]),
                  tips: [for (final w in d.trend!) '${month ? '' : 'Week of '}${w.label} · Income ${fmt(w.income)} · Expenses ${fmt(w.expenses)} · Owed ${fmt(w.debtsOwed)}'],
                ),
                const SizedBox(height: 10),
                const Wrap(spacing: 16, runSpacing: 6, children: [_Key('x', 'Income'), _Key('s', 'Expenses'), _Key('o', 'Debts owed (line)')]),
              ]),
            ),
          ]),
      _Breakdown('Loans given', r.loansBy, 'o'),
      _Breakdown('Paid back', r.collBy, 't'),
      _Breakdown('Expenses', r.expBy, 's'),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SectionHead('Balance at end of ${month ? 'period' : week ? 'week' : 'day'}'),
        AppCard(
          child: Column(children: [
            SplitBar(parts: [SplitPart(r.cashEnd.clamp(0, 1 << 40).toDouble(), b.ink), SplitPart(r.debtsOwed.toDouble(), b.o, hollow: true)]),
            const SizedBox(height: 14),
            _Flow(null, 'Cash in hand', fmt(r.cashEnd)),
            _Flow(null, 'Customers owe us', fmt(r.debtsOwed)),
            Divider(height: 22, thickness: 2, color: b.ink),
            Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('Total balance', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              Text(fmt(r.totalBalance), style: num(const TextStyle(fontWeight: FontWeight.w800, fontSize: 20))),
            ]),
          ]),
        ),
      ]),
      if (r.owing.isNotEmpty)
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SectionHead('Who owes us', trailing: LinkButton('Open debts', onTap: () => ref.read(tabProvider.notifier).go(3))),
          for (final (i, o) in r.owing.take(8).indexed)
            Padding(
              padding: EdgeInsets.only(bottom: i == 7 || i == r.owing.length - 1 ? 0 : 10),
              child: CustomerRow(name: o.name, owed: o.owed, days: o.days, overdue: o.overdue, onTap: () => showPersonSheet(context, o.name)),
            ),
        ]),
      if (d.insights.isNotEmpty)
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SectionHead('What stood out'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Column(children: [
              for (final (i, x) in d.insights.indexed)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  decoration: BoxDecoration(border: i == d.insights.length - 1 ? null : Border(bottom: BorderSide(color: b.line))),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Padding(padding: const EdgeInsets.only(top: 6, right: 12), child: Container(width: 10, height: 10, decoration: BoxDecoration(shape: BoxShape.circle, color: switch (x.tone) { Tone.good => b.t, Tone.warn => b.o, Tone.info => b.muted }))),
                    Expanded(child: Text(x.text, style: const TextStyle(fontSize: 15.5, height: 1.35))),
                  ]),
                ),
            ]),
          ),
        ]),
      AppButton(label: 'Share this report', secondary: true, icon: const Icon(Icons.ios_share_rounded, size: 20), onTap: () => SharePlus.instance.share(ShareParams(text: _text(r)))),
    ];
  }

  String _text(Report r) {
    final t = r.totals;
    final rg = _range();
    return '$kAppName, ${month ? 'monthly' : week ? 'weekly' : 'daily'} report\n${rg.label}\n\n'
        'Income: ${fmt(t.income)} RWF\n  On credit: ${fmt(t.loans)}\n  Cash received: ${fmt(t.cash)}\nDebts collected: ${fmt(t.collected)}\nExpenses: ${fmt(t.expenses)}\nNet cash: ${signed(t.net)}'
        '\n\nCash in hand: ${fmt(r.cashEnd)}\nCustomers owe: ${fmt(r.debtsOwed)}\nTotal balance: ${fmt(r.totalBalance)} RWF'
        '${r.owing.isEmpty ? '' : '\n\nWho owes us:\n${r.owing.take(8).map((p) => '${p.name}: ${fmt(p.owed)}').join('\n')}'}';
  }
}

class _Segment extends StatelessWidget {
  const _Segment({required this.labels, required this.index, required this.onChanged});
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final n = labels.length;
    Widget seg(int i) => Expanded(
          child: GestureDetector(
            onTap: () => onChanged(i),
            behavior: HitTestBehavior.opaque,
            child: Container(
              height: 48, alignment: Alignment.center,
              child: AnimatedDefaultTextStyle(duration: const Duration(milliseconds: 200), style: TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: i == index ? Theme.of(context).colorScheme.onPrimary : b.muted), child: Text(labels[i])),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: b.surface2, borderRadius: BorderRadius.circular(20)),
      child: Stack(children: [
        AnimatedAlign(
          duration: const Duration(milliseconds: 380), curve: Curves.easeOutCubic, alignment: Alignment(-1 + 2 * index / (n - 1), 0),
          child: FractionallySizedBox(
            widthFactor: 1 / n,
            child: Container(
              height: 48,
              decoration: BoxDecoration(
                gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color.lerp(b.accent, Colors.white, .15)!, b.accent]),
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
        Row(children: [for (var i = 0; i < n; i++) seg(i)]),
      ]),
    );
  }
}

class _Nav extends StatelessWidget {
  const _Nav(this.icon, this.onTap);
  final IconData icon;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Opacity(
        opacity: onTap == null ? .3 : 1,
        child: Pressable(onTap: onTap, scale: .84, child: Container(width: 48, height: 48, decoration: BoxDecoration(shape: BoxShape.circle, color: context.brand.surface), child: Icon(icon, size: 28))),
      );
}

class _Flow extends StatelessWidget {
  const _Flow(this.kind, this.label, this.value, {this.indent = false});
  final String? kind;
  final String label, value;
  final bool indent;
  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(left: indent ? 28 : 0, top: 6, bottom: 6),
        child: Row(children: [
          SizedBox(width: 22, child: kind == null ? null : ShapeMark(kind!)),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15.5, color: indent ? context.brand.muted : null))),
          Text(value, style: num(const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5))),
        ]),
      );
}

class _Key extends StatelessWidget {
  const _Key(this.kind, this.label);
  final String kind, label;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [ShapeMark(kind, size: 16), const SizedBox(width: 6), Text(label, style: TextStyle(color: context.brand.muted, fontSize: 13, fontWeight: FontWeight.w600))]);
}

class _DayTable extends StatelessWidget {
  const _DayTable(this.r, {this.onDay});
  final Report r;
  final void Function(String date)? onDay;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    Widget cell(String s, {bool head = false, bool bold = false, Color? color, bool first = false}) => Expanded(
          flex: first ? 13 : 10,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(s, textAlign: first ? TextAlign.left : TextAlign.right, style: num(TextStyle(fontSize: 13.5, fontWeight: head || bold ? FontWeight.w800 : FontWeight.w600, color: color ?? (head ? b.muted : null)))),
          ),
        );
    Widget row(List<Widget> cells, {Border? border, String? date}) {
      final r = Container(decoration: BoxDecoration(border: border), child: Row(children: cells));
      return date == null || onDay == null ? r : InkWell(onTap: () => onDay!(date), child: r);
    }
    final t = r.totals;
    return Column(children: [
      row([cell('Day', head: true, first: true), cell('Income', head: true), cell('Credit', head: true), cell('Paid', head: true), cell('Exp.', head: true), cell('Net', head: true)], border: Border(bottom: BorderSide(color: b.ink, width: 2))),
      for (final x in r.days)
        row([
          cell(shortDay(x.date), first: true),
          cell(x.income == null ? '?' : short(x.income!), color: x.income == null ? b.o : null),
          cell(short(x.loans)), cell(short(x.collected)), cell(short(x.expenses)),
          cell(short(x.net), color: x.net < 0 ? b.o : null),
        ], border: Border(bottom: BorderSide(color: b.line)), date: x.date),
      row([cell('Total', bold: true, first: true), cell(short(t.income), bold: true), cell(short(t.loans), bold: true), cell(short(t.collected), bold: true), cell(short(t.expenses), bold: true), cell(short(t.net), bold: true)], border: Border(top: BorderSide(color: b.ink, width: 2))),
      Padding(padding: const EdgeInsets.only(top: 8), child: Align(alignment: Alignment.centerLeft, child: Text('A ? means that day’s income was not entered. Tap a day to edit its records.', style: TextStyle(color: b.muted, fontSize: 12.5)))),
    ]);
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown(this.title, this.map, this.kind);
  final String title, kind;
  final Map<String, int> map;
  @override
  Widget build(BuildContext context) {
    if (map.isEmpty) return const SizedBox.shrink();
    final b = context.brand;
    final e = map.entries.toList()..sort((a, c) => c.value.compareTo(a.value));
    final max = e.first.value;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SectionHead(title),
      AppCard(
        child: Column(children: [
          for (final x in e.take(8))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Column(children: [
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  Flexible(child: Text(x.key, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5))),
                  Text(fmt(x.value), style: num(const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5))),
                ]),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: (x.value / max).clamp(.03, 1)), duration: const Duration(milliseconds: 600), curve: Curves.easeOutCubic,
                    builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 8, backgroundColor: b.surface2, color: b.shape(kind)),
                  ),
                ),
              ]),
            ),
        ]),
      ),
    ]);
  }
}
