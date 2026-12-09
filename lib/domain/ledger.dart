import '../core/utils/dates.dart';
import 'models.dart';

class OpenDebt {
  OpenDebt(this.date, this.amount, this.remaining);
  final String date;
  final int amount;
  int remaining;
}

class PersonState {
  PersonState(this.name);
  final String name;
  int owed = 0;
  int overpaid = 0;
  String? oldest; // date of the oldest unpaid debt
  final List<OpenDebt> debts = [];
}

/// Payments clear the oldest debts first. Same rule as the Google Sheet script.
Map<String, PersonState> computeState(List<MoneyLine> debts, List<MoneyLine> pays) {
  final paid = <String, int>{};
  for (final r in pays) {
    final k = r.who.toLowerCase();
    paid[k] = (paid[k] ?? 0) + r.amount;
  }
  final people = <String, PersonState>{};
  for (final r in debts) {
    final k = r.who.toLowerCase();
    people.putIfAbsent(k, () => PersonState(r.who)).debts.add(OpenDebt(r.date, r.amount, r.amount));
  }
  people.forEach((k, p) {
    p.debts.sort((a, b) => a.date.compareTo(b.date)); // '' (no date) sorts first
    var pool = paid[k] ?? 0;
    for (final d in p.debts) {
      final use = d.remaining < pool ? d.remaining : pool;
      d.remaining -= use;
      pool -= use;
    }
    p.overpaid = pool;
    p.owed = p.debts.fold(0, (s, d) => s + d.remaining);
    final open = p.debts.where((d) => d.remaining > 0 && d.date.isNotEmpty);
    p.oldest = open.isEmpty ? null : open.map((d) => d.date).reduce((a, b) => a.compareTo(b) <= 0 ? a : b);
  });
  return people;
}

/// Overdue means the oldest unpaid loan was taken in an earlier calendar month than today.
bool isOverdue(String? oldest, String today) => oldest != null && oldest.length >= 7 && oldest.substring(0, 7).compareTo(today.substring(0, 7)) < 0;

int? ageOf(String? oldest, String to) => oldest == null ? null : daysBetween(oldest, to);

/// English + Kinyarwanda reminder texts.
({String en, String rw}) reminderTexts({
  required String name,
  required int owed,
  required String center,
  String? oldest,
  required String Function(int) money,
}) {
  final since = oldest != null ? ' (oldest debt from ${dayLabel(oldest, year: true)})' : '';
  return (
    en: 'Hello $name, a friendly reminder that you owe ${money(owed)} RWF at $center$since. Please pay as soon as you can. Thank you.',
    rw: 'Muraho $name, turakwibutsa ko ufite umwenda wa ${money(owed)} RWF muri $center. Nyamuneka wawishyura vuba bishoboka. Murakoze.',
  );
}
