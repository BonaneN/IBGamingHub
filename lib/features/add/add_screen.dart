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
import '../shell/sync_chip.dart';

class AddForm {
  const AddForm({this.type = EntryType.income, this.date = '', this.who = '', this.amount = '', this.note = '', this.busy = false, this.result});
  final EntryType type;
  final String date, who, amount, note;
  final bool busy;
  final AddResult? result;

  AddForm copyWith({EntryType? type, String? date, String? who, String? amount, String? note, bool? busy, AddResult? result, bool clearResult = false}) => AddForm(
        type: type ?? this.type, date: date ?? this.date, who: who ?? this.who, amount: amount ?? this.amount,
        note: note ?? this.note, busy: busy ?? this.busy, result: clearResult ? null : (result ?? this.result),
      );
}

class AddController extends Notifier<AddForm> {
  @override
  AddForm build() => AddForm(date: todayYmd());

  void setType(EntryType t) => state = state.copyWith(type: t, who: '', clearResult: true);
  void setDate(String d) => state = state.copyWith(date: d);
  void setWho(String w) => state = state.copyWith(who: w);
  void setAmount(String a) => state = state.copyWith(amount: a);
  void setNote(String n) => state = state.copyWith(note: n);
  void prefill(AddPrefill p) => state = AddForm(type: p.type, who: p.who, date: p.date ?? todayYmd());

  Future<void> save() async {
    final f = state;
    if (f.busy) return;
    final amount = parseAmount(f.amount);
    AddResult fail(String m) {
      state = f.copyWith(result: AddResult.fail(m));
      return state.result!;
    }

    if (f.amount.isEmpty) { fail('Enter an amount.'); return; }
    if (amount == 0 && f.type != EntryType.income) { fail('Enter an amount more than 0.'); return; }
    if (f.type != EntryType.income && f.who.isEmpty) { fail(f.type == EntryType.expense ? 'Choose a category.' : 'Choose a person.'); return; }
    state = f.copyWith(busy: true, clearResult: true);
    final r = await ref.read(repoProvider).addEntry(type: f.type, date: f.date, who: f.who, amount: amount, note: f.note);
    state = r.ok ? f.copyWith(busy: false, amount: '', note: '', result: r) : f.copyWith(busy: false, result: r);
    if (r.ok) HapticFeedback.mediumImpact();
  }

  Future<void> undo() async {
    final id = state.result?.entryId;
    if (id == null) return;
    final err = await ref.read(repoProvider).voidEntry(id);
    if (err == null) state = state.copyWith(clearResult: true);
  }
}

final addControllerProvider = NotifierProvider<AddController, AddForm>(AddController.new);

const _kinds = {EntryType.income: 'x', EntryType.loan: 'o', EntryType.payment: 't', EntryType.expense: 's'};
const _names = {EntryType.income: 'Income', EntryType.loan: 'Loan', EntryType.payment: 'Payment', EntryType.expense: 'Expense'};

class AddScreen extends ConsumerStatefulWidget {
  const AddScreen({super.key});
  @override
  ConsumerState<AddScreen> createState() => _AddScreenState();
}

class _AddScreenState extends ConsumerState<AddScreen> {
  final _amount = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(addPrefillProvider, (_, p) {
      if (p != null) {
        ref.read(addControllerProvider.notifier).prefill(p);
        _amount.clear();
        _note.clear();
      }
    });
    ref.listen(addControllerProvider.select((f) => f.amount), (_, a) {
      if (a.isEmpty && _amount.text.isNotEmpty) _amount.clear();
    });
    ref.listen(addControllerProvider.select((f) => f.note), (_, n) {
      if (n.isEmpty && _note.text.isNotEmpty) _note.clear();
    });
    final f = ref.watch(addControllerProvider);
    final ctl = ref.read(addControllerProvider.notifier);
    final b = context.brand;
    final today = todayYmd();
    final yesterday = addDays(today, -1);
    final custom = f.date != today && f.date != yesterday;
    final t = f.type;
    final people = ref.watch(peopleProvider).value ?? const <PersonView>[];
    final cats = ref.watch(categoriesProvider).value ?? const <String>[];
    final recent = ref.watch(recentProvider).value ?? const <Entry>[];
    final amt = parseAmount(f.amount);
    final list = t == EntryType.payment ? people.where((p) => p.owed > 0).toList() : people;
    final shown = list.take(7).toList();
    final selected = people.where((p) => p.name == f.who).firstOrNull;
    if (selected != null && !shown.any((p) => p.name == f.who)) shown.insert(0, selected);
    final owedSel = t == EntryType.payment ? selected?.owed : null;

