import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/debt_widgets.dart';
import '../../core/widgets/shapes.dart';
import '../../providers.dart';
import '../add/entry_sheet.dart';
import '../day/day_sheet.dart';
import '../profile/avatar_sheet.dart';
import '../shell/sync_chip.dart';
import 'admin_sheet.dart';

class ThemeModeNotifier extends Notifier<ThemeMode> {
  @override
  ThemeMode build() {
    SharedPreferences.getInstance().then((p) {
      final v = p.getString('theme');
      if (v != null) state = ThemeMode.values.firstWhere((m) => m.name == v, orElse: () => ThemeMode.system);
    }).catchError((_) {});
    return ThemeMode.system;
  }

  void set(ThemeMode m) {
    state = m;
    SharedPreferences.getInstance().then((p) => p.setString('theme', m.name)).catchError((_) => false);
  }
}

final themeModeProvider = NotifierProvider<ThemeModeNotifier, ThemeMode>(ThemeModeNotifier.new);

const _kVersion = '3.0';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = context.brand;
    final user = ref.watch(authControllerProvider).user ?? '';
    final st = ref.watch(dataStatusProvider);
    final mode = ref.watch(themeModeProvider);
    final connTitle = st.busy ? 'Updating…' : st.offline ? 'No connection' : st.error != null ? 'Server problem' : 'Online';
    final connColor = st.offline || st.error != null ? b.o : b.t;

    return TabPage(tab: 4, children: [
      const ScreenHeader(title: 'Settings'),
      _Profile(user: user),
      _Group('Records', [
        ListRow(
          leading: _Tile(Icons.today_rounded, b.x), title: "Today's records", subtitle: 'Fix an amount or remove an entry',
          trailing: Icon(Icons.chevron_right_rounded, color: b.muted), onTap: () => showDaySheet(context, todayYmd()),
        ),
        ListRow(
          leading: _Tile(Icons.history_rounded, b.t), title: "Yesterday's records", subtitle: 'Something wrong from yesterday?',
          trailing: Icon(Icons.chevron_right_rounded, color: b.muted), onTap: () => showDaySheet(context, addDays(todayYmd(), -1)),
        ),
        ListRow(
          leading: _Tile(Icons.event_rounded, b.s), title: 'Pick another day', subtitle: 'Open any earlier day',
          trailing: Icon(Icons.chevron_right_rounded, color: b.muted),
          onTap: () async {
            final d = await showDatePicker(context: context, initialDate: parseYmd(todayYmd()), firstDate: parseYmd(kWorkbookStart), lastDate: parseYmd(todayYmd()));
            if (d != null && context.mounted) showDaySheet(context, ymd(d));
          },
        ),
        ListRow(
          leading: _Tile(Icons.manage_search_rounded, b.o), title: 'All entries', subtitle: 'Search by name, note or amount', divider: false,
          trailing: Icon(Icons.chevron_right_rounded, color: b.muted), onTap: () => showEntriesSheet(context),
        ),
      ]),
      _Group('Connection', [
        ListRow(
          leading: _Tile(st.offline ? Icons.cloud_off_rounded : Icons.cloud_done_rounded, connColor),
          title: connTitle, subtitle: st.lastOk == null ? 'Not loaded yet' : 'Updated ${agoLabel(st.lastOk!, nowFn())}. Tap to update now.',
          trailing: Icon(Icons.refresh_rounded, color: b.muted), divider: false,
          onTap: () => ref.read(repoProvider).refresh().then((_) => null, onError: (_) => null),
        ),
      ]),
      const _Group('Debts', [_OverdueRule()]),
      _Group('Look', [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              _Tile(Icons.palette_rounded, b.s),
              const SizedBox(width: 12),
              Expanded(child: Text('Theme', style: context.text.titleMedium)),
            ]),
            const SizedBox(height: 14),
            Segmented<ThemeMode>(
              value: mode, onChanged: (m) => ref.read(themeModeProvider.notifier).set(m),
              items: const [
                SegmentItem(ThemeMode.system, 'Auto', icon: Icons.brightness_auto_rounded),
                SegmentItem(ThemeMode.light, 'Light', icon: Icons.light_mode_rounded),
                SegmentItem(ThemeMode.dark, 'Dark', icon: Icons.dark_mode_rounded),
              ],
            ),
          ]),
        ),
      ]),
      if (ref.watch(authControllerProvider).isOwner)
        _Group('Owner', [
          ListRow(
            leading: _Tile(Icons.dashboard_customize_rounded, b.accent),
            title: 'Admin dashboard', subtitle: 'Needs your own admin pattern', divider: false,
            trailing: Icon(Icons.open_in_new_rounded, color: b.muted),
            onTap: () => showAdminSheet(context),
          ),
        ]),
      _Group('Security', [
        ListRow(
          leading: _Tile(Icons.lock_rounded, b.o),
          title: 'Lock app', subtitle: 'Ask for the code again', titleColor: overdueInk(context), divider: false,
          trailing: Icon(Icons.chevron_right_rounded, color: b.muted),
          onTap: () => ref.read(authControllerProvider.notifier).lock(),
        ),
      ]),
      Center(child: Text('$kAppName · v$_kVersion', style: TextStyle(color: b.muted, fontSize: 13, fontWeight: FontWeight.w600))),
    ]);
  }
}

class _Profile extends StatelessWidget {
  const _Profile({required this.user});
  final String user;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return AppCard(
      radius: 28, glow: b.accent, padding: EdgeInsets.zero,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: Stack(children: [
          Positioned(right: -14, top: -10, child: Opacity(opacity: .10, child: ShapeMark('x', size: 96, color: b.x))),
          Positioned(right: 58, bottom: -22, child: Opacity(opacity: .10, child: ShapeMark('t', size: 64, color: b.t))),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              Semantics(
                button: true, label: 'Change your avatar',
                child: GestureDetector(
                  onTap: () { haptic(); showAvatarSheet(context); },
                  child: Stack(clipBehavior: Clip.none, children: [
                    Avatar(user, size: 64),
                    Positioned(right: -4, bottom: -4, child: Container(
                      width: 26, height: 26,
                      decoration: BoxDecoration(color: b.accent, shape: BoxShape.circle, border: Border.all(color: b.surface, width: 2)),
                      child: const Icon(Icons.edit_rounded, size: 14, color: Colors.white),
                    )),
                  ]),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(user, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -.5)),
                const SizedBox(height: 2),
                Text('Tap your picture to change it', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: b.muted, fontWeight: FontWeight.w600, fontSize: 14.5)),
              ])),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// A small caption above a soft card of rows.
class _Group extends StatelessWidget {
  const _Group(this.title, this.children);
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Padding(
        padding: const EdgeInsets.only(left: 6, bottom: 8),
        child: Semantics(header: true, child: Text(title.toUpperCase(), style: TextStyle(color: b.muted, fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: 1))),
      ),
      RowCard(children: children),
    ]);
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.icon, this.color);
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
        width: 40, height: 40,
        decoration: BoxDecoration(color: color.withValues(alpha: .16), borderRadius: BorderRadius.circular(14)),
        child: Icon(icon, color: color, size: 22),
      );
}

class _OverdueRule extends StatelessWidget {
  const _OverdueRule();

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(children: [
        _Tile(Icons.event_busy_rounded, b.o),
        const SizedBox(width: 12),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Overdue', style: context.text.titleMedium),
          Text('Each loan is due by the end of the month it was taken. After that, what is still unpaid is overdue.', style: TextStyle(color: b.muted, fontSize: 13.5, height: 1.3)),
        ])),
      ]),
    );
  }
}

