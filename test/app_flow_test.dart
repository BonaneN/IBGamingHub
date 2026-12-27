import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibg_hub/app.dart';
import 'package:ibg_hub/core/utils/dates.dart';
import 'package:ibg_hub/features/add/entry_sheet.dart';
import 'package:ibg_hub/features/day/day_sheet.dart';
import 'package:ibg_hub/providers.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('sign in with symbols, record income, see it on Home, lock and sign in again', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    tester.view.devicePixelRatio = 2;
    nowFn = () => DateTime(2026, 11, 30, 9);
    addTearDown(() {
      nowFn = DateTime.now;
      tester.binding.setSurfaceSize(null);
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);

    final server = FakeServer();
    late ProviderContainer container;
    container = ProviderContainer(overrides: [
      apiProvider.overrideWith((ref) => TokenApi(server, () => ref.read(authRepoProvider).token)),
    ]);
    addTearDown(container.dispose);

    Future<void> pump([int ms = 400]) async {
      for (var i = 0; i < 8; i++) {
        await tester.pump(Duration(milliseconds: ms ~/ 8 + 20));
      }
    }

    Future<void> tapCode(List<String> keys) async {
      for (final k in keys) {
        await tester.tap(find.bySemanticsLabel(k));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const IbgApp()));
    await pump(5200);
    await tester.tap(find.bySemanticsLabel('Kick off'));
    await pump(1000);
    expect(find.text("Who's playing?"), findsOneWidget);
    expect(find.bySemanticsLabel('RWIGEMA'), findsOneWidget);
    expect(find.bySemanticsLabel('IBRAH'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('RWIGEMA'));
    await pump(800);
    expect(find.bySemanticsLabel('Triangle'), findsOneWidget);

    await tapCode(['Square', 'Square', 'Square', 'Square']);
    await pump(600);
    expect(find.textContaining('Wrong code'), findsOneWidget);

    await tapCode(['Triangle', 'Circle', 'Cross', 'Square']);
    await pump(900);
    expect(find.textContaining('Good morning, RWIGEMA'), findsOneWidget);
    expect(find.text('Total balance'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel('Add entry'));
    await pump();
    await tester.enterText(find.byType(TextField).first, '20000');
    await tester.pump();
    await tester.tap(find.text('Save income'));
    await pump(800);
    expect(find.textContaining('Income saved: 20,000 RWF'), findsOneWidget);
    expect(server.entries.single['amount'], 20000);

    // a wrong figure is fixed in two taps from the recent list; the old one stays on the server, voided
    await tester.scrollUntilVisible(find.byType(EntryRow), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byType(EntryRow));
    await pump(900);
    expect(find.text('Save amount'), findsOneWidget);
    await tester.enterText(find.descendant(of: find.byType(QuickEditSheet), matching: find.byType(TextField)).first, '15000');
    await tester.pump();
    await tester.tap(find.text('Save amount'));
    await pump(900);
    expect(server.entries, hasLength(2));
    expect(server.voided, {server.entries.first['id']});
    expect(server.entries.last['amount'], 15000);

    // the whole day in one place: open it from Home, fix an amount there, remove the record, undo
    await tester.tap(find.bySemanticsLabel('Home'));
    await pump(900);
    await tester.tap(find.text("Today's records"));
    await pump(900);
    expect(find.byType(DaySheet), findsOneWidget);
    expect(find.text('15,000'), findsWidgets);
    await tester.tap(find.byTooltip('Remove'));
    await pump(900);
    expect(server.voided, hasLength(2));
    expect(find.textContaining('Removed income 15,000'), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await pump(900);
    expect(server.entries.last['amount'], 15000);
    expect(server.entries, hasLength(3));
    await tester.tap(find.byType(EntryRowInDay).first);
    await pump(900);
    await tester.tap(find.text('Remove this record'));
    await tester.pump();
    await tester.tap(find.text('Tap again to remove it'));
    await pump(900);
    expect(server.voided, hasLength(3));
    Navigator.of(tester.element(find.byType(DaySheet))).pop();
    await pump(900);
    expect(find.byType(DaySheet), findsNothing);

    await tester.tap(find.bySemanticsLabel('Home'));
    await pump(900);

    container.read(authControllerProvider.notifier).lock();
    await pump(1600);
    expect(find.text('RWIGEMA'), findsOneWidget);
    await tapCode(['Circle', 'Cross', 'Square', 'Triangle']); // 2341 is nobody's code
    await pump(900);
    expect(find.textContaining('Wrong code'), findsOneWidget);
    await tapCode(['Triangle', 'Circle', 'Cross', 'Square']);
    await pump(900);
    expect(find.textContaining('Good morning, RWIGEMA'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('first-time setup: setup code, choose symbols twice, land on Home', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 844));
    tester.view.devicePixelRatio = 2;
    nowFn = () => DateTime(2026, 11, 30, 9);
    addTearDown(() {
      nowFn = DateTime.now;
      tester.binding.setSurfaceSize(null);
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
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

    Future<void> tapCode(List<String> keys) async {
      for (final k in keys) {
        await tester.tap(find.bySemanticsLabel(k));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const IbgApp()));
    await pump(5200);
    await tester.tap(find.bySemanticsLabel('Kick off'));
    await pump(1000);
    await tester.tap(find.bySemanticsLabel('IBRAH'));
    await pump(800);
    await tester.tap(find.textContaining('First time here'));
    await pump(600);
    expect(find.text('Set up your code for IBRAH'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '00000000');
    await tester.tap(find.text('Continue'));
    await pump(600);
    await tapCode(['Cross', 'Cross', 'Circle', 'Circle']);
    await pump(600);
    expect(find.textContaining('same four symbols again'), findsOneWidget);
    await tapCode(['Cross', 'Cross', 'Circle', 'Square']); // does not match
    await pump(600);
    expect(find.textContaining('did not match'), findsOneWidget);
    await tapCode(['Cross', 'Cross', 'Circle', 'Circle']);
    await pump(600);
    await tapCode(['Cross', 'Cross', 'Circle', 'Circle']);
    await pump(600);
    expect(find.textContaining('setup code is not right'), findsOneWidget); // wrong setup code sends them back to type it again

    await tester.enterText(find.byType(TextField), FakeServer.setupCode);
    await tester.tap(find.text('Continue'));
    await pump(600);
    await tapCode(['Cross', 'Cross', 'Circle', 'Circle']);
    await pump(600);
    await tapCode(['Cross', 'Cross', 'Circle', 'Circle']);
    await pump(900);
    expect(find.textContaining('Good morning, IBRAH'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