    return TabPage(tab: 2, children: [
      const ScreenHeader(title: 'Add'),
      Row(children: [
        for (final e in EntryType.values)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(right: e == EntryType.expense ? 0 : 8),
              child: _TypeTile(kind: _kinds[e]!, label: _names[e]!, on: e == t, onTap: () => ctl.setType(e)),
            ),
          ),
      ]),
      if (f.result != null)
        f.result!.ok
            ? Callout(tone: CalloutTone.good, title: f.result!.message, lines: [...f.result!.lines, if (f.result!.warn.isNotEmpty) f.result!.warn], action: t == EntryType.income || !ref.watch(authControllerProvider).isOwner ? null : 'Undo this entry', onAction: ctl.undo)
            : Callout(tone: CalloutTone.bad, title: f.result!.error ?? 'Could not save.'),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _Label('Date'),
          Wrap(spacing: 8, runSpacing: 8, children: [
            Pill('Today', selected: f.date == today, onTap: () => ctl.setDate(today)),
            Pill('Yesterday', selected: f.date == yesterday, onTap: () => ctl.setDate(yesterday)),
            Pill(custom ? dayLabel(f.date) : 'Pick a date', selected: custom, leading: Icon(Icons.calendar_today_rounded, size: 16, color: custom ? b.bg : b.ink), onTap: () async {
              final d = await showDatePicker(
                context: context, initialDate: parseYmd(f.date), firstDate: parseYmd(kWorkbookStart), lastDate: parseYmd(today),
              );
              if (d != null) ctl.setDate(ymd(d));
            }),
          ]),
          if (t != EntryType.income) ...[
            const SizedBox(height: 20),
            _Label(switch (t) { EntryType.loan => 'Who took the loan', EntryType.payment => 'Who paid', _ => 'Category' }),
            if (t == EntryType.expense)
              Wrap(spacing: 8, runSpacing: 8, children: [for (final c in cats) Pill(c, selected: c == f.who, onTap: () => ctl.setWho(c))])
            else
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final p in shown)
                  Pill(p.name, selected: p.name == f.who, small: true, leading: Avatar(p.name, size: 22), trailingText: t == EntryType.payment ? fmt(p.owed) : null, onTap: () => ctl.setWho(p.name)),
                if (list.length > shown.length) Pill('All ${list.length}', small: true, onTap: () => _pickPerson(list)),
                Pill('+ New', small: true, onTap: () => showNewPersonSheet(context, ref, onCreated: ctl.setWho)),
              ]),
            if (t == EntryType.payment && list.isEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text('Nobody owes anything, so there is nothing to collect.', style: TextStyle(color: b.muted))),
            if (owedSel != null && owedSel > 0) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${f.who} owes ${fmt(owedSel)} RWF.', style: TextStyle(color: b.muted, fontWeight: FontWeight.w600))),
          ],
          const SizedBox(height: 20),
          _Label(t == EntryType.income ? 'Total income for the day' : 'Amount'),
          GameField(glow: b.shape(_kinds[t]!), field: TextField(
            controller: _amount,
            keyboardType: TextInputType.number,
            inputFormatters: [_AmountFormatter()],
            onChanged: ctl.setAmount,
            style: num(const TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -.8)),
            decoration: InputDecoration(hintText: '0', suffixText: 'RWF', suffixStyle: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 16)),
          )),
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(amt > 0 ? '${fmt(amt)} RWF' : t == EntryType.income ? 'Enter 0 if you were closed.' : 'Tip: type 5k for 5,000.', style: TextStyle(color: b.muted, fontSize: 13.5)),
          ),
          if (t != EntryType.income) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final v in const [1000, 2000, 5000, 10000]) Pill(fmt(v), small: true, onTap: () { _amount.text = fmt(v); ctl.setAmount(fmt(v)); }),
              if (owedSel != null && owedSel > 0) Pill('All ${fmt(owedSel)}', small: true, selected: true, onTap: () { _amount.text = fmt(owedSel); ctl.setAmount(fmt(owedSel)); }),
            ]),
            const SizedBox(height: 20),
            _Label('Note', hint: 'optional'),
            GameField(field: TextField(
              controller: _note, maxLength: 120, onChanged: ctl.setNote,
              decoration: InputDecoration(counterText: '', hintText: t == EntryType.loan ? 'e.g. played FIFA' : t == EntryType.payment ? 'e.g. paid cash' : 'e.g. token for meter'),
            )),
          ],
          const SizedBox(height: 22),
          AppButton(label: 'Save ${_names[t]!.toLowerCase()}', busy: f.busy, onTap: () async {
            await ctl.save();
            if (context.mounted && ref.read(addControllerProvider).result?.ok == true) {
              burstShapes(context);
              showToast(context, '${_names[t]!} saved  +${t == EntryType.income ? 25 : 10} XP', good: true);
            }
          }),
          const SizedBox(height: 10),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.phone_iphone_rounded, size: 15, color: b.muted),
            const SizedBox(width: 6),
            Flexible(child: Text('Saved to the shared books right away.', textAlign: TextAlign.center, style: TextStyle(color: b.muted, fontSize: 12.5))),
          ]),
        ]),
      ),
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const SectionHead('Recent entries'),
        if (recent.isEmpty)
          AppCard(child: Text('Nothing recorded yet.', style: TextStyle(color: b.muted)))
        else
          RowCard(children: [
            for (final e in recent.take(8))
              ListRow(
                leading: ShapeBadge(_kinds[e.type]!, size: 38), title: e.who,
                subtitle: '${dayLabel(e.date)}${e.note.isEmpty ? '' : ' · ${e.note}'}',
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  Text('${e.type == EntryType.payment ? '+' : e.type == EntryType.expense ? '−' : ''}${fmt(e.amount)}', style: num(TextStyle(fontWeight: FontWeight.w800, fontSize: 17, color: e.type == EntryType.payment ? b.t : b.ink))),
                ]),
              ),
          ]),
      ]),
    ]);
  }

  void _pickPerson(List<PersonView> list) {
    final ctl = ref.read(addControllerProvider.notifier);
    showAppSheet(context, (c) => _PersonPicker(list: list, onPick: (n) { ctl.setWho(n); Navigator.pop(c); }));
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text, {this.hint});
  final String text;
  final String? hint;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(children: [
          Flexible(child: Text(text, overflow: TextOverflow.ellipsis, style: TextStyle(color: context.brand.muted, fontWeight: FontWeight.w700, fontSize: 14))),
          if (hint != null) Text('  $hint', style: TextStyle(color: context.brand.muted.withValues(alpha: .6), fontSize: 13)),
        ]),
      );
}

