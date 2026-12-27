import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/game.dart';
import '../../core/widgets/shapes.dart';
import '../../domain/models.dart';
import '../../providers.dart';
import '../add/entry_sheet.dart';

const _shapeOf = {
  EntryType.income: 'x',
  EntryType.loan: 'o',
  EntryType.payment: 't',
  EntryType.expense: 's',
};
const _nameOf = {
  EntryType.income: 'Income',
  EntryType.loan: 'Loan',
  EntryType.payment: 'Payment',
  EntryType.expense: 'Expense',
};

/// What a quick edit did, so the caller can say so (and offer Undo after a removal).
class EditOutcome {
  const EditOutcome(this.message, {this.removed});
  final String message;
  final Entry? removed;
}

/// Every record of one day in one place: fix an amount, remove a record, or add another, without hunting through lists.
Future<void> showDaySheet(BuildContext context, String date) =>
    showAppSheet(context, (c) => DaySheet(date: date));

/// Big, single-purpose editor: change the amount of one record, or remove it.
Future<EditOutcome?> showQuickEdit(BuildContext context, Entry e) =>
    showAppSheet<EditOutcome>(context, (c) => QuickEditSheet(entry: e));

/// Quick edit from a plain list: says what happened with a toast once the sheet is closed.
Future<void> quickEdit(BuildContext context, Entry e) async {
  final r = await showQuickEdit(context, e);
  if (r != null && context.mounted) showToast(context, r.message, good: true);
}

