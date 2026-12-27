import 'package:flutter_test/flutter_test.dart';
import 'package:ibg_hub/core/widgets/debt_widgets.dart';
import 'package:ibg_hub/domain/ledger.dart';
import 'package:ibg_hub/domain/models.dart';
import 'package:ibg_hub/domain/report.dart';

/// Numbers worked out by hand. Week Mon 24 Nov to Sun 30 Nov 2026.
LedgerData sample() => const LedgerData(
      debts: [MoneyLine('2026-11-24', 'Patrick', 10000), MoneyLine('2026-11-24', 'Eric', 5000), MoneyLine('2026-11-26', 'Patrick', 4000)],
      pays: [MoneyLine('2026-11-25', 'Patrick', 12000), MoneyLine('2026-11-27', 'Eric', 1000)],
      exps: [MoneyLine('2026-11-24', 'Electricity', 3000), MoneyLine('2026-11-27', 'Snacks', 2000)],
      income: {'2026-11-23': 8000, '2026-11-24': 20000, '2026-11-25': 9000, '2026-11-26': 15000, '2026-11-27': 12000},
      opening: 1000,
      overdueDays: 14,
    );

void main() {
  test('one day: income 20,000 with 15,000 on credit', () {
    final r = summarize(sample(), from: '2026-11-24', to: '2026-11-24', today: '2026-11-30');
    expect(r.totals.income, 20000);
    expect(r.totals.loans, 15000);
    expect(r.totals.cash, 5000);
    expect(r.totals.expenses, 3000);
    expect(r.totals.net, 2000); // 5000 cash + 0 collected - 3000
    expect(r.prev!.income, 8000); // 23 Nov
  });

  test('week totals, cash in hand and who owes', () {
    final r = summarize(sample(), from: '2026-11-24', to: '2026-11-30', today: '2026-11-30');
    expect(r.totals.income, 56000);
    expect(r.totals.loans, 19000);
    expect(r.totals.collected, 13000);
    expect(r.totals.expenses, 5000);
    expect(r.totals.net, 56000 - 19000 + 13000 - 5000);
    // cash in hand = opening 1,000 + all income 64,000 - loans 19,000 + paid 13,000 - expenses 5,000
    expect(r.cashEnd, 54000);
    // Patrick: lent 14,000 paid 12,000 -> owes 2,000. Eric: lent 5,000 paid 1,000 -> owes 4,000
    expect(r.owing.map((o) => '${o.name}:${o.owed}').toList(), ['Eric:4000', 'Patrick:2000']);
    expect(r.debtsOwed, 6000);
    expect(r.totalBalance, 60000);
    expect(r.missingIncome, ['2026-11-28', '2026-11-29', '2026-11-30']);
  });

  test('payments clear the oldest debt first, so age follows the oldest unpaid one', () {
    final st = computeState(const [MoneyLine('2026-11-01', 'A', 1000), MoneyLine('2026-11-10', 'A', 1000)], const [MoneyLine('2026-11-12', 'A', 1000)]);
    expect(st['a']!.owed, 1000);
    expect(st['a']!.oldest, '2026-11-10');
  });

  test('a loan from an earlier month is overdue, one from this month is not', () {
    final d = LedgerData(debts: const [MoneyLine('2026-11-28', 'Old', 500), MoneyLine('2026-12-01', 'New', 300)], pays: const [], exps: const [], income: const {}, opening: 0, overdueDays: 14);
    final r = summarize(d, from: '2026-12-05', to: '2026-12-05', today: '2026-12-05');
    expect(r.owing.firstWhere((o) => o.name == 'Old').overdue, true);
    expect(r.owing.firstWhere((o) => o.name == 'New').overdue, false);
    expect(insightsFor(r, week: false).any((i) => i.text.contains('overdue')), true);
  });

  test('each loan is overdue on its own: only the part from an earlier month counts', () {
    final d = LedgerData(
      debts: const [MoneyLine('2026-11-10', 'Mix', 10000), MoneyLine('2026-12-02', 'Mix', 50000), MoneyLine('2026-12-03', 'Fresh', 7000)],
      pays: const [MoneyLine('2026-11-20', 'Mix', 2000)], exps: const [], income: const {}, opening: 0, overdueDays: 14,
    );
    final r = summarize(d, from: '2026-12-05', to: '2026-12-05', today: '2026-12-05');
    final mix = r.owing.firstWhere((o) => o.name == 'Mix');
    expect(mix.owed, 58000);
    expect(mix.overdue, true);
    expect(mix.overdueAmount, 8000); // payments clear the oldest loan first: 10,000 - 2,000 still late
    final fresh = r.owing.firstWhere((o) => o.name == 'Fresh');
    expect(fresh.overdue, false);
    expect(fresh.overdueAmount, 0);
  });

  test('a December loan turns overdue on 1 January, not before', () {
    expect(isOverdue('2026-12-31', '2026-12-31'), false);
    expect(isOverdue('2026-12-31', '2027-01-01'), true);
    expect(dueDateOf('2026-12-15'), '2026-12-31');
    expect(dueDateOf('2027-02-03'), '2027-02-28');
  });

  test('debtors are listed from the biggest amount owed down to the smallest, overdue or not', () {
    final rows = [
      (name: 'Small late', owed: 5000, overdue: true),
      (name: 'Big', owed: 90000, overdue: false),
      (name: 'Paid', owed: 0, overdue: false),
      (name: 'Mid', owed: 20000, overdue: true),
    ]..sort(compareDebtors);
    expect(rows.map((r) => r.name).toList(), ['Big', 'Mid', 'Small late', 'Paid']);
  });

  test('customers with part of their debt overdue only count that part as late', () {
    final b = ageBuckets([(owed: 60000, days: 40, overdue: true, overdueAmount: 10000), (owed: 7000, days: 2, overdue: false, overdueAmount: 0)]);
    expect(b.late, 10000);
    expect(b.fresh, 57000);
    expect(b.lateCount, 1);
  });

  test('weekly trend lines up with the weekly report', () {
    final r = summarize(sample(), from: '2026-11-24', to: '2026-11-30', today: '2026-11-30');
    final t = weeklyTrend(sample(), r, count: 2, today: '2026-11-30');
    expect(t.last.income, 56000);
    expect(t.last.debtsOwed, 6000);
    expect(t.first.income, 8000);
  });

  test('a month report counts only that month, but earlier loans stay in what customers owe', () {
    final d = LedgerData(
      debts: const [MoneyLine('2026-11-20', 'Old', 500), MoneyLine('2026-12-02', 'New', 300)],
      pays: const [MoneyLine('2026-12-04', 'Old', 100)],
      exps: const [MoneyLine('2026-12-03', 'Soap', 50)],
      income: const {'2026-11-04': 1000, '2026-12-02': 900, '2026-12-04': 700},
      opening: 0, overdueDays: 14,
    );
    final m = monthSpan('2026-12-05', today: '2026-12-05');
    final r = summarize(d, from: m.from, to: m.to, today: '2026-12-05', prevRange: previousMonthSpan(m.from, m.to));
    expect(m.from, '2026-12-01');
    expect(r.totals.income, 1600);
    expect(r.totals.loans, 300); // the November loan is not a December loan
    expect(r.totals.collected, 100);
    expect(r.totals.expenses, 50);
    expect(r.debtsOwed, 400 + 300); // Old still owes 400, New owes 300
    expect(r.prev!.income, 1000);
    expect(previousMonthSpan('2026-03-01', '2026-03-31').to, '2026-02-28');
  });
}
