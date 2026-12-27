import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/format.dart';
import '../../core/config.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/game.dart';
import '../../core/widgets/shapes.dart';
import '../../data/repositories/ledger_repository.dart';
import '../../domain/models.dart';
import '../../providers.dart';
import '../day/day_sheet.dart';

const _kinds = {EntryType.income: 'x', EntryType.loan: 'o', EntryType.payment: 't', EntryType.expense: 's'};
const _names = {EntryType.income: 'Income', EntryType.loan: 'Loan', EntryType.payment: 'Payment', EntryType.expense: 'Expense'};

String entryTitle(Entry e) => e.type == EntryType.income ? 'Income' : e.who;

/// One row of the entry lists. Tapping it opens the change/delete sheet.
class EntryRow extends StatelessWidget {
  const EntryRow(this.e, {super.key, this.onTap, this.divider = true});
  final Entry e;
  final VoidCallback? onTap;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final sign = e.type == EntryType.payment ? '+' : e.type == EntryType.expense ? '−' : '';
    return ListRow(
      leading: ShapeBadge(_kinds[e.type]!, size: 38), title: entryTitle(e), divider: divider,
      subtitle: '${dayLabel(e.date)}${e.note.isEmpty ? '' : ' · ${e.note}'}',
      onTap: onTap,
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        Text('$sign${fmt(e.amount)}', style: num(TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: e.type == EntryType.payment ? b.t : b.ink))),
        const SizedBox(width: 6),
        Icon(Icons.edit_rounded, size: 16, color: b.muted),
      ]),
    );
  }
}

Future<void> showEntrySheet(BuildContext context, Entry e) => showAppSheet(context, (c) => EntrySheet(entry: e));

/// Every entry, searchable. With [who] it shows only that person's credits and payments.
Future<void> showEntriesSheet(BuildContext context, {String? who}) => showAppSheet(context, (c) => _EntriesList(who: who));

class _EntriesList extends ConsumerStatefulWidget {
  const _EntriesList({this.who});
  final String? who;
  @override
  ConsumerState<_EntriesList> createState() => _EntriesListState();
}

class _EntriesListState extends ConsumerState<_EntriesList> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final all = ref.watch(allEntriesProvider).value ?? const <Entry>[];
    var rows = widget.who == null ? all : all.where((e) => e.who.toLowerCase() == widget.who!.toLowerCase()).toList();
    if (q.isNotEmpty) {
      final k = q.toLowerCase();
      rows = rows.where((e) => '${entryTitle(e)} ${e.note} ${e.date} ${e.amount}'.toLowerCase().contains(k)).toList();
    }
    return SizedBox(
      height: MediaQuery.of(context).size.height * .8,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 4),
          child: Align(alignment: Alignment.centerLeft, child: Text(widget.who == null ? 'All entries' : '${widget.who}: entries', style: context.text.headlineMedium)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 12),
          child: TextField(onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search name, note or amount')),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
            if (rows.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text('Nothing found.', style: TextStyle(color: context.brand.muted))),
            if (rows.isNotEmpty) RowCard(children: [for (final e in rows.take(200)) EntryRow(e, onTap: () => quickEdit(context, e))]),
          ]),
        ),
      ]),
    );
  }
}

