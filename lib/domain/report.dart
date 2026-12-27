import '../core/config.dart';
import '../core/utils/dates.dart';
import '../core/utils/format.dart';
import 'ledger.dart';
import 'models.dart';

class DayRow {
  const DayRow({
    required this.date, required this.income, required this.loans,
    required this.collected, required this.expenses, required this.cash, required this.net,
  });
  final String date;
  final int? income; // null = not entered
  final int loans, collected, expenses, cash, net;
}

class Totals {
  const Totals({
    required this.income, required this.loans, required this.collected,
    required this.expenses, required this.cash, required this.net,
  });
  final int income, loans, collected, expenses, cash, net;
}

class Owing {
  const Owing(this.name, this.owed, this.days, this.overdue, [int? overdueAmount]) : overdueAmount = overdueAmount ?? (overdue ? owed : 0);
  final String name;
  final int owed;
  final int? days;
  final bool overdue;
  /// The part of [owed] that comes from loans of earlier months.
  final int overdueAmount;
}

class Report {
  const Report({
    required this.from, required this.to, required this.days, required this.totals,
    required this.loansBy, required this.collBy, required this.expBy,
    required this.cashEnd, required this.owing, required this.debtsOwed,
    required this.overdueDays, required this.missingIncome, required this.prev, required this.partial,
  });
  final String from, to;
  final List<DayRow> days;
  final Totals totals;
  final Map<String, int> loansBy, collBy, expBy;
  final int cashEnd; // cash in hand at the end of the period
  final List<Owing> owing;
  final int debtsOwed;
  final int overdueDays;
  final List<String> missingIncome;
  final Totals? prev;
  final bool partial;

  int get totalBalance => cashEnd + debtsOwed;
  List<Owing> get overdue => owing.where((o) => o.overdue).toList();
}

class TrendWeek {
  const TrendWeek(this.label, this.income, this.expenses, this.debtsOwed);
  final String label;
  final int income, expenses, debtsOwed;
}

enum Tone { good, warn, info }

class Insight {
  const Insight(this.tone, this.text);
  final Tone tone;
  final String text;
}

/// Pure: every number comes from [d]. A direct port of summarize_() in the Apps Script.
Report summarize(LedgerData d, {required String from, required String to, String? today, bool noPrev = false, ({String from, String to})? prevRange}) {
  final todayK = today ?? todayYmd();
  int sum(Iterable<MoneyLine> rows) => rows.fold(0, (a, r) => a + r.amount);
  bool within(MoneyLine r) => r.date.isNotEmpty && r.date.compareTo(from) >= 0 && r.date.compareTo(to) <= 0;
  bool since(MoneyLine r) => r.date.isNotEmpty && r.date.compareTo(kWorkbookStart) >= 0 && r.date.compareTo(to) <= 0;
  bool upto(MoneyLine r) => r.date.isEmpty || r.date.compareTo(to) <= 0;
  Iterable<MoneyLine> on(List<MoneyLine> rows, String k) => rows.where((r) => r.date == k);

  final days = <DayRow>[];
  final missing = <String>[];
  for (var x = from; x.compareTo(to) <= 0; x = addDays(x, 1)) {
    final inc = d.income[x];
    final loans = sum(on(d.debts, x)), collected = sum(on(d.pays, x)), expenses = sum(on(d.exps, x));
    final cash = (inc ?? 0) - loans;
    days.add(DayRow(date: x, income: inc, loans: loans, collected: collected, expenses: expenses, cash: cash, net: cash + collected - expenses));
    if (inc == null && x.compareTo(todayK) <= 0) missing.add(x);
  }
  final income = days.fold(0, (a, x) => a + (x.income ?? 0));
  final loans = days.fold(0, (a, x) => a + x.loans);
  final collected = days.fold(0, (a, x) => a + x.collected);
  final expenses = days.fold(0, (a, x) => a + x.expenses);
  final cash = income - loans;
  final tot = Totals(income: income, loans: loans, collected: collected, expenses: expenses, cash: cash, net: cash + collected - expenses);

  Map<String, int> group(List<MoneyLine> rows) {
    final m = <String, int>{};
    for (final r in rows.where(within)) {
      final g = r.who.isEmpty ? '(none)' : r.who;
      m[g] = (m[g] ?? 0) + r.amount;
    }
    return m;
  }

  final incAll = d.income.entries
      .where((e) => e.key.compareTo(kWorkbookStart) >= 0 && e.key.compareTo(to) <= 0)
      .fold(0, (a, e) => a + e.value);
  final cashEnd = d.opening + incAll - sum(d.debts.where(since)) + sum(d.pays.where(since)) - sum(d.exps.where(since));

  final st = computeState(d.debts.where(upto).toList(), d.pays.where(upto).toList());
  final owing = st.values.where((p) => p.owed > 0).toList()..sort((a, b) => b.owed.compareTo(a.owed));
  final owingList = owing.map((p) {
    final age = ageOf(p.oldest, to);
    final od = p.overdueAmount(to);
    return Owing(p.name, p.owed, age, od > 0, od);
  }).toList();

  Totals? prev;
  if (!noPrev) {
    final len = daysBetween(from, to) + 1;
    final pr = prevRange ?? (from: addDays(from, -len), to: addDays(from, -1));
    prev = summarize(d, from: pr.from, to: pr.to, today: todayK, noPrev: true).totals;
  }
  return Report(
    from: from, to: to, days: days, totals: tot,
    loansBy: group(d.debts), collBy: group(d.pays), expBy: group(d.exps),
    cashEnd: cashEnd, owing: owingList, debtsOwed: owingList.fold(0, (a, p) => a + p.owed),
    overdueDays: d.overdueDays, missingIncome: missing, prev: prev, partial: to.compareTo(todayK) >= 0,
  );
}

