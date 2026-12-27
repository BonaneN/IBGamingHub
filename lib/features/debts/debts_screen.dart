import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/debt_widgets.dart';
import '../../core/widgets/game.dart';
import '../../core/widgets/shapes.dart';
import '../../data/repositories/ledger_repository.dart';
import '../../providers.dart';
import '../add/add_screen.dart';
import '../shell/sync_chip.dart';
import 'person_sheet.dart';

enum _Filter { owing, overdue, all }

class DebtsScreen extends ConsumerStatefulWidget {
  const DebtsScreen({super.key});
  @override
  ConsumerState<DebtsScreen> createState() => _DebtsScreenState();
}

class _DebtsScreenState extends ConsumerState<DebtsScreen> {
  final _search = TextEditingController();
  String q = '';
  _Filter filter = _Filter.owing;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setFilter(_Filter f) => setState(() => filter = f);

  void _clearSearch() {
    _search.clear();
    setState(() => q = '');
  }

  @override
  Widget build(BuildContext context) {
    final pp = ref.watch(peopleProvider);
    final people = pp.value;
    if (people == null && pp.hasError) return TabPage(tab: 3, children: [const ScreenHeader(title: 'Debts'), LoadFailed(error: pp.error)]);
    if (people == null) return const TabPage(tab: 3, children: [Skeleton(height: 44, width: 160), Skeleton(height: 190, radius: 28), Skeleton(height: 56), Skeleton(height: 72), Skeleton(height: 72)]);
    final owing = people.where((p) => p.owed > 0).toList();
    final total = owing.fold<int>(0, (a, p) => a + p.owed);
    final over = owing.where((p) => p.overdue).toList();
    final buckets = ageBuckets(owing.map((p) => (owed: p.owed, days: p.days, overdue: p.overdue, overdueAmount: p.overdueAmount)));

    final query = q.trim().toLowerCase();
    final list = people.where((p) {
      if (query.isNotEmpty && !p.name.toLowerCase().contains(query)) return false;
      return switch (filter) { _Filter.owing => p.owed > 0, _Filter.overdue => p.overdue && p.owed > 0, _Filter.all => true };
    }).toList()
      ..sort((a, b) => filter == _Filter.overdue && a.overdueAmount != b.overdueAmount
          ? b.overdueAmount.compareTo(a.overdueAmount)
          : compareDebtors((name: a.name, owed: a.owed, overdue: a.overdue), (name: b.name, owed: b.owed, overdue: b.overdue)));

    return TabPage(tab: 3, children: [
      ScreenHeader(title: 'Debts', action: _AddPerson(onTap: () => showNewPersonSheet(context, ref))),
      _Hero(total: total, owingCount: owing.length, over: over, buckets: buckets, hasPeople: people.isNotEmpty, onOverdue: () => _setFilter(_Filter.overdue)),
      if (people.isNotEmpty)
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _SearchField(controller: _search, onChanged: (v) => setState(() => q = v), onClear: _clearSearch),
          const SizedBox(height: 12),
          Segmented<_Filter>(
            value: filter, onChanged: _setFilter,
            items: [
              SegmentItem(_Filter.owing, 'Owing', badge: owing.length),
              SegmentItem(_Filter.overdue, 'Overdue', badge: over.length),
              SegmentItem(_Filter.all, 'Everyone', badge: people.length),
            ],
          ),
        ]),
      if (people.isEmpty)
        _Empty(
          kind: 'o', title: 'No customers yet', text: 'Add the people who buy on credit.',
          action: 'Add a person', onAction: () => showNewPersonSheet(context, ref),
        )
      else if (list.isEmpty)
        _emptyFor(context, query)
      else
        Column(key: ValueKey(filter), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, p) in list.indexed)
            Padding(
              padding: EdgeInsets.only(bottom: i == list.length - 1 ? 0 : 10),
              child: Entrance(
                delay: Duration(milliseconds: 35 * i.clamp(0, 8)), dy: 14,
                child: CustomerRow(name: p.name, owed: p.owed, days: p.days, overdue: p.overdue, overdueAmount: p.overdueAmount, onTap: () => showPersonSheet(context, p.name)),
              ),
            ),
        ]),
    ]);
  }

  Widget _emptyFor(BuildContext context, String query) {
    if (query.isNotEmpty) {
      return _Empty(kind: 's', title: 'No one matches', text: '"${q.trim()}" is not in your customers.', action: 'Clear search', onAction: _clearSearch);
    }
    return switch (filter) {
      _Filter.overdue => _Empty(kind: 't', title: 'No one is overdue', text: 'Everyone is paying on time.', action: 'Show who owes', onAction: () => _setFilter(_Filter.owing)),
      _Filter.owing => _Empty(kind: 't', title: 'All paid up', text: 'Nobody owes anything right now.', action: 'Show everyone', onAction: () => _setFilter(_Filter.all)),
      _Filter.all => const _Empty(kind: 'o', title: 'No customers', text: 'Nothing to show.'),
    };
  }
}