class DaySheet extends ConsumerStatefulWidget {
  const DaySheet({super.key, required this.date});
  final String date;
  @override
  ConsumerState<DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends ConsumerState<DaySheet> {
  late String date = widget.date;
  String? note, error;
  Entry? undo;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _say(String m, {Entry? undoable}) {
    _timer?.cancel();
    setState(() {
      note = m;
      undo = undoable;
      error = null;
    });
    _timer = Timer(const Duration(seconds: 7), () {
      if (mounted) {
        setState(() {
          note = null;
          undo = null;
        });
      }
    });
  }

  void _shift(int n) {
    final today = todayYmd(), next = addDays(date, n);
    if (next.compareTo(today) > 0 || next.compareTo(kWorkbookStart) < 0) return;
    HapticFeedback.selectionClick();
    setState(() {
      date = next;
      note = null;
      undo = null;
    });
  }

  Future<void> _edit(Entry e) async {
    final r = await showQuickEdit(context, e);
    if (r != null && mounted) _say(r.message, undoable: r.removed);
  }

  Future<void> _remove(Entry e) async {
    HapticFeedback.mediumImpact();
    final err = await ref.read(repoProvider).voidEntry(e.id);
    if (!mounted) return;
    if (err != null) {
      setState(() => error = err);
      return;
    }
    _say(
      'Removed ${entryTitle(e).toLowerCase()} ${fmt(e.amount)}',
      undoable: e,
    );
  }

  Future<void> _undo() async {
    final e = undo;
    if (e == null) return;
    setState(() {
      undo = null;
      note = null;
    });
    final r = await ref
        .read(repoProvider)
        .addEntry(
          type: e.type,
          date: e.date,
          who: e.who,
          amount: e.amount,
          note: e.note,
        );
    if (!mounted) return;
    if (r.ok) {
      HapticFeedback.lightImpact();
      _say('Put back');
    } else {
      setState(() => error = r.error);
    }
  }

  void _add(EntryType t) {
    Navigator.pop(context);
    ref
        .read(addPrefillProvider.notifier)
        .set(
          AddPrefill(
            t,
            date: date,
            stamp: DateTime.now().microsecondsSinceEpoch,
          ),
        );
    ref.read(tabProvider.notifier).go(2);
  }

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final today = todayYmd();
    final all = ref.watch(allEntriesProvider).value;
    final rows = [...(all ?? const <Entry>[]).where((e) => e.date == date)]
      ..sort((a, c) => a.createdAt.compareTo(c.createdAt));
    final incomes = rows.where((e) => e.type == EntryType.income).toList();
    final counted = incomes.isEmpty
        ? null
        : incomes.reduce((a, c) => a.createdAt >= c.createdAt ? a : c);
    int sum(EntryType t) =>
        rows.where((e) => e.type == t).fold(0, (a, e) => a + e.amount);
    final income = counted?.amount ?? 0,
        loans = sum(EntryType.loan),
        paid = sum(EntryType.payment),
        spent = sum(EntryType.expense);
    final net = income - loans + paid - spent;
    final label = date == today
        ? 'Today'
        : date == addDays(today, -1)
        ? 'Yesterday'
        : weekdaysLong[weekdayIndex(date)];
    final prevOk = date.compareTo(kWorkbookStart) > 0,
        nextOk = date.compareTo(today) < 0;

    Widget arrow(IconData i, bool ok, VoidCallback f, String tip) => Semantics(
      button: true,
      label: tip,
      enabled: ok,
      child: Pressable(
        onTap: ok ? f : null,
        scale: .9,
        child: Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(color: b.surface, shape: BoxShape.circle),
          child: Icon(i, color: ok ? b.ink : b.muted.withValues(alpha: .4)),
        ),
      ),
    );
    Widget stat(String k, String name, int v) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ShapeMark(k, size: 13),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: b.muted,
                    fontWeight: FontWeight.w700,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              v == 0 ? '–' : short(v),
              style: num(
                const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                  letterSpacing: -.3,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    return SizedBox(
      height: MediaQuery.of(context).size.height * .88,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                arrow(
                  Icons.chevron_left_rounded,
                  prevOk,
                  () => _shift(-1),
                  'Previous day',
                ),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () async {
                      final d = await showDatePicker(
                        context: context,
                        initialDate: parseYmd(date),
                        firstDate: parseYmd(kWorkbookStart),
                        lastDate: parseYmd(today),
                      );
                      if (d != null && mounted) {
                        setState(() {
                          date = ymd(d);
                          note = null;
                          undo = null;
                        });
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        children: [
                          Text(label, style: context.text.headlineMedium),
                          Text(
                            dayLabel(date, year: true),
                            style: TextStyle(
                              color: b.muted,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                arrow(
                  Icons.chevron_right_rounded,
                  nextOk,
                  () => _shift(1),
                  'Next day',
                ),
              ],
            ),
          ),
          Expanded(
            child: all == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AppCard(
                          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                          child: Column(
                            children: [
                              Row(
                                children: [
                                  stat('x', 'Income', income),
                                  stat('o', 'Credit', loans),
                                  stat('t', 'Paid back', paid),
                                  stat('s', 'Expenses', spent),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Flexible(
                                    child: Text(
                                      'Net cash for the day',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: b.muted,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    signed(net),
                                    style: num(
                                      TextStyle(
                                        fontWeight: FontWeight.w800,
                                        fontSize: 20,
                                        color: net > 0
                                            ? b.t
                                            : net < 0
                                            ? b.o
                                            : b.ink,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (counted == null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Callout(
                            tone: CalloutTone.warn,
                            title: 'No income entered for this day',
                            lines: const [
                              'Cash and balance are understated until you add it.',
                            ],
                            action: 'Add income',
                            onAction: () => _add(EntryType.income),
                          ),
                        ),
                      if (rows.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 28),
                          child: Column(
                            children: [
                              Icon(
                                Icons.event_available_rounded,
                                size: 40,
                                color: b.muted.withValues(alpha: .6),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                'Nothing recorded for this day',
                                style: TextStyle(
                                  color: b.muted,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                ),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        Padding(
                          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                          child: Text(
                            'Tap a record to fix its amount. The bin removes it (you can undo).',
                            style: TextStyle(
                              color: b.muted,
                              fontSize: 13,
                              height: 1.35,
                            ),
                          ),
                        ),
                        RowCard(
                          children: [
                            for (final (i, e) in rows.indexed)
                              EntryRowInDay(
                                e,
                                last: i == rows.length - 1,
                                counted:
                                    e.type != EntryType.income ||
                                    e.id == counted?.id,
                                onEdit: () => _edit(e),
                                onRemove: () => _remove(e),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            child: (note == null && error == null)
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
                      decoration: BoxDecoration(
                        color: error != null
                            ? b.o.withValues(alpha: .14)
                            : b.ink,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            error != null
                                ? Icons.error_outline_rounded
                                : Icons.check_circle_rounded,
                            size: 20,
                            color: error != null
                                ? b.o
                                : const Color(0xFF45D893),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              error ?? note!,
                              style: TextStyle(
                                color: error != null ? b.o : b.bg,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                          ),
                          if (undo != null)
                            TextButton(
                              onPressed: _undo,
                              child: Text(
                                'Undo',
                                style: TextStyle(
                                  color: b.bg,
                                  fontWeight: FontWeight.w800,
                                  decoration: TextDecoration.underline,
                                  decorationColor: b.bg,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                children: [
                  for (final t in EntryType.values)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(
                          right: t == EntryType.expense ? 0 : 8,
                        ),
                        child: Semantics(
                          button: true,
                          label: 'Add ${_nameOf[t]!.toLowerCase()} to this day',
                          child: Pressable(
                            onTap: () => _add(t),
                            scale: .92,
                            child: Container(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              decoration: BoxDecoration(
                                color: b
                                    .shape(_shapeOf[t]!)
                                    .withValues(alpha: .14),
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Column(
                                children: [
                                  ShapeMark(_shapeOf[t]!, size: 20),
                                  const SizedBox(height: 4),
                                  Text(
                                    '+ ${_nameOf[t]!}',
                                    maxLines: 1,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      fontSize: 12,
                                      color: b.shape(_shapeOf[t]!),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A single record inside the day sheet.
class EntryRowInDay extends StatelessWidget {
  const EntryRowInDay(
    this.e, {
    super.key,
    required this.last,
    required this.counted,
    required this.onEdit,
    required this.onRemove,
  });
  final Entry e;
  final bool last, counted;
  final VoidCallback onEdit, onRemove;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final sign = e.type == EntryType.payment
        ? '+'
        : e.type == EntryType.expense
        ? '−'
        : '';
    final sub = [
      if (!counted) 'older figure, not counted',
      if (e.note.isNotEmpty) e.note,
      if (e.createdBy.isNotEmpty) 'by ${e.createdBy}',
    ].join(' · ');
    return Semantics(
      label:
          '${_nameOf[e.type]} ${entryTitle(e)} ${fmt(e.amount)}. Tap to change.',
      child: InkWell(
        onTap: onEdit,
        child: Container(
          decoration: BoxDecoration(
            border: last ? null : Border(bottom: BorderSide(color: b.line)),
          ),
          padding: const EdgeInsets.fromLTRB(12, 10, 2, 10),
          child: Opacity(
            opacity: counted ? 1 : .55,
            child: Row(
              children: [
                ShapeBadge(_shapeOf[e.type]!, size: 40),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entryTitle(e),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                      if (sub.isNotEmpty)
                        Text(
                          sub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(color: b.muted, fontSize: 12.5),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 104),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          '$sign${fmt(e.amount)}',
                          style: num(
                            TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 17,
                              color: e.type == EntryType.payment ? b.t : b.ink,
                            ),
                          ),
                        ),
                      ),
                      Text(
                        'Tap to fix',
                        maxLines: 1,
                        style: TextStyle(
                          color: b.accent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Remove',
                  onPressed: onRemove,
                  icon: Icon(Icons.delete_outline_rounded, color: b.o),
                  constraints: const BoxConstraints(
                    minWidth: 46,
                    minHeight: 46,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class QuickEditSheet extends ConsumerStatefulWidget {
  const QuickEditSheet({super.key, required this.entry});
  final Entry entry;
  @override
  ConsumerState<QuickEditSheet> createState() => _QuickEditSheetState();
}

class _QuickEditSheetState extends ConsumerState<QuickEditSheet> {
  late final amount = TextEditingController(text: fmt(widget.entry.amount));
  String? err;
  bool busy = false, confirm = false;

  @override
  void initState() {
    super.initState();
    amount.selection = TextSelection(baseOffset: 0, extentOffset: amount.text.length);
  }

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Entry get e => widget.entry;
  int get value => parseAmount(amount.text);
  bool get changed =>
      value != e.amount && (value > 0 || e.type == EntryType.income);

  Future<void> _save() async {
    setState(() {
      busy = true;
      err = null;
    });
    final r = await ref
        .read(repoProvider)
        .editEntry(
          e,
          type: e.type,
          date: e.date,
          who: e.who,
          amount: value,
          note: e.note,
        );
    if (!mounted) return;
    if (!r.ok) {
      setState(() {
        busy = false;
        err = r.error;
      });
      return;
    }
    HapticFeedback.mediumImpact();
    Navigator.pop(
      context,
      EditOutcome(
        'Changed ${entryTitle(e).toLowerCase()} from ${fmt(e.amount)} to ${fmt(value)}',
      ),
    );
  }

  Future<void> _remove() async {
    if (!confirm) {
      setState(() => confirm = true);
      return;
    }
    setState(() {
      busy = true;
      err = null;
    });
    final m = await ref.read(repoProvider).voidEntry(e.id);
    if (!mounted) return;
    if (m != null) {
      setState(() {
        busy = false;
        err = m;
      });
      return;
    }
    HapticFeedback.mediumImpact();
    Navigator.pop(
      context,
      EditOutcome(
        'Removed ${entryTitle(e).toLowerCase()} ${fmt(e.amount)}',
        removed: e,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final glow = b.shape(_shapeOf[e.type]!);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ShapeBadge(_shapeOf[e.type]!, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        entryTitle(e),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.headlineMedium,
                      ),
                      Text(
                        '${_nameOf[e.type]} · ${dayLabel(e.date)}${e.note.isEmpty ? '' : ' · ${e.note}'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: b.muted, fontSize: 13.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Text(
              e.type == EntryType.income
                  ? 'Total income for the day'
                  : 'Amount',
              style: TextStyle(
                color: b.muted,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 8),
            GameField(
              glow: glow,
              field: TextField(
                controller: amount,
                autofocus: true,
                keyboardType: TextInputType.number,
                onChanged: (_) => setState(() => confirm = false),
                inputFormatters: [AmountFormatter()],
                onSubmitted: (_) {
                  if (changed && !busy) _save();
                },
                style: num(
                  const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -1,
                  ),
                ),
                decoration: InputDecoration(
                  hintText: '0',
                  suffixText: 'RWF',
                  suffixStyle: TextStyle(
                    color: b.muted,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
            ),
            if (changed)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    Text(
                      fmt(e.amount),
                      style: num(
                        TextStyle(
                          color: b.muted,
                          fontWeight: FontWeight.w700,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                    ),
                    Icon(Icons.arrow_forward_rounded, size: 16, color: b.muted),
                    Text(
                      fmt(value),
                      style: num(
                        TextStyle(color: b.t, fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      '(${signed(value - e.amount)})',
                      style: num(
                        TextStyle(
                          color: b.muted,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (err != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  err!,
                  style: TextStyle(color: b.o, fontWeight: FontWeight.w700),
                ),
              ),
            const SizedBox(height: 18),
            AppButton(
              label: 'Save amount',
              busy: busy,
              onTap: changed && !busy ? _save : null,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: busy
                        ? null
                        : () {
                            Navigator.pop(context);
                            showEntrySheet(context, e);
                          },
                    icon: const Icon(Icons.tune_rounded, size: 18),
                    label: const Text('Change date, kind or note'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 2),
            Center(
              child: TextButton.icon(
                onPressed: busy ? null : _remove,
                style: TextButton.styleFrom(foregroundColor: b.o),
                icon: Icon(
                  confirm
                      ? Icons.delete_forever_rounded
                      : Icons.delete_outline_rounded,
                  size: 20,
                ),
                label: Text(
                  confirm ? 'Tap again to remove it' : 'Remove this record',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