/// The first and last day of the month holding [y] (the last day is cut at [today]).
({String from, String to}) monthSpan(String y, {String? today}) {
  final d = parseYmd(y);
  var from = ymd(DateTime(d.year, d.month, 1));
  if (from.compareTo(kWorkbookStart) < 0) from = kWorkbookStart;
  var to = ymd(DateTime(d.year, d.month + 1, 0));
  if (today != null && to.compareTo(today) > 0) to = today;
  return (from: from, to: to);
}

/// The month before [y]'s month, cut to the same number of days so a part month compares fairly.
({String from, String to}) previousMonthSpan(String y, String to) {
  final d = parseYmd(y);
  final from = ymd(DateTime(d.year, d.month - 1, 1));
  final lastPrev = DateTime(d.year, d.month, 0).day;
  final day = parseYmd(to).day;
  return (from: from, to: ymd(DateTime(d.year, d.month - 1, day > lastPrev ? lastPrev : day)));
}

/// The [count] months ending with the month of [r], oldest first.
List<TrendWeek> monthlyTrend(LedgerData d, Report r, {int count = 6, String? today}) {
  final out = <TrendWeek>[];
  final base = parseYmd(r.from);
  for (var i = count - 1; i >= 0; i--) {
    final m = DateTime(base.year, base.month - i, 1);
    final span = monthSpan(ymd(m), today: today);
    final w = summarize(d, from: span.from, to: span.to, today: today, noPrev: true);
    out.add(TrendWeek(months3[m.month - 1], w.totals.income, w.totals.expenses, w.debtsOwed));
  }
  return out;
}

/// The [count] weeks ending with the week of [r], oldest first.
List<TrendWeek> weeklyTrend(LedgerData d, Report r, {int count = 6, String? today}) {
  final out = <TrendWeek>[];
  for (var i = count - 1; i >= 0; i--) {
    final from = addDays(r.from, -7 * i);
    final w = summarize(d, from: from, to: addDays(from, 6), today: today, noPrev: true);
    out.add(TrendWeek(dayMonth(from), w.totals.income, w.totals.expenses, w.debtsOwed));
  }
  return out;
}

/// [week] is true for any period longer than a day; [month] picks the wording for a month.
List<Insight> insightsFor(Report r, {required bool week, bool month = false}) {
  final out = <Insight>[];
  final t = r.totals, p = r.prev;
  if (r.missingIncome.isNotEmpty) {
    out.add(Insight(
        Tone.warn,
        week
            ? 'Total income is missing for ${r.missingIncome.length} day(s): ${r.missingIncome.take(5).map(dayMonth).join(', ')}. Enter 0 for days you were closed.'
            : 'Total income was not entered for this day, so cash and balance may be understated.'));
  }
  if (t.net < 0) {
    out.add(Insight(Tone.warn, 'Cash in hand went down by ${fmt(-t.net)} RWF.'));
  } else if (t.net > 0) {
    out.add(Insight(Tone.good, 'Cash in hand went up by ${fmt(t.net)} RWF.'));
  }
  if (t.income > 0) {
    final share = (t.loans / t.income * 100).round();
    out.add(share >= 30
        ? Insight(Tone.warn, '$share% of income went on credit (${fmt(t.loans)} RWF). Only ${fmt(t.cash)} RWF came in as cash.')
        : Insight(Tone.good, 'Only $share% of income went on credit.'));
    if (t.expenses > 0) {
      final ep = (t.expenses / t.income * 100).round();
      out.add(Insight(ep >= 50 ? Tone.warn : Tone.info, 'Expenses took $ep% of income.'));
    }
  }
  if (p != null && p.income > 0) {
    final ch = ((t.income - p.income) / p.income * 100).round();
    out.add(Insight(ch >= 0 ? Tone.good : Tone.warn,
        'Income ${ch >= 0 ? 'up' : 'down'} ${ch.abs()}% vs ${month ? 'the same days last month' : week ? 'the week before' : 'the day before'} (${fmt(p.income)} RWF).'));
  }
  final move = t.loans - t.collected;
  if (t.loans != 0 || t.collected != 0) {
    out.add(move > 0
        ? Insight(Tone.warn, 'Customer debt grew by ${fmt(move)} RWF (lent ${fmt(t.loans)}, collected ${fmt(t.collected)}).')
        : move < 0
            ? Insight(Tone.good, 'Customer debt fell by ${fmt(-move)} RWF (collected more than lent).')
            : const Insight(Tone.info, 'Debt unchanged (lent = collected).'));
  }
  final od = r.overdue;
  if (od.isNotEmpty) {
    out.add(Insight(Tone.warn,
        '${od.length} overdue (loans from an earlier month): ${od.take(3).map((o) => '${o.name} ${fmt(o.owed)} (${o.days}d)').join(', ')}${od.length > 3 ? ' …' : ''}.'));
  }
  if (week) {
    final withInc = r.days.where((x) => x.income != null).toList();
    if (withInc.length > 1) {
      final best = withInc.reduce((a, b) => b.income! > a.income! ? b : a);
      final worst = withInc.reduce((a, b) => b.income! < a.income! ? b : a);
      out.add(Insight(Tone.good, 'Best day: ${shortDay(best.date)} (${fmt(best.income!)}). Slowest: ${shortDay(worst.date)} (${fmt(worst.income!)}).'));
    }
  }
  if (t.income == 0 && t.loans == 0 && t.collected == 0 && t.expenses == 0) {
    out.add(const Insight(Tone.info, 'No activity recorded for this period.'));
  }
  return out.take(8).toList();
}
