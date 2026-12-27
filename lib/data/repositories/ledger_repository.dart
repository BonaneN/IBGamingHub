import 'package:uuid/uuid.dart';

import '../../core/config.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/format.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';
import '../remote/remote_api.dart';

class AddResult {
  const AddResult.ok(this.message, {this.lines = const [], this.warn = '', this.entryId})
      : ok = true,
        error = null;
  const AddResult.fail(this.error)
      : ok = false,
        message = '',
        lines = const [],
        warn = '',
        entryId = null;
  final bool ok;
  final String message;
  final List<String> lines;
  final String warn;
  final String? entryId;
  final String? error;
}

class PersonView {
  const PersonView({required this.person, required this.owed, required this.lent, required this.paid, this.days, this.overdue = false, int? overdueAmount})
      : overdueAmount = overdueAmount ?? (overdue ? owed : 0);
  final Person person;
  final int owed, lent, paid;
  final int? days;
  final bool overdue;
  /// The part of [owed] that comes from loans of earlier months.
  final int overdueAmount;
  String get name => person.name;
}

class PersonDetail {
  const PersonDetail({required this.view, required this.open, required this.payments, required this.reminderEn, required this.reminderRw});
  final PersonView view;
  final List<OpenDebt> open;
  final List<Entry> payments;
  final String reminderEn, reminderRw;
}

/// The books as the server last told us.
class Snapshot {
  const Snapshot({
    required this.entries, required this.people, required this.categories,
    required this.center, required this.opening, required this.overdueDays, required this.fetchedAt,
  });
  final List<Entry> entries;
  final List<Person> people;
  final List<String> categories;
  final String center;
  final int opening, overdueDays;
  final DateTime fetchedAt;

  factory Snapshot.fromJson(Map<String, dynamic> d) {
    List<Map<String, dynamic>> list(String k) => ((d[k] as List?) ?? const []).cast<Map<String, dynamic>>();
    return Snapshot(
      entries: list('entries').map(Entry.fromJson).toList(),
      people: list('people').map((p) => Person(name: p['name'] as String, notes: (p['notes'] as String?) ?? '')).toList(),
      categories: ((d['categories'] as List?) ?? const []).cast<String>(),
      center: (d['center'] as String?) ?? 'our gaming center',
      opening: ((d['opening'] as num?) ?? 0).round(),
      overdueDays: ((d['overdueDays'] as num?) ?? 14).round(),
      fetchedAt: DateTime.now(),
    );
  }
}

/// The server could not be reached, or refused the request.
class ServerException implements Exception {
  ServerException(this.message, {this.offline = false, this.auth = false});
  final String message;
  final bool offline, auth;
  @override
  String toString() => message;
}

/// What the screens show in the little status icon.
class DataStatus {
  const DataStatus({this.busy = false, this.error, this.offline = false, this.lastOk});
  final bool busy, offline;
  final String? error;
  final DateTime? lastOk;
}

/// The rules of the books. Everything lives on the server; this keeps the latest copy in memory,
/// so every screen reads instantly and every change goes to the server first.
class LedgerRepository {
  LedgerRepository({required this.api, required this.user, this.onChanged, this.onStatus, this.onAuthLost});

  final RemoteApi api;
  final String user;
  final void Function()? onChanged;
  final void Function(DataStatus)? onStatus;
  final void Function()? onAuthLost;
  static const _uuid = Uuid();

  Snapshot? _snap;
  Future<Snapshot>? _loading;
  DateTime? _lastOk;

  void _status({bool busy = false, String? error, bool offline = false}) =>
      onStatus?.call(DataStatus(busy: busy, error: error, offline: offline, lastOk: _lastOk));

  Snapshot? get current => _snap;

  Snapshot _accept(ApiResponse r) {
    final s = Snapshot.fromJson(r.data);
    _snap = s;
    _lastOk = s.fetchedAt;
    _status();
    onChanged?.call();
    return s;
  }

  ServerException _fail(ApiResponse r) {
    if (r.isAuthError) onAuthLost?.call();
    _status(error: r.error, offline: r.offline);
    return ServerException(r.error ?? 'Something went wrong.', offline: r.offline, auth: r.isAuthError);
  }

  /// Loads the books from the server (once at a time).
  Future<Snapshot> refresh() => _loading ??= () async {
        _status(busy: true);
        try {
          final r = await api.call('pull');
          if (!r.ok) throw _fail(r);
          return _accept(r);
        } finally {
          _loading = null;
        }
      }();

  Future<Snapshot> _s() async => _snap ?? await refresh();

  // ---- reading
  Future<List<String>> categories() async => (await _s()).categories;
  Future<String> center() async => (await _s()).center;
  Future<DateTime?> lastPull() async => (await _s()).fetchedAt;

