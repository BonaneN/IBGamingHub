import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/config.dart';
import 'core/utils/dates.dart';
import 'data/remote/remote_api.dart';
import 'data/repositories/auth_repository.dart';
import 'data/repositories/ledger_repository.dart';
import 'domain/models.dart';
import 'domain/report.dart';

// ---- plumbing
final authRepoProvider = Provider<AuthRepository>((ref) {
  final a = AuthRepository();
  a.api = ref.read(apiProvider);
  return a;
});

final Provider<RemoteApi> apiProvider = Provider<RemoteApi>((ref) => HttpApi(url: Uri.base.resolve(kApiUrl), token: () => ref.read(authRepoProvider).token));

/// Bumped whenever the books change, so every screen refreshes itself.
class DataVersion extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final dataVersionProvider = NotifierProvider<DataVersion, int>(DataVersion.new);

/// Whether the last trip to the server worked. Drives the little status icon.
class DataStatusNotifier extends Notifier<DataStatus> {
  @override
  DataStatus build() => const DataStatus();
  void set(DataStatus s) => state = s;
}

final dataStatusProvider = NotifierProvider<DataStatusNotifier, DataStatus>(DataStatusNotifier.new);

/// Becomes true once the person taps KICK OFF on the opening screen.
class KickedOff extends Notifier<bool> {
  @override
  bool build() => false;
  void go() => state = true;
}

final kickedOffProvider = NotifierProvider<KickedOff, bool>(KickedOff.new);

// ---- who is signed in
enum AuthStatus { signedOut, locked, unlocked }

class AuthState {
  const AuthState(this.status, [this.user, this.role]);
  final AuthStatus status;
  final String? user, role;
  /// The owner also gets the activity log and predictions pages; both people can add, change and delete entries.
  bool get isOwner => role == 'admin';
}

/// Each sign-in person's chosen picture, by name. Filled whenever the profile list is loaded.
class AvatarsNotifier extends Notifier<Map<String, String?>> {
  @override
  Map<String, String?> build() => const {};
  void set(List<Profile> people) => state = {for (final p in people) p.name: p.avatar};
}

final avatarsProvider = NotifierProvider<AvatarsNotifier, Map<String, String?>>(AvatarsNotifier.new);

/// True right after someone finishes first-time setup, so the app can offer them a picture once.
class AvatarPrompt extends Notifier<bool> {
  @override
  bool build() => false;
  void set(bool v) => state = v;
}

final avatarPromptProvider = NotifierProvider<AvatarPrompt, bool>(AvatarPrompt.new);

class AuthController extends Notifier<AuthState> {
  @override
  AuthState build() => const AuthState(AuthStatus.signedOut);

  AuthRepository get _repo => ref.read(authRepoProvider);

  Future<SignIn> signIn(String pin, {String? name}) async {
    final r = await _repo.signIn(pin, name: name);
    if (r.ok) state = AuthState(AuthStatus.unlocked, r.user, r.role);
    return r;
  }

  Future<SignIn> setup(String code, String pin, {String? name}) async {
    final r = await _repo.setup(code, pin, name: name);
    if (r.ok) {
      if (ref.read(avatarsProvider)[r.user] == null) ref.read(avatarPromptProvider.notifier).set(true);
      state = AuthState(AuthStatus.unlocked, r.user, r.role);
    }
    return r;
  }

  /// Saves the signed-in person's own picture (null = first letter). Returns an error message, or null when saved.
  Future<String?> setAvatar(String? avatar) async {
    final r = await _repo.setAvatar(avatar);
    if (r.profiles != null) ref.read(avatarsProvider.notifier).set(r.profiles!);
    return r.error;
  }

  /// Back to "who is this?" (the other person is picking up the phone).
  void switchPerson() {
    _repo.lock();
    state = const AuthState(AuthStatus.signedOut);
  }

  void lock() {
    _repo.lock();
    state = AuthState(AuthStatus.locked, state.user, state.role);
  }
}

final profilesProvider = FutureProvider.autoDispose<List<Profile>?>((ref) async {
  final people = await ref.read(authRepoProvider).profiles();
  if (people != null) Future.microtask(() => ref.read(avatarsProvider.notifier).set(people));
  return people;
});

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

