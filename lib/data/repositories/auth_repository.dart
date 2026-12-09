import '../remote/remote_api.dart';

class SignIn {
  const SignIn.ok(this.user, this.role) : error = null;
  const SignIn.fail(this.error) : user = null, role = null;
  final String? user, error, role;
  bool get ok => user != null;
}

class Profile {
  const Profile(this.name, this.ready, [this.avatar]);
  final String name;
  /// "p:3" (a built-in avatar), a photo as a data address, or null (their first letter).
  final String? avatar;
  /// False until that person has chosen their symbols with a setup code.
  final bool ready;
}

/// Sign-in is checked by the server every time. The session lives in memory only,
/// so closing or reloading the app always asks for the code again.
/// (The server pauses sign-in after too many wrong tries.)
class AuthRepository {
  late RemoteApi api;
  String? _token, _user;

  String? get token => _token;
  String? get user => _user;

  /// The people who can sign in (two). Null when the server cannot be reached.
  Future<List<Profile>?> profiles() async {
    final r = await api.call('profiles');
    if (!r.ok) return null;
    return _parse(r.data);
  }

  static List<Profile> _parse(Map<String, dynamic> data) =>
      [for (final p in (data['profiles'] as List)) Profile((p as Map)['name'] as String, p['ready'] as bool, p['avatar'] as String?)];

  /// Changes the signed-in person's own picture. Null puts the first letter back. Returns the fresh list, or null on failure.
  Future<({List<Profile>? profiles, String? error})> setAvatar(String? avatar) async {
    final r = await api.call('set_avatar', {'avatar': avatar});
    return r.ok ? (profiles: _parse(r.data), error: null) : (profiles: null, error: r.error ?? 'Could not save your picture.');
  }

  Future<SignIn> signIn(String pin, {String? name}) => _enter('login', {'pin': pin, 'name': ?name});

  /// First time (or a forgotten code): the owner's one-time setup code lets a person choose their own symbols.
  Future<SignIn> setup(String code, String pin, {String? name}) => _enter('setup', {'code': code, 'pin': pin, 'name': ?name});

  Future<SignIn> _enter(String action, Map<String, Object?> body) async {
    final r = await api.call(action, body);
    if (r.ok) {
      _token = r.data['token'] as String;
      _user = r.data['user'] as String;
      return SignIn.ok(_user!, (r.data['role'] as String?) ?? 'staff');
    }
    return SignIn.fail(r.error ?? 'Could not sign in.');
  }

  /// Forgets the session but remembers who was here, so the lock screen can greet them.
  void lock() => _token = null;
}