class _TypeTile extends StatelessWidget {
  const _TypeTile({required this.kind, required this.label, required this.on, required this.onTap});
  final String kind, label;
  final bool on;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final c = b.shape(kind);
    return Semantics(
      button: true, selected: on, label: label,
      child: Pressable(
        onTap: onTap, scale: .9,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic,
          transform: Matrix4.translationValues(0, on ? -4 : 0, 0),
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            color: on ? c.withValues(alpha: .16) : b.surface, borderRadius: BorderRadius.circular(22),
          ),
          child: Column(children: [
            AnimatedScale(scale: on ? 1.2 : 1, duration: const Duration(milliseconds: 420), curve: Curves.elasticOut, child: ShapeMark(kind, size: 28)),
            const SizedBox(height: 6),
            Text(label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 13, color: on ? c : b.ink)),
          ]),
        ),
      ),
    );
  }
}

/// Types "5000" as "5,000"; a trailing k means thousands.
class _AmountFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) {
    final s = formatAmountInput(v.text);
    return TextEditingValue(text: s, selection: TextSelection.collapsed(offset: s.length));
  }
}

class _PersonPicker extends StatefulWidget {
  const _PersonPicker({required this.list, required this.onPick});
  final List<PersonView> list;
  final void Function(String) onPick;
  @override
  State<_PersonPicker> createState() => _PersonPickerState();
}

class _PersonPickerState extends State<_PersonPicker> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final rows = widget.list.where((p) => q.isEmpty || p.name.toLowerCase().contains(q.toLowerCase())).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * .7,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
          child: TextField(autofocus: true, onChanged: (v) => setState(() => q = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search_rounded), hintText: 'Search a name')),
        ),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(18, 0, 18, 24), children: [
            if (rows.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text('No one matches that name.', style: TextStyle(color: context.brand.muted))),
            if (rows.isNotEmpty)
              RowCard(children: [
                for (final p in rows) ListRow(leading: Avatar(p.name), title: p.name, trailing: p.owed > 0 ? Text(fmt(p.owed), style: num(const TextStyle(fontWeight: FontWeight.w800))) : null, onTap: () => widget.onPick(p.name)),
              ]),
          ]),
        ),
      ]),
    );
  }
}

Future<void> showNewPersonSheet(BuildContext context, WidgetRef ref, {void Function(String)? onCreated}) {
  return showAppSheet(context, (c) => _NewPerson(ref: ref, onCreated: onCreated));
}

class _NewPerson extends StatefulWidget {
  const _NewPerson({required this.ref, this.onCreated});
  final WidgetRef ref;
  final void Function(String)? onCreated;
  @override
  State<_NewPerson> createState() => _NewPersonState();
}

class _NewPersonState extends State<_NewPerson> {
  final name = TextEditingController(), notes = TextEditingController();
  String? err;
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() { busy = true; err = null; });
    final r = await widget.ref.read(repoProvider).addPerson(name.text, notes: notes.text);
    if (!mounted) return;
    if (!r.ok) {
      setState(() { busy = false; err = r.error; });
      return;
    }
    widget.onCreated?.call(r.entryId!);
    Navigator.pop(context);
    showToast(context, '${r.entryId} added', good: true);
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('New person', style: context.text.headlineMedium),
          const SizedBox(height: 16),
          _Label('Name'),
          TextField(controller: name, autofocus: true, textCapitalization: TextCapitalization.words, maxLength: 40, decoration: const InputDecoration(counterText: '', hintText: 'e.g. Jean Claude')),
          const SizedBox(height: 14),
          _Label('Phone or notes', hint: 'optional'),
          TextField(controller: notes, keyboardType: TextInputType.phone, maxLength: 60, decoration: const InputDecoration(counterText: '', hintText: 'e.g. 0788 123 456')),
          if (err != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(err!, style: TextStyle(color: context.brand.o, fontWeight: FontWeight.w600))),
          const SizedBox(height: 18),
          AppButton(label: 'Add person', busy: busy, onTap: _save),
        ]),
      );
}
