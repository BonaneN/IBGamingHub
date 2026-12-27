import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibg_hub/app.dart';
import 'package:ibg_hub/core/utils/dates.dart';
import 'package:ibg_hub/providers.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> run(WidgetTester tester, {required String pin, required String name, required Future<void> Function(Future<void> Function([int]) pump, Future<void> Function(List<String>) code, FakeServer server, List<String> opened) body}) async {
    await tester.binding.setSurfaceSize(const Size(390, 900));
    tester.view.devicePixelRatio = 2;
    nowFn = () => DateTime(2026, 11, 30, 9);
    addTearDown(() {
      nowFn = DateTime.now;
      tester.binding.setSurfaceSize(null);
    });
    final opened = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), (call) async {
      if (call.method == 'launch') opened.add((call.arguments as Map)['url'] as String);
      return true;
    });
    final server = FakeServer();
    final container = ProviderContainer(overrides: [
      apiProvider.overrideWith((ref) => TokenApi(server, () => ref.read(authRepoProvider).token)),
    ]);
    addTearDown(container.dispose);
    Future<void> pump([int ms = 400]) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(Duration(milliseconds: ms ~/ 8 + 20));
      }
    }

    Future<void> code(List<String> keys) async {
      for (final k in keys) {
        await tester.tap(find.bySemanticsLabel(k));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await pump(700);
    }

    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const IbgApp()));
    await pump(5200);
    await tester.tap(find.bySemanticsLabel('Kick off'));
    await pump(1000);
    await tester.tap(find.bySemanticsLabel(name));
    await pump(800);
    await code(pin == '1234' ? ['Triangle', 'Circle', 'Cross', 'Square'] : ['Square', 'Cross', 'Circle', 'Triangle']);
    await pump(900);
    await tester.tap(find.bySemanticsLabel('Settings'));
    await pump(900);
    await body(pump, code, server, opened);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  }

  testWidgets('the owner sets an admin pattern once, then opens the dashboard with it', (tester) async {
    await run(tester, pin: '1234', name: 'RWIGEMA', body: (pump, code, server, opened) async {
      await tester.scrollUntilVisible(find.text('Admin dashboard'), 300, scrollable: find.byType(Scrollable).first);
      expect(find.text('Admin dashboard'), findsOneWidget);
      await tester.tap(find.text('Admin dashboard'));
      await pump(900);
      expect(find.text('Set your admin pattern'), findsOneWidget);
      await code(['Cross', 'Cross', 'Cross', 'Cross']);
      expect(find.text('Once more'), findsOneWidget);
      await code(['Cross', 'Cross', 'Cross', 'Circle']); // does not match
      expect(find.textContaining('did not match'), findsOneWidget);
      await code(['Cross', 'Cross', 'Cross', 'Cross']);
      await code(['Cross', 'Cross', 'Cross', 'Cross']);
      expect(server.adminPin, '3333');
      expect(opened.single, endsWith('/admin/#t=admin-token'));

      // next time it asks for that pattern, and a wrong one is refused
      await tester.tap(find.text('Admin dashboard'));
      await pump(900);
      expect(find.text('Tap your admin pattern'), findsOneWidget);
      await code(['Square', 'Square', 'Square', 'Square']);
      expect(find.textContaining('Wrong admin pattern'), findsOneWidget);
      expect(opened, hasLength(1));
      await code(['Cross', 'Cross', 'Cross', 'Cross']);
      expect(opened, hasLength(2));
    });
  });

  testWidgets('the other person never sees the admin dashboard', (tester) async {
    await run(tester, pin: '4321', name: 'IBRAH', body: (pump, code, server, opened) async {
      expect(find.text('Settings'), findsWidgets);
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Admin dashboard'), findsNothing);
    });
  });
}
