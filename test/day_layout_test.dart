import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibg_hub/core/theme/app_theme.dart';
import 'package:ibg_hub/domain/models.dart';
import 'package:ibg_hub/features/day/day_sheet.dart';
import 'package:ibg_hub/providers.dart';
import 'package:material_ui/material_ui.dart';

Entry _e(String id, EntryType t, int amt, {String who = '', String note = '', double at = 1}) =>
    Entry(id: id, type: t, date: '2026-11-10', who: who, amount: amt, note: note, createdAt: at, createdBy: 'IBRAH');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final entries = [
    _e('1', EntryType.income, 1234567, at: 1),
    _e('2', EntryType.income, 1000, at: 0),
    _e('3', EntryType.loan, 45000, who: 'Mukamana Immaculee Chantal Uwase Long Name', note: 'a long note that should be cut off nicely', at: 2),
    _e('4', EntryType.payment, 8000, who: 'Eric', at: 3),
    _e('5', EntryType.expense, 650000, who: 'Electricity', at: 4),
  ];

  for (final dark in [false, true]) {
    for (final scale in [1.0, 1.4]) {
      testWidgets('the day screen and quick editor fit 320x568 dark=$dark scale=$scale', (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 568));
        tester.view.devicePixelRatio = 1;
        addTearDown(() => tester.binding.setSurfaceSize(null));
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
        await tester.pumpWidget(ProviderScope(
          overrides: [allEntriesProvider.overrideWith((ref) async => entries)],
          child: MaterialApp(
            theme: buildTheme(dark ? Brightness.dark : Brightness.light),
            builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
            home: Builder(builder: (c) => Scaffold(body: Center(child: TextButton(onPressed: () => showDaySheet(c, '2026-11-10'), child: const Text('open'))))),
          ),
        ));
        await tester.tap(find.text('open'));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(DaySheet), findsOneWidget);
        expect(find.text('Net cash for the day'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.scrollUntilVisible(find.text('Electricity'), 80, scrollable: find.descendant(of: find.byType(DaySheet), matching: find.byType(Scrollable)).first);
        await tester.ensureVisible(find.text('Electricity'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text('Electricity'));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(QuickEditSheet), findsOneWidget);
        await tester.enterText(find.descendant(of: find.byType(QuickEditSheet), matching: find.byType(TextField)), '9000');
        await tester.pump();
        expect(find.text('Save amount'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