final repoProvider = Provider<LedgerRepository>((ref) {
  final user = ref.watch(authControllerProvider.select((s) => s.user)) ?? '';
  return LedgerRepository(
    api: ref.watch(apiProvider), user: user,
    onChanged: () => ref.read(dataVersionProvider.notifier).bump(),
    onStatus: (s) => Future.microtask(() => ref.read(dataStatusProvider.notifier).set(s)),
    onAuthLost: () => Future.microtask(() => ref.read(authControllerProvider.notifier).lock()),
  );
});

// ---- screen data (read from the latest copy of the books)
class HomeData {
  const HomeData(this.today, this.day, this.week, this.month, this.center, this.lastPull);
  final String today;
  final Report day, week, month;
  final String center;
  final DateTime? lastPull;
}

Report _month(LedgerData d, String today) {
  final m = monthSpan(today, today: today);
  return summarize(d, from: m.from, to: m.to, today: today, prevRange: previousMonthSpan(m.from, m.to));
}

final homeProvider = FutureProvider.autoDispose<HomeData>((ref) async {
  ref.watch(dataVersionProvider);
  final repo = ref.watch(repoProvider);
  final d = await repo.ledger();
  final today = todayYmd();
  return HomeData(today, summarize(d, from: today, to: today, today: today),
      summarize(d, from: mondayOf(today), to: today, today: today), _month(d, today), await repo.center(), await repo.lastPull());
});



enum Period { day, week, month }

typedef ReportQuery = ({Period period, String date});

class ReportData {
  const ReportData(this.report, this.insights, this.trend);
  final Report report;
  final List<Insight> insights;
  final List<TrendWeek>? trend;
}

final reportProvider = FutureProvider.autoDispose.family<ReportData, ReportQuery>((ref, q) async {
  ref.watch(dataVersionProvider);
  final d = await ref.watch(repoProvider).ledger();
  final today = todayYmd();
  var from = q.date, to = q.date;
  ({String from, String to})? prevRange;
  if (q.period == Period.week) {
    from = mondayOf(q.date);
    to = addDays(from, 6);
    if (to.compareTo(today) > 0) to = today;
  } else if (q.period == Period.month) {
    final m = monthSpan(q.date, today: today);
    from = m.from;
    to = m.to;
    prevRange = previousMonthSpan(from, to);
  }
  final r = summarize(d, from: from, to: to, today: today, prevRange: prevRange);
  return ReportData(
    r,
    insightsFor(r, week: q.period != Period.day, month: q.period == Period.month),
    switch (q.period) { Period.day => null, Period.week => weeklyTrend(d, r, today: today), Period.month => monthlyTrend(d, r, today: today) },
  );
});

final peopleProvider = FutureProvider.autoDispose<List<PersonView>>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(repoProvider).people();
});

final personDetailProvider = FutureProvider.autoDispose.family<PersonDetail?, String>((ref, name) {
  ref.watch(dataVersionProvider);
  return ref.watch(repoProvider).personDetail(name);
});

final recentProvider = FutureProvider.autoDispose<List<Entry>>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(repoProvider).recent();
});

final allEntriesProvider = FutureProvider.autoDispose<List<Entry>>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(repoProvider).allEntries();
});

final categoriesProvider = FutureProvider.autoDispose<List<String>>((ref) {
  ref.watch(dataVersionProvider);
  return ref.watch(repoProvider).categories();
});

// ---- navigation between tabs
class TabIndex extends Notifier<int> {
  @override
  int build() => 0;
  void go(int i) => state = i;
}

final tabProvider = NotifierProvider<TabIndex, int>(TabIndex.new);

/// Lets a screen open the Add tab already filled in (e.g. "enter today's income").
class AddPrefill {
  const AddPrefill(this.type, {this.who = '', this.date, this.stamp = 0});
  final EntryType type;
  final String who;
  final String? date;
  final int stamp;
}

class PrefillNotifier extends Notifier<AddPrefill?> {
  @override
  AddPrefill? build() => null;
  void set(AddPrefill p) => state = p;
}

final addPrefillProvider = NotifierProvider<PrefillNotifier, AddPrefill?>(PrefillNotifier.new);
