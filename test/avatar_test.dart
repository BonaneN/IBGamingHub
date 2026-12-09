import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibg_hub/core/theme/app_theme.dart';
import 'package:ibg_hub/core/widgets/avatar.dart';
import 'package:ibg_hub/data/remote/remote_api.dart';
import 'package:ibg_hub/features/auth/pin_screen.dart';
import 'package:ibg_hub/features/profile/avatar_sheet.dart';
import 'package:ibg_hub/providers.dart';

import 'support/fake_server.dart';

void main() {
  test('only real pictures become avatars, and big ones are refused', () {
    expect(photoToAvatar(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])), startsWith('data:image/jpeg;base64,'));
    expect(photoToAvatar(Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])), startsWith('data:image/png;base64,'));
    expect(photoToAvatar(Uint8List.fromList([1, 2, 3, 4, 5, 6])), isNull);
    expect(photoToAvatar(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(70000, 7)])), isNull);
  });

  testWidgets('the sign-in screen shows each profile with the avatar they chose', (t) async {
    final server = FakeServer()..avatars['IBRAH'] = 'p:5';
    await t.pumpWidget(ProviderScope(
      overrides: [apiProvider.overrideWithValue(server as RemoteApi)],
      child: MaterialApp(theme: buildTheme(Brightness.dark), home: const PinScreen()),
    ));
    for (var i = 0; i < 4; i++) { await t.pump(const Duration(milliseconds: 400)); }
    expect(find.text("Who's playing?"), findsOneWidget);
    expect(find.text('RWIGEMA'), findsOneWidget);
    expect(find.text('IBRAH'), findsOneWidget);
    expect(find.byType(AvatarView), findsNWidgets(2));
    expect(find.byIcon(Icons.bolt_rounded), findsOneWidget); // p:5, IBRAH's choice
    expect(find.text('R'), findsOneWidget); // RWIGEMA has no picture yet: first letter
  });

  testWidgets('picking an avatar in the sheet and saving stores it for that person only', (t) async {
    final server = FakeServer();
    final c = ProviderContainer(overrides: [apiProvider.overrideWithValue(server as RemoteApi)]);
    addTearDown(c.dispose);
    await c.read(authControllerProvider.notifier).signIn('4321', name: 'IBRAH');
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(theme: buildTheme(Brightness.dark), home: const Scaffold(body: AvatarSheet())),
    ));
    await t.tap(find.bySemanticsLabel('Avatar 7'));
    await t.pump();
    await t.tap(find.text('Save'));
    await t.pump(const Duration(milliseconds: 300));
    expect(server.avatars, {'IBRAH': 'p:6'});
    expect(c.read(avatarsProvider), {'RWIGEMA': null, 'IBRAH': 'p:6'});
  });
}
