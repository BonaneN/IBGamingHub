import 'package:flutter_test/flutter_test.dart';
import 'package:ibg_hub/core/utils/dates.dart';
import 'package:ibg_hub/data/repositories/auth_repository.dart';
import 'package:ibg_hub/data/repositories/ledger_repository.dart';
import 'package:ibg_hub/domain/models.dart';

import '../support/fake_server.dart';

void main() {
  late FakeServer server;
  late LedgerRepository repo;
  late DataStatus last;
  var changes = 0;
  var authLost = 0;

  setUp(() async {
    nowFn = () => DateTime(2026, 11, 30, 9);
    server = FakeServer();
    final auth = AuthRepository()..api = server;
    await auth.signIn('1234');
    changes = 0;
    authLost = 0;
    last = const DataStatus();
    repo = LedgerRepository(
      api: TokenApi(server, () => auth.token), user: 'RWIGEMA',
      onChanged: () => changes++, onStatus: (s) => last = s, onAuthLost: () => authLost++,
    );
  });
  tearDown(() => nowFn = DateTime.now);

  test('loads the books from the server and answers questions from them', () async {
    server.entries.add({'id': 'a', 'type': 'loan', 'date': '2026-11-20', 'who': 'Patrick', 'amount': 5000, 'note': '', 'createdBy': 'IBRAH', 'createdAt': 1.0});
    final people = await repo.people();
    expect(people.firstWhere((p) => p.name == 'Patrick').owed, 5000);
    expect(server.calls, 2); // login + one pull, however many questions are asked
    await repo.people();
    await repo.ledger();
    expect(server.calls, 2);
  });

  test('a saved entry goes to the server first and shows up everywhere', () async {
    final r = await repo.addEntry(type: EntryType.loan, date: '2026-11-30', who: 'patrick', amount: 3000);
    expect(r.ok, true);
    expect(r.message, contains('Patrick'));
    expect(server.entries.single['who'], 'Patrick');
    expect((await repo.people()).firstWhere((p) => p.name == 'Patrick').owed, 3000);
    expect(changes, greaterThan(0));
    expect(last.error, isNull);
  });

  test('without a connection nothing is saved, and the message says so', () async {
    await repo.refresh();
    server.online = false;
    final r = await repo.addEntry(type: EntryType.income, date: '2026-11-30', amount: 20000);
    expect(r.ok, false);
    expect(r.error, contains('nothing was saved'));
    expect(server.entries, isEmpty);
    expect(last.offline, true);
    server.online = true;
    expect((await repo.addEntry(type: EntryType.income, date: '2026-11-30', amount: 20000)).ok, true);
    expect(server.entries, hasLength(1));
  });

  test('rules are checked before anything is sent', () async {
    Future<String?> err(Future<AddResult> f) async => (await f).error;
    expect(await err(repo.addEntry(type: EntryType.loan, date: '2026-12-02', who: 'Patrick', amount: 100)), contains('future'));
    expect(await err(repo.addEntry(type: EntryType.loan, date: '2026-11-30', who: 'Nobody', amount: 100)), contains('registered'));
    expect(await err(repo.addEntry(type: EntryType.expense, date: '2026-11-30', who: 'Gold', amount: 100)), contains('category'));
    expect(await err(repo.addEntry(type: EntryType.payment, date: '2026-11-30', who: 'Patrick', amount: 100)), contains('only owes 0'));
    expect(server.entries, isEmpty);
  });

  test('a rule the server enforces comes back as a clear message', () async {
    await repo.refresh();
    server.entries.add({'id': 'a', 'type': 'loan', 'date': '2026-11-20', 'who': 'Patrick', 'amount': 1000, 'note': '', 'createdBy': 'IBRAH', 'createdAt': 1.0});
    final r = await repo.addEntry(type: EntryType.payment, date: '2026-11-30', who: 'Patrick', amount: 800);
    expect(r.ok, false); // the app's copy is stale (IBRAH's loan not seen yet), so it is refused up front
    await repo.refresh();
    expect((await repo.addEntry(type: EntryType.payment, date: '2026-11-30', who: 'Patrick', amount: 800)).ok, true);
  });

  test('the other person can delete too, and the entry leaves the books', () async {
    final r = await repo.addEntry(type: EntryType.expense, date: '2026-11-30', who: 'Snacks', amount: 4000);
    final bob = AuthRepository()..api = server;
    await bob.signIn('4321');
    final asIBRAH = LedgerRepository(api: TokenApi(server, () => bob.token), user: 'IBRAH', onChanged: () {}, onStatus: (_) {}, onAuthLost: () {});
    expect(await asIBRAH.voidEntry(r.entryId!), isNull);
    expect(await asIBRAH.recent(), isEmpty);
  });

  test('a wrong entry can be changed into the right one', () async {
    final r = await repo.addEntry(type: EntryType.loan, date: '2026-11-30', who: 'Patrick', amount: 10000);
    final wrong = (await repo.recent()).single;
    expect(wrong.id, r.entryId);
    final fixed = await repo.editEntry(wrong, type: EntryType.income, date: '2026-11-30', amount: 10000);
    expect(fixed.ok, true);
    final now = await repo.recent();
    expect(now.single.type, EntryType.income);
    expect(now.single.who, '');
    expect(server.entries, hasLength(2)); // the first one is kept, voided
  });

  test('a change is checked before it is sent', () async {
    await repo.addEntry(type: EntryType.expense, date: '2026-11-30', who: 'Snacks', amount: 4000);
    final e = (await repo.recent()).single;
    expect((await repo.editEntry(e, type: EntryType.expense, date: '2026-11-30', who: 'Gold', amount: 4000)).error, contains('category'));
    expect((await repo.editEntry(e, type: EntryType.loan, date: '2026-11-30', who: 'Nobody', amount: 4000)).error, contains('registered'));
    expect((await repo.editEntry(e, type: EntryType.expense, date: '2026-12-05', who: 'Snacks', amount: 4000)).error, contains('future'));
    expect(server.entries, hasLength(1));
  });

  test('undo voids on the server and the entry leaves the books', () async {
    final r = await repo.addEntry(type: EntryType.expense, date: '2026-11-30', who: 'Snacks', amount: 4000);
    expect((await repo.recent()).length, 1);
    expect(await repo.voidEntry(r.entryId!), isNull);
    expect(await repo.recent(), isEmpty);
    expect(server.entries, hasLength(1)); // still there, only voided
  });

  test('people can be added once and their notes changed', () async {
    expect((await repo.addPerson('  Didier  ', notes: '0722 555 019')).ok, true);
    expect((await repo.addPerson('didier')).ok, false);
    expect(await repo.setNotes('Didier', '0788 000 111'), isNull);
    expect((await repo.people()).firstWhere((p) => p.name == 'Didier').person.notes, '0788 000 111');
  });

  test('a lost session is reported so the app can ask for the code', () async {
    await repo.refresh();
    server.valid = 'something-else';
    await expectLater(repo.refresh(), throwsA(isA<ServerException>().having((e) => e.auth, 'auth', true)));
    expect(authLost, 1);
  });

  test('a failed refresh keeps the last good copy on screen', () async {
    await repo.addEntry(type: EntryType.income, date: '2026-11-30', amount: 1000);
    server.online = false;
    await expectLater(repo.refresh(), throwsA(isA<ServerException>()));
    expect((await repo.ledger()).income['2026-11-30'], 1000);
    expect(last.offline, true);
  });
}