class _Hero extends StatelessWidget {
  const _Hero({required this.total, required this.owingCount, required this.over, required this.buckets, required this.hasPeople, required this.onOverdue});
  final int total, owingCount;
  final List<PersonView> over;
  final AgeBuckets buckets;
  final bool hasPeople;
  final VoidCallback onOverdue;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final allClear = total <= 0;
    return AppCard(
      radius: 28, padding: EdgeInsets.zero, glow: allClear ? b.t : b.o,
      child: ClipRRect(borderRadius: BorderRadius.circular(28), child: Stack(children: [
        Positioned(right: -16, top: -18, child: Opacity(opacity: .10, child: ShapeMark(allClear ? 't' : 'o', size: 120))),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
          child: Semantics(
            container: true, label: allClear ? 'Nobody owes anything' : 'Customers owe us ${fmt(total)} RWF',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Customers owe us', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 15)),
              const SizedBox(height: 2),
              Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: CountUp(total.toDouble(), style: const TextStyle(fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: -1.6)))),
                const SizedBox(width: 6),
                Text('RWF', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 17)),
              ]),
              const SizedBox(height: 6),
              if (allClear)
                Row(children: [
                  Icon(Icons.check_circle_rounded, size: 20, color: b.t),
                  const SizedBox(width: 6),
                  Flexible(child: Text(hasPeople ? 'All paid up' : 'No debts yet', style: TextStyle(color: b.t, fontWeight: FontWeight.w800, fontSize: 15))),
                ])
              else
                Wrap(spacing: 10, runSpacing: 0, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text('$owingCount ${owingCount == 1 ? 'customer' : 'customers'}', style: TextStyle(color: b.muted, fontWeight: FontWeight.w600, fontSize: 14.5)),
                  if (over.isNotEmpty) OverdueChip(count: over.length, amount: over.fold(0, (a, p) => a + p.overdueAmount), onTap: onOverdue),
                ]),
              if (!allClear) ...[
                const SizedBox(height: 8),
                AgeingBar(buckets: buckets, onOverdueTap: onOverdue),
              ],
            ]),
          ),
        ),
      ])),
    );
  }
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onChanged, required this.onClear});
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return TextField(
      controller: controller, onChanged: onChanged, textInputAction: TextInputAction.search, textCapitalization: TextCapitalization.words,
      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
      decoration: InputDecoration(
        hintText: 'Search customers',
        prefixIcon: Icon(Icons.search_rounded, color: b.muted),
        suffixIcon: ValueListenableBuilder<TextEditingValue>(
          valueListenable: controller,
          builder: (_, v, _) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 150),
            child: v.text.isEmpty
                ? const SizedBox.shrink(key: ValueKey('e'))
                : IconButton(key: const ValueKey('c'), tooltip: 'Clear search', icon: Icon(Icons.close_rounded, color: b.muted), onPressed: onClear),
          ),
        ),
      ),
    );
  }
}

class _AddPerson extends StatelessWidget {
  const _AddPerson({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return Semantics(
      button: true, label: 'Add a person', excludeSemantics: true,
      child: Tooltip(
        message: 'Add a person',
        child: Pressable(
          onTap: onTap, scale: .86,
          child: Container(width: 48, height: 48, decoration: BoxDecoration(shape: BoxShape.circle, color: b.accent.withValues(alpha: .14)), child: Icon(Icons.person_add_alt_1_rounded, color: b.accent, size: 24)),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.kind, required this.title, required this.text, this.action, this.onAction});
  final String kind, title, text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20),
      child: Column(children: [
        ShapeBadge(kind, size: 72),
        const SizedBox(height: 16),
        Text(title, textAlign: TextAlign.center, style: context.text.titleLarge),
        const SizedBox(height: 4),
        Text(text, textAlign: TextAlign.center, style: TextStyle(color: b.muted, fontSize: 15)),
        if (action != null) ...[
          const SizedBox(height: 14),
          ConstrainedBox(constraints: const BoxConstraints(maxWidth: 240), child: AppButton(label: action!, secondary: true, onTap: onAction)),
        ],
      ]),
    );
  }
}
