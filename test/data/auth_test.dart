import 'package:flutter_test/flutter_test.dart';
import 'package:ibg_hub/data/repositories/auth_repository.dart';

import '../support/fake_server.dart';

void main() {
  late FakeServer server;
  late AuthRepository auth;

  setUp(() {
    server = FakeServer();
    auth = AuthRepository()..api = server;
  });

  test('there are exactly two profiles, owner first', () async {
    expect([for (final p in (await auth.profiles())!) p.name], ['RWIGEMA', 'IBRAH']);
  });

  test('a signed-in person can set, read back and clear their own avatar', () async {
    expect((await auth.setAvatar('p:3')).error, isNotNull); // not signed in yet
    await auth.signIn('4321', name: 'IBRAH');
    final saved = await auth.setAvatar('p:3');
    expect({for (final p in saved.profiles!) p.name: p.avatar}, {'RWIGEMA': null, 'IBRAH': 'p:3'});
    expect({for (final p in (await auth.profiles())!) p.name: p.avatar}['IBRAH'], 'p:3');
    expect({for (final p in (await auth.setAvatar(null)).profiles!) p.name: p.avatar}['IBRAH'], isNull);
  });

  test('a profile only opens with its own symbols', () async {
    expect((await auth.signIn('1234', name: 'IBRAH')).ok, false);
    expect((await auth.signIn('4321', name: 'IBRAH')).user, 'IBRAH');
  });

  test('the right code signs in and the other person has their own', () async {
    final a = await auth.signIn('1234');
    expect(a.user, 'RWIGEMA');
    expect(auth.token, isNotNull);
    expect((await auth.signIn('4321')).user, 'IBRAH');
  });

  test('a wrong code is refused with the server message', () async {
    final r = await auth.signIn('1111');
    expect(r.ok, false);
    expect(r.error, contains('Wrong code'));
    expect(auth.token, isNull);
  });

  test('the server pauses sign-in after too many wrong tries, and the message says so', () async {
    for (var i = 0; i < 4; i++) {
      await auth.signIn('1111');
    }
    expect((await auth.signIn('1111')).error, contains('Wait 60 seconds'));
  });

  test('with no connection sign-in fails clearly', () async {
    server.online = false;
    final r = await auth.signIn('1234');
    expect(r.ok, false);
    expect(r.error, contains('No connection'));
  });

  test('locking forgets the session but remembers who was here', () async {
    await auth.signIn('1234');
    auth.lock();
    expect(auth.token, isNull);
    expect(auth.user, 'RWIGEMA');
  });

  test('sign-in tells the app who is the owner', () async {
    expect((await auth.signIn('1234')).role, 'admin');
    expect((await auth.signIn('4321')).role, 'staff');
  });

  test('first-time setup with the owner\'s code signs the new person in', () async {
    final r = await auth.setup(FakeServer.setupCode, '3434', name: 'IBRAH');
    expect(r.ok, true);
    expect(r.user, 'IBRAH');
    expect((await auth.signIn('3434', name: 'IBRAH')).user, 'IBRAH');
  });

  test('setup refuses a wrong code and a combination somebody already uses', () async {
    expect((await auth.setup('00000000', '3434')).error, contains('setup code'));
    expect((await auth.setup(FakeServer.setupCode, '1234')).error, contains('different'));
  });
}