/// Change or delete one entry. A change replaces the entry; the old figure stays in the books and in the activity log.
class EntrySheet extends ConsumerStatefulWidget {
  const EntrySheet({super.key, required this.entry});
  final Entry entry;
  @override
  ConsumerState<EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends ConsumerState<EntrySheet> {
  late EntryType type = widget.entry.type;
  late String date = widget.entry.date, who = widget.entry.who;
  late final amount = TextEditingController(text: fmt(widget.entry.amount));
  late final note = TextEditingController(text: widget.entry.note);
  String? err;
  bool busy = false, confirmDelete = false;

  @override
  void dispose() {
    amount.dispose();
    note.dispose();
    super.dispose();
  }

  bool get _changed {
    final e = widget.entry;
    return type != e.type || date != e.date || (type != EntryType.income && who != e.who) || parseAmount(amount.text) != e.amount || note.text.trim() != e.note;
  }

  Future<void> _save() async {
    setState(() { busy = true; err = null; });
    final r = await ref.read(repoProvider).editEntry(widget.entry, type: type, date: date, who: who, amount: parseAmount(amount.text), note: note.text);
    if (!mounted) return;
    if (!r.ok) {
      setState(() { busy = false; err = r.error; });
      return;
    }
    HapticFeedback.mediumImpact();
    Navigator.pop(context);
    showToast(context, 'Changed. The old figure is kept in the log.', good: true);
  }

  Future<void> _delete() async {
    if (!confirmDelete) {
      setState(() => confirmDelete = true);
      return;
    }
    setState(() { busy = true; err = null; });
    final e = await ref.read(repoProvider).voidEntry(widget.entry.id);
    if (!mounted) return;
    if (e != null) {
      setState(() { busy = false; err = e; });
      return;
    }
    Navigator.pop(context);
    showToast(context, 'Deleted. It is kept in the log.', good: true);
  }

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final today = todayYmd();
    final yesterday = addDays(today, -1);
    final custom = date != today && date != yesterday;
    final people = ref.watch(peopleProvider).value ?? const <PersonView>[];
    final cats = ref.watch(categoriesProvider).value ?? const <String>[];
    Widget label(String t) => Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(t, style: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 14)));
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Change or delete', style: context.text.headlineMedium),
          const SizedBox(height: 4),
          Text('Entered by ${widget.entry.createdBy.isEmpty ? 'someone' : widget.entry.createdBy}. Every change is logged.', style: TextStyle(color: b.muted, fontSize: 13.5)),
          const SizedBox(height: 16),
          Row(children: [
            for (final t in EntryType.values)
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(right: t == EntryType.expense ? 0 : 8),
                  child: Semantics(
                    button: true, selected: t == type, label: _names[t],
                    child: Pressable(
                      onTap: () => setState(() { type = t; who = t == widget.entry.type ? widget.entry.who : ''; }), scale: .92,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        decoration: BoxDecoration(color: t == type ? b.shape(_kinds[t]!).withValues(alpha: .16) : b.surface, borderRadius: BorderRadius.circular(18)),
                        child: Column(children: [
                          ShapeMark(_kinds[t]!, size: 22),
                          const SizedBox(height: 4),
                          Text(_names[t]!, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: t == type ? b.shape(_kinds[t]!) : b.ink)),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 18),
          label('Date'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Pill('Today', selected: date == today, onTap: () => setState(() => date = today)),
            Pill('Yesterday', selected: date == yesterday, onTap: () => setState(() => date = yesterday)),
            Pill(custom ? dayLabel(date) : 'Pick a date', selected: custom, leading: Icon(Icons.calendar_today_rounded, size: 16, color: custom ? b.bg : b.ink), onTap: () async {
              final d = await showDatePicker(context: context, initialDate: parseYmd(date), firstDate: parseYmd(kWorkbookStart), lastDate: parseYmd(today));
              if (d != null) setState(() => date = ymd(d));
            }),
          ]),
          if (type != EntryType.income) ...[
            const SizedBox(height: 18),
            label(type == EntryType.expense ? 'Category' : 'Person'),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (type == EntryType.expense)
                for (final c in cats) Pill(c, selected: c == who, onTap: () => setState(() => who = c))
              else
                for (final p in people) Pill(p.name, small: true, selected: p.name == who, leading: Avatar(p.name, size: 22), onTap: () => setState(() => who = p.name)),
            ]),
          ],
          const SizedBox(height: 18),
          label(type == EntryType.income ? 'Total income for the day' : 'Amount'),
          GameField(glow: b.shape(_kinds[type]!), field: TextField(
            controller: amount, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}),
            inputFormatters: [AmountFormatter()],
            style: num(const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -.8)),
            decoration: InputDecoration(hintText: '0', suffixText: 'RWF', suffixStyle: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 16)),
          )),
          if (type != EntryType.income) ...[
            const SizedBox(height: 18),
            label('Note'),
            GameField(field: TextField(controller: note, maxLength: 120, onChanged: (_) => setState(() {}), decoration: const InputDecoration(counterText: '', hintText: 'optional'))),
          ],
          if (err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(err!, style: TextStyle(color: b.o, fontWeight: FontWeight.w700))),
          const SizedBox(height: 20),
          AppButton(label: 'Save change', busy: busy, onTap: _changed && !busy ? _save : null),
          const SizedBox(height: 10),
          AppButton(label: confirmDelete ? 'Tap again to delete for good' : 'Delete this entry', secondary: !confirmDelete, color: confirmDelete ? b.o : null, onTap: busy ? null : _delete),
        ]),
      ),
    );
  }
}

class AmountFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) {
    final s = formatAmountInput(v.text);
    return TextEditingValue(text: s, selection: TextSelection.collapsed(offset: s.length));
  }
}
