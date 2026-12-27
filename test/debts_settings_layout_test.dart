import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ibg_hub/core/theme/app_theme.dart';
import 'package:ibg_hub/data/repositories/ledger_repository.dart';
import 'package:ibg_hub/domain/ledger.dart';
import 'package:ibg_hub/domain/models.dart';
import 'package:ibg_hub/features/debts/debts_screen.dart';
import 'package:ibg_hub/features/settings/settings_screen.dart';
import 'package:ibg_hub/providers.dart';
import 'package:material_ui/material_ui.dart';


class _Auth extends AuthController {
  @override
  AuthState build() => const AuthState(AuthStatus.unlocked, 'RWIGEMA');
}

class _Theme extends ThemeModeNotifier {
  @override
  ThemeMode build() => ThemeMode.system;
  @override
  void set(ThemeMode m) => state = m;
}

PersonView _p(String n, int owed, int? days, {bool overdue = false, String notes = '', int lent = 0, int paid = 0}) =>
    PersonView(person: Person(name: n, notes: notes), owed: owed, lent: lent, paid: paid, days: days, overdue: overdue);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final people = [
    _p('Mukamana Immaculee Chantal Uwase Long Name', 1234567, 30, overdue: true, notes: '0788123456', lent: 2000000, paid: 765433),
    _p('Eric', 45000, 12, overdue: false, notes: '0788123456', lent: 60000, paid: 15000),
    _p('Jean', 8000, 2),
    _p('Aline', 0, null),
  ];
  final detail = PersonDetail(
    view: people[0],
    open: [OpenDebt('2026-11-01', 1000000, 234567), OpenDebt('2026-11-20', 1000000, 1000000), OpenDebt('', 5000, 5000)],
    payments: [Entry(id: 'a', type: EntryType.payment, date: '2026-11-25', who: 'x', amount: 765433, note: '', createdBy: 'a', createdAt: 1)],
    reminderEn: 'Hello, you owe 1,234,567 RWF.', reminderRw: 'Muraho.',
  );

  for (final dark in [false, true]) {
    for (final scale in [1.0, 1.3]) {
      testWidgets('debts, person sheet and settings fit 360x740 dark=$dark scale=$scale', (tester) async {
        await tester.binding.setSurfaceSize(const Size(360, 740));
        tester.view.devicePixelRatio = 1;
        addTearDown(() => tester.binding.setSurfaceSize(null));
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (_) async => null);
        Widget app(Widget home) => ProviderScope(
              overrides: [
                peopleProvider.overrideWith((ref) async => people),
                personDetailProvider.overrideWith((ref, name) async => detail),
                authControllerProvider.overrideWith(_Auth.new),
                themeModeProvider.overrideWith(_Theme.new),
              ],
              child: MaterialApp(
                theme: buildTheme(dark ? Brightness.dark : Brightness.light),
                builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
                home: Scaffold(body: home),
              ),
            );

        await tester.pumpWidget(app(const DebtsScreen()));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(seconds: 2));
        expect(find.text('Customers owe us'), findsOneWidget);
        expect(find.text('Eric'), findsOneWidget);

        await tester.tap(find.text('Everyone'));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Aline'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'zzz');
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('No one matches'), findsOneWidget);
        await tester.enterText(find.byType(TextField), 'eri');
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text('Eric'));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Collect payment'), findsOneWidget);
        await tester.tap(find.text('Remind'));
        await tester.pump(const Duration(seconds: 1));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('WhatsApp'), findsOneWidget);
        await tester.drag(find.text('Collect payment'), const Offset(0, -600));
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('History'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(app(const SettingsScreen()));
        await tester.pump(const Duration(milliseconds: 100));
        await tester.pump(const Duration(seconds: 2));
        await tester.scrollUntilVisible(find.text('Overdue'), 200);
        expect(find.text('Overdue'), findsOneWidget);
        await tester.scrollUntilVisible(find.text('Dark'), 200);
        await tester.drag(find.byType(ListView), const Offset(0, -150));
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.text('Dark'));
        await tester.pump(const Duration(seconds: 1));
        await tester.scrollUntilVisible(find.text('Lock app'), 200);
        expect(find.text('Lock app'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
