import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibg_hub/core/theme/app_theme.dart';
import 'package:ibg_hub/core/utils/dates.dart';
import 'package:ibg_hub/domain/models.dart';
import 'package:ibg_hub/domain/report.dart';
import 'package:ibg_hub/features/reports/reports_screen.dart';
import 'package:ibg_hub/providers.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Stats has Day, Week and Month, and Month shows the whole month', (tester) async {
    nowFn = () => DateTime(2026, 12, 6, 10);
    addTearDown(() => nowFn = DateTime.now);
    await tester.binding.setSurfaceSize(const Size(360, 740));
    tester.view.devicePixelRatio = 1;
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
    final d = LedgerData(
      debts: const [MoneyLine('2026-11-20', 'Old', 500), MoneyLine('2026-12-02', 'New', 300)],
      pays: const [MoneyLine('2026-12-04', 'Old', 100)],
      exps: const [MoneyLine('2026-12-03', 'Soap', 50)],
      income: const {'2026-11-04': 1000, '2026-12-02': 900, '2026-12-04': 700},
      opening: 0, overdueDays: 14,
    );
    final m = monthSpan('2026-12-06', today: '2026-12-06');
    final r = summarize(d, from: m.from, to: m.to, today: '2026-12-06', prevRange: previousMonthSpan(m.from, m.to));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        reportProvider.overrideWith((ref, q) async => ReportData(r, insightsFor(r, week: true, month: true), monthlyTrend(d, r, today: '2026-12-06'))),
      ],
      child: MaterialApp(theme: buildTheme(Brightness.light), home: const Scaffold(body: ReportsScreen())),
    ));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Day'), findsOneWidget);
    await tester.tap(find.text('Month'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('December 2026'), findsOneWidget);
    expect(find.text('This month so far'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Last 6 months'), 300);
    expect(find.text('Last 6 months'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 3));
  });
}