  /// Entries that count, ready for the reports.
  Future<LedgerData> ledger() async {
    final s = await _s();
    final debts = <MoneyLine>[], pays = <MoneyLine>[], exps = <MoneyLine>[];
    final inc = <String, Entry>{};
    for (final e in s.entries) {
      final row = MoneyLine(e.date, e.who, e.amount);
      switch (e.type) {
        case EntryType.loan: debts.add(row);
        case EntryType.payment: pays.add(row);
        case EntryType.expense: exps.add(row);
        case EntryType.income:
          final cur = inc[e.date];
          if (cur == null || e.createdAt >= cur.createdAt) inc[e.date] = e;
      }
    }
    return LedgerData(
      debts: debts, pays: pays, exps: exps,
      income: {for (final e in inc.entries) e.key: e.value.amount},
      opening: s.opening, overdueDays: s.overdueDays,
    );
  }

  Future<List<PersonView>> people() async {
    final d = await ledger();
    final s = await _s();
    final today = todayYmd();
    final st = computeState(d.debts, d.pays);
    int sumFor(List<MoneyLine> rows, String n) => rows.where((r) => r.who.toLowerCase() == n.toLowerCase()).fold(0, (a, r) => a + r.amount);
    final out = [
      for (final p in s.people)
        () {
          final x = st[p.name.toLowerCase()];
          final owed = x?.owed ?? 0;
          final age = owed > 0 ? ageOf(x?.oldest, today) : null;
          final od = owed > 0 ? (x?.overdueAmount(today) ?? 0) : 0;
          return PersonView(person: p, owed: owed, lent: sumFor(d.debts, p.name), paid: sumFor(d.pays, p.name), days: age, overdue: od > 0, overdueAmount: od);
        }()
    ]..sort((a, b) => b.owed != a.owed ? b.owed.compareTo(a.owed) : a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return out;
  }

  Future<PersonDetail?> personDetail(String name) async {
    final views = await people();
    final v = views.where((p) => p.name.toLowerCase() == name.toLowerCase()).firstOrNull;
    if (v == null) return null;
    final d = await ledger();
    final s = computeState(d.debts, d.pays)[v.name.toLowerCase()];
    final pays = (await _s()).entries.where((e) => e.type == EntryType.payment && e.who.toLowerCase() == v.name.toLowerCase()).take(8).toList();
    final t = reminderTexts(name: v.name, owed: v.owed, center: await center(), oldest: s?.oldest, money: fmt);
    return PersonDetail(
      view: v,
      open: (s?.debts ?? []).where((x) => x.remaining > 0).toList()..sort((a, b) => b.date.compareTo(a.date)),
      payments: pays, reminderEn: t.en, reminderRw: t.rw,
    );
  }

  Future<List<Entry>> recent({int limit = 15}) async => (await _s()).entries.take(limit).toList();

  /// Every entry that counts, newest first.
  Future<List<Entry>> allEntries() async => (await _s()).entries;

  // ---- writing
  Future<ApiResponse> _write(String action, Map<String, Object?> body) async {
    _status(busy: true);
    final r = await api.call(action, body);
    if (!r.ok) {
      final e = _fail(r);
      if (!r.isAuthError && r.code != 'rule') _status(error: e.message, offline: r.offline);
      return r;
    }
    _accept(r);
    return r;
  }

  String _failText(ApiResponse r) => r.offline ? 'No connection, so nothing was saved. Check your internet and try again.' : (r.error ?? 'Could not save.');

  Future<AddResult> addEntry({required EntryType type, required String date, String who = '', required int amount, String note = ''}) async {
    final today = todayYmd();
    if (!isYmd(date)) return const AddResult.fail('That date is not valid.');
    if (date.compareTo(today) > 0) return AddResult.fail('${dayLabel(date, year: true)} is in the future.');
    if (date.compareTo(kWorkbookStart) < 0) return AddResult.fail('The books start on ${dayLabel(kWorkbookStart, year: true)}.');
    if (amount < 0 || amount > 1000000000) return const AddResult.fail('Enter a valid amount.');
    if (type != EntryType.income && amount <= 0) return const AddResult.fail('The amount must be more than 0.');
    note = note.trim();
    if (note.length > 120) note = note.substring(0, 120);

    final d = await ledger();
    final s = await _s();
    var lines = <String>[];
    var warn = '';
    String message;
    String label = who.trim();

    switch (type) {
      case EntryType.income:
        final prev = d.income[date];
        final loans = d.debts.where((r) => r.date == date).fold(0, (a, r) => a + r.amount);
        message = 'Income saved: ${fmt(amount)} RWF for ${dayLabel(date, year: true)}${prev != null ? ' (was ${fmt(prev)})' : ''}';
        lines = ['Loans that day: ${fmt(loans)} RWF', 'Cash received: ${fmt(amount - loans)} RWF'];
        if (loans > amount) warn = 'Loans are more than the income. Check the numbers.';
        label = '';
      case EntryType.loan:
      case EntryType.payment:
        final p = s.people.where((p) => p.name.toLowerCase() == label.toLowerCase()).firstOrNull;
        if (p == null) return const AddResult.fail('Pick a registered person, or add them first.');
        label = p.name;
        final st = computeState(d.debts, d.pays)[label.toLowerCase()];
        final owed = st?.owed ?? 0;
        if (type == EntryType.loan) {
          message = 'Loan saved: $label ${fmt(amount)} RWF on ${dayLabel(date, year: true)}';
          final day = d.debts.where((r) => r.date == date).fold(0, (a, r) => a + r.amount) + amount;
          lines = ['$label now owes ${fmt(owed + amount)} RWF', 'Loans that day: ${fmt(day)} RWF'];
        } else {
          if (amount > owed) return AddResult.fail('$label only owes ${fmt(owed)} RWF, so ${fmt(amount)} RWF was not saved.');
          message = 'Payment saved: $label paid ${fmt(amount)} RWF on ${dayLabel(date, year: true)}';
          lines = ['$label still owes ${fmt(owed - amount)} RWF'];
        }
      case EntryType.expense:
        final cat = s.categories.where((c) => c.toLowerCase() == label.toLowerCase()).firstOrNull;
        if (cat == null) return const AddResult.fail('Pick a category from the list.');
        label = cat;
        message = 'Expense saved: $cat ${fmt(amount)} RWF on ${dayLabel(date, year: true)}';
        if (note.isNotEmpty) lines = [note];
    }

    final id = _uuid.v4();
    final r = await _write('add', {'entry': {'id': id, 'type': type.name, 'date': date, 'who': label, 'amount': amount, 'note': note}});
    if (!r.ok) return AddResult.fail(_failText(r));
    return AddResult.ok(message, lines: lines, warn: warn, entryId: id);
  }

  /// Replace an entry with a corrected one. Both stay in the books; the change is logged for the owner.
  Future<AddResult> editEntry(Entry old, {required EntryType type, required String date, String who = '', required int amount, String note = ''}) async {
    if (!isYmd(date)) return const AddResult.fail('That date is not valid.');
    if (date.compareTo(todayYmd()) > 0) return AddResult.fail('${dayLabel(date, year: true)} is in the future.');
    if (date.compareTo(kWorkbookStart) < 0) return AddResult.fail('The books start on ${dayLabel(kWorkbookStart, year: true)}.');
    if (amount < 0 || amount > 1000000000) return const AddResult.fail('Enter a valid amount.');
    if (type != EntryType.income && amount <= 0) return const AddResult.fail('The amount must be more than 0.');
    note = note.trim();
    if (note.length > 120) note = note.substring(0, 120);
    final s = await _s();
    var label = who.trim();
    if (type == EntryType.income) {
      label = '';
    } else if (type == EntryType.expense) {
      final cat = s.categories.where((c) => c.toLowerCase() == label.toLowerCase()).firstOrNull;
      if (cat == null) return const AddResult.fail('Pick a category from the list.');
      label = cat;
    } else {
      final p = s.people.where((p) => p.name.toLowerCase() == label.toLowerCase()).firstOrNull;
      if (p == null) return const AddResult.fail('Pick a registered person, or add them first.');
      label = p.name;
    }
    final id = _uuid.v4();
    final r = await _write('edit', {'id': old.id, 'entry': {'id': id, 'type': type.name, 'date': date, 'who': label, 'amount': amount, 'note': note}});
    if (!r.ok) return AddResult.fail(_failText(r));
    return AddResult.ok('Changed.', entryId: id);
  }

  /// Delete or undo. The entry stays on the server (marked void), it is never erased.
  Future<String?> voidEntry(String id) async {
    final r = await _write('void', {'id': id});
    return r.ok ? null : _failText(r);
  }

  Future<AddResult> addPerson(String name, {String notes = ''}) async {
    name = name.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (name.length < 2 || name.length > 40) return const AddResult.fail('Enter a name of 2 to 40 letters.');
    final r = await _write('person_add', {'name': name, 'notes': notes.trim()});
    if (!r.ok) return AddResult.fail(_failText(r));
    return AddResult.ok('$name added.', entryId: name);
  }

  Future<String?> setNotes(String name, String notes) async {
    final r = await _write('person_notes', {'name': name, 'notes': notes.trim()});
    return r.ok ? null : _failText(r);
  }
}
