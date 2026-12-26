import 'package:ibg_hub/data/remote/remote_api.dart';

/// An in-memory stand-in for the real server, speaking the same protocol.
class FakeServer implements RemoteApi {
  FakeServer({this.today = '2026-11-30'}) {
    people['Patrick'] = '0788 123 456';
    people['Eric'] = '';
  }

  final String today;
  bool online = true;
  String? failNext; // 'server' makes the next call answer with a server error
  int calls = 0;
  final users = {'1234': 'RWIGEMA', '4321': 'IBRAH'};
  final roles = {'RWIGEMA': 'admin', 'IBRAH': 'staff'};
  /// The setup code the owner would give IBRAH.
  static const setupCode = '12345678';
  final entries = <Map<String, Object?>>[];
  final voided = <String>{};
  final people = <String, String>{};
  final categories = ['Electricity', 'Internet', 'Snacks', 'Rent', 'Transport', 'Salaries'];
  int wrongPins = 0;
  final avatars = <String, String?>{};
  String? valid; // the one token that works
  String? adminPin; // the owner's separate pattern for the admin dashboard

  Map<String, Object?> _snapshot(String user) {
    final live = entries.where((e) => !voided.contains(e['id'])).toList().reversed.toList();
    final seen = <String>{};
    final shown = [for (final e in live) if (e['type'] != 'income' || seen.add(e['date']! as String)) e];
    return {
      'ok': true, 'user': user, 'center': 'IB Gaming Hub', 'opening': 0, 'overdueDays': 14, 'categories': categories,
      'people': [for (final p in people.entries) {'name': p.key, 'notes': p.value}],
      'entries': shown,
    };
  }

  Map<String, Object?> _profiles() => {'ok': true, 'profiles': [for (final n in ['RWIGEMA', 'IBRAH']) {'name': n, 'ready': true, 'avatar': avatars[n]}]};

  int _t = 0;

  @override
  Future<ApiResponse> call(String action, [Map<String, Object?> body = const {}]) async {
    calls++;
    if (!online) return ApiResponse.offlineWith('No connection. Check your internet and try again.');
    if (failNext != null) {
      failNext = null;
      return const ApiResponse(ok: false, error: 'The server had a problem. Try again.', code: 'server');
    }
    if (action == 'profiles') {
      return ApiResponse(ok: true, data: _profiles());
    }
    if (action == 'set_avatar') {
      if (valid == null) return const ApiResponse(ok: false, error: 'Please enter your code again.', code: 'auth');
      avatars[valid!.replaceFirst('token-', '')] = body['avatar'] as String?;
      return ApiResponse(ok: true, data: _profiles());
    }
    if (action == 'setup') {
      if (body['code'] != setupCode) return const ApiResponse(ok: false, error: 'That setup code is not right, or it has expired.', code: 'invite');
      final pin = body['pin']! as String;
      if (users.containsKey(pin)) return const ApiResponse(ok: false, error: 'Pick a different combination of symbols.', code: 'rule');
      final who = (body['name'] as String?) ?? 'IBRAH';
      users.removeWhere((_, n) => n == who); // choosing new symbols replaces the old ones
      users[pin] = who;
      valid = 'token-$who';
      return ApiResponse(ok: true, data: {'ok': true, 'user': who, 'role': roles[who], 'token': valid});
    }
    if (action == 'login') {
      final user = users[body['pin']];
      final wanted = body['name'];
      if (user == null || (wanted != null && wanted != user)) {
        wrongPins++;
        if (wrongPins >= 5) return const ApiResponse(ok: false, error: 'Too many wrong tries. Wait 60 seconds.', code: 'locked');
        return const ApiResponse(ok: false, error: 'Wrong code. Try again.', code: 'pin');
      }
      wrongPins = 0;
      valid = 'token-$user';
      return ApiResponse(ok: true, data: {'ok': true, 'user': user, 'role': roles[user], 'token': valid});
    }
    if (body['token'] != valid || valid == null) return const ApiResponse(ok: false, error: 'Please enter your code again.', code: 'auth');
    final user = valid!.substring(6);
    if (action == 'admin_status') return ApiResponse(ok: true, data: {'ok': true, 'hasPattern': adminPin != null});
    if (action == 'admin_set_pin') {
      if (roles[user] != 'admin') return const ApiResponse(ok: false, error: 'This is for the owner only.', code: 'rule');
      if (adminPin != null && body['current'] != adminPin) return const ApiResponse(ok: false, error: 'The current admin pattern is not right.', code: 'pin');
      if (users.containsKey(body['pin'])) return const ApiResponse(ok: false, error: 'Pick a different pattern from your sign-in one.', code: 'rule');
      adminPin = body['pin']! as String;
      return const ApiResponse(ok: true, data: {'ok': true, 'hasPattern': true, 'adminToken': 'admin-token'});
    }
    if (action == 'admin_login') {
      if (body['pin'] != adminPin) return const ApiResponse(ok: false, error: 'Wrong admin pattern. Try again.', code: 'pin');
      return const ApiResponse(ok: true, data: {'ok': true, 'adminToken': 'admin-token'});
    }
    switch (action) {
      case 'pull':
        break;
      case 'add':
        final e = Map<String, Object?>.from(body['entry']! as Map);
        if (entries.any((x) => x['id'] == e['id'])) break;
        if (e['type'] == 'payment') {
          final owed = entries.where((x) => !voided.contains(x['id']) && x['who'] == e['who']).fold<int>(
              0, (a, x) => a + (x['type'] == 'loan' ? x['amount']! as int : x['type'] == 'payment' ? -(x['amount']! as int) : 0));
          if ((e['amount']! as int) > owed) return ApiResponse(ok: false, error: '${e['who']} only owes $owed RWF.', code: 'rule');
        }
        entries.add({...e, 'createdBy': user, 'createdAt': (++_t).toDouble()});
      case 'void':
        voided.add(body['id']! as String);
      case 'edit':
        final old = entries.where((x) => x['id'] == body['id']).firstOrNull;
        if (old == null) return const ApiResponse(ok: false, error: 'That entry was not found.', code: 'rule');
        if (voided.contains(old['id'])) return const ApiResponse(ok: false, error: 'That entry was already changed or deleted.', code: 'rule');
        voided.add(old['id']! as String);
        entries.add({...Map<String, Object?>.from(body['entry']! as Map), 'createdBy': user, 'createdAt': (++_t).toDouble()});
      case 'person_add':
        if (people.keys.any((n) => n.toLowerCase() == (body['name']! as String).toLowerCase())) {
          return const ApiResponse(ok: false, error: 'Already on the list.', code: 'rule');
        }
        people[body['name']! as String] = (body['notes'] as String?) ?? '';
      case 'person_notes':
        people[body['name']! as String] = (body['notes'] as String?) ?? '';
    }
    final snap = _snapshot(user);
    return ApiResponse(ok: true, data: snap);
  }
}

/// Adds the session token to every call, the way the real HttpApi does.
class TokenApi implements RemoteApi {
  TokenApi(this.inner, this.token);
  final RemoteApi inner;
  final String? Function() token;
  @override
  Future<ApiResponse> call(String action, [Map<String, Object?> body = const {}]) => inner.call(action, {...body, 'token': token()});
}
