enum EntryType { income, loan, payment, expense }

EntryType entryTypeOf(String s) => EntryType.values.firstWhere((e) => e.name == s);

class Entry {
  const Entry({
    required this.id,
    required this.type,
    required this.date,
    required this.who,
    required this.amount,
    required this.note,
    required this.createdAt,
    required this.createdBy,
  });

  final String id;
  final EntryType type;
  final String date; // yyyy-MM-dd
  final String who; // person (loan, payment) or category (expense); empty for income
  final int amount;
  final String note;
  final double createdAt; // ms since epoch
  final String createdBy;

  factory Entry.fromJson(Map<String, dynamic> j) => Entry(
        id: j['id'] as String,
        type: entryTypeOf(j['type'] as String),
        date: j['date'] as String,
        who: (j['who'] as String?) ?? '',
        amount: (j['amount'] as num).round(),
        note: (j['note'] as String?) ?? '',
        createdAt: ((j['createdAt'] as num?) ?? 0).toDouble(),
        createdBy: (j['createdBy'] as String?) ?? '',
      );
}

class Person {
  const Person({required this.name, this.notes = ''});
  final String name;
  final String notes;

  /// "078 812 3456" or "+250 788 123 456" -> 250788123456, or '' when there is no usable number.
  String get phone => phoneFrom(notes);
}

String phoneFrom(String notes) {
  final m = RegExp(r'\+?\d[\d\s\-]{7,16}\d').firstMatch(notes);
  if (m == null) return '';
  var d = m[0]!.replaceAll(RegExp(r'\D'), '');
  if (d.length == 10 && d.startsWith('0')) {
    d = '250${d.substring(1)}';
  } else if (d.length == 9) {
    d = '250$d';
  }
  return d.length >= 11 && d.length <= 15 ? d : '';
}

/// One money movement as the reports see it.
class MoneyLine {
  const MoneyLine(this.date, this.who, this.amount);
  final String date; // '' = no date
  final String who;
  final int amount;
}

/// Everything the reports need, built from the local database.
class LedgerData {
  const LedgerData({
    required this.debts,
    required this.pays,
    required this.exps,
    required this.income,
    required this.opening,
    required this.overdueDays,
  });
  final List<MoneyLine> debts;
  final List<MoneyLine> pays;
  final List<MoneyLine> exps;
  final Map<String, int> income; // yyyy-MM-dd -> total income typed for that day
  final int opening;
  final int overdueDays;
}
