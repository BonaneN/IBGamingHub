import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/format.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/debt_widgets.dart';
import '../../core/widgets/game.dart';
import '../../core/widgets/shapes.dart';
import '../../data/repositories/ledger_repository.dart';
import '../../domain/ledger.dart';
import '../../domain/models.dart';
import '../../providers.dart';
import '../add/entry_sheet.dart';

void showPersonSheet(BuildContext context, String name) => showAppSheet(context, (_) => PersonSheet(name: name));

/// One line of the history: a loan still unpaid ('o') or a payment received ('t').
class _Event {
  const _Event(this.kind, this.date, this.amount, {this.remaining, this.late = false});
  final String kind, date;
  final int amount;
  final int? remaining;
  final bool late; // an unpaid loan whose month has ended
}

class PersonSheet extends ConsumerStatefulWidget {
  const PersonSheet({super.key, required this.name});
  final String name;
  @override
  ConsumerState<PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends ConsumerState<PersonSheet> {
  String lang = 'both';
  bool remind = false;
  final msg = TextEditingController();
  final notes = TextEditingController();
  String? shownFor;
  bool notesInit = false;

  @override
  void dispose() {
    msg.dispose();
    notes.dispose();
    super.dispose();
  }

  String _text(PersonDetail d) => lang == 'en' ? d.reminderEn : lang == 'rw' ? d.reminderRw : '${d.reminderEn}\n\n${d.reminderRw}';

  void _record(EntryType type, String who) {
    Navigator.pop(context);
    ref.read(addPrefillProvider.notifier).set(AddPrefill(type, who: who, date: todayYmd(), stamp: DateTime.now().microsecondsSinceEpoch));
    ref.read(tabProvider.notifier).go(2);
  }

  static String _ago(String date) {
    final n = daysBetween(date, todayYmd());
    return n <= 0 ? 'today' : n == 1 ? 'yesterday' : '$n days ago';
  }

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final d = ref.watch(personDetailProvider(widget.name)).value;
    if (d == null) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
    final v = d.view;
    if (!notesInit) { notes.text = v.person.notes; notesInit = true; }
    if (shownFor != '$lang${v.owed}') { msg.text = _text(d); shownFor = '$lang${v.owed}'; }
    final phone = v.person.phone;
    final owes = v.owed > 0;
    final late = owes && v.overdue;
    final ink = overdueInk(context);
    final stage = ageStage(v.days, late);
    final pct = v.lent > 0 ? (v.paid / v.lent).clamp(0.0, 1.0) : 0.0;

    final events = <_Event>[
      for (final o in d.open) _Event('o', o.date, o.amount, remaining: o.remaining, late: isOverdue(o.date, todayYmd())),
      for (final p in d.payments.take(6)) _Event('t', p.date, p.amount),
    ]..sort((a, c) => a.date.isEmpty != c.date.isEmpty ? (a.date.isEmpty ? 1 : -1) : c.date.compareTo(a.date));

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // who
          Row(children: [
            Avatar(v.name, size: 56),
            const SizedBox(width: 14),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(v.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.headlineMedium),
              Row(children: [
                Icon(phone.isNotEmpty ? Icons.call_rounded : Icons.notes_rounded, size: 15, color: b.muted),
                const SizedBox(width: 5),
                Flexible(child: Text(phone.isNotEmpty ? '+$phone' : v.person.notes.isEmpty ? 'No phone saved' : v.person.notes, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: b.muted, fontSize: 14.5))),
              ]),
            ])),
          ]),
          const SizedBox(height: 18),

          // balance
          AppCard(
            radius: 28, glow: late ? b.o : owes ? null : b.t,
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Semantics(
              container: true, label: owes ? 'Owes ${fmt(v.owed)} RWF' : 'Paid up',
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(owes ? 'Owes' : 'Owes nothing', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 15)),
                Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                  Flexible(child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: CountUp(v.owed.toDouble(), style: TextStyle(fontSize: 44, fontWeight: FontWeight.w800, letterSpacing: -1.6, color: owes ? b.ink : paidInk(context))))),
                  const SizedBox(width: 6),
                  Text('RWF', style: TextStyle(color: b.muted, fontWeight: FontWeight.w700, fontSize: 17)),
                ]),
                const SizedBox(height: 8),
                if (owes && v.days != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                    decoration: BoxDecoration(color: stageColor(b, stage).withValues(alpha: .16), borderRadius: BorderRadius.circular(99)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(stageIcon(stage), size: 17, color: late ? ink : stageColor(b, stage)),
                      const SizedBox(width: 6),
                      Flexible(child: Text(late ? (v.overdueAmount < v.owed ? '${fmt(v.overdueAmount)} overdue · ${v.days} ${v.days == 1 ? 'day' : 'days'}' : 'Overdue · ${v.days} ${v.days == 1 ? 'day' : 'days'}') : v.days == 0 ? 'Oldest debt is from today' : 'Oldest debt ${daysLabel(v.days)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: late ? ink : b.ink, fontWeight: FontWeight.w700, fontSize: 13.5))),
                    ]),
                  )
                else if (!owes)
                  Row(children: [Icon(Icons.check_circle_rounded, size: 20, color: paidInk(context)), const SizedBox(width: 6), Text('All paid up', style: TextStyle(color: paidInk(context), fontWeight: FontWeight.w800, fontSize: 15))]),
                if (v.lent > 0) ...[
                  const SizedBox(height: 16),
                  Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                    Text('Paid back', style: TextStyle(color: b.muted, fontWeight: FontWeight.w600, fontSize: 13.5)),
                    Text('${(pct * 100).round()}%', style: num(TextStyle(color: b.ink, fontWeight: FontWeight.w800, fontSize: 13.5))),
                  ]),
                  const SizedBox(height: 6),
                  _Progress(pct),
                  const SizedBox(height: 8),
                  Row(children: [
                    Expanded(child: Text('Lent ${fmt(v.lent)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: num(TextStyle(color: b.muted, fontSize: 13.5)))),
                    Flexible(child: Text('Paid ${fmt(v.paid)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: num(TextStyle(color: b.muted, fontSize: 13.5)))),
                  ]),
                ],
              ]),
            ),
          ),
          const SizedBox(height: 16),

          // actions
          if (owes) ...[
            AppButton(label: 'Collect payment', icon: ShapeMark('t', size: 22, color: Theme.of(context).colorScheme.onPrimary), onTap: () => _record(EntryType.payment, v.name)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _Action(icon: const ShapeMark('o', size: 22), label: 'New loan', onTap: () => _record(EntryType.loan, v.name))),
              const SizedBox(width: 10),
              Expanded(child: _Action(icon: Icon(Icons.chat_bubble_rounded, size: 20, color: b.accent), label: 'Remind', on: remind, onTap: () => setState(() => remind = !remind))),
            ]),
          ] else
            AppButton(label: 'New loan', icon: ShapeMark('o', size: 22, color: Theme.of(context).colorScheme.onPrimary), onTap: () => _record(EntryType.loan, v.name)),

          // reminder composer
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 260), curve: Curves.easeOutCubic, alignment: Alignment.topCenter,
            child: !(owes && remind)
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: AppCard(
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Segmented<String>(value: lang, onChanged: (k) => setState(() => lang = k), items: const [SegmentItem('both', 'Both'), SegmentItem('en', 'English'), SegmentItem('rw', 'Kinyarwanda')]),
                        const SizedBox(height: 12),
                        TextField(controller: msg, maxLines: 8, minLines: 4, decoration: InputDecoration(fillColor: b.surface2, hintText: 'Message')),
                        const SizedBox(height: 12),
                        if (phone.isNotEmpty)
                          Row(children: [
                            Expanded(child: AppButton(label: 'WhatsApp', color: dark ? const Color(0xFF2FCB74) : const Color(0xFF12813F), onTap: () => launchUrl(Uri.parse('https://wa.me/$phone?text=${Uri.encodeComponent(msg.text)}'), mode: LaunchMode.externalApplication))),
                            const SizedBox(width: 10),
                            Expanded(child: AppButton(label: 'Text', secondary: true, onTap: () => launchUrl(Uri.parse('sms:+$phone?body=${Uri.encodeComponent(msg.text)}')))),
                          ])
                        else
                          Row(children: [
                            Icon(Icons.info_outline_rounded, size: 18, color: b.muted),
                            const SizedBox(width: 8),
                            Expanded(child: Text('Save a phone number below to send by WhatsApp or text.', style: TextStyle(color: b.muted, fontSize: 13.5))),
                          ]),
                        const SizedBox(height: 10),
                        AppButton(label: 'Copy message', secondary: true, icon: Icon(Icons.copy_rounded, size: 19, color: b.ink), onTap: () async { await Clipboard.setData(ClipboardData(text: msg.text)); if (context.mounted) showToast(context, 'Message copied', good: true); }),
                      ]),
                    ),
                  ),
          ),

          // history
          if (events.isNotEmpty) ...[
            const SizedBox(height: 20),
            Row(children: [
              const Expanded(child: SectionHead('History')),
              TextButton(onPressed: () => showEntriesSheet(context, who: d.view.name), child: const Text('Edit')),
            ]),
            AppCard(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(children: [
                for (final (i, e) in events.indexed) _EventRow(e, last: i == events.length - 1, ago: e.date.isEmpty ? '' : _ago(e.date)),
              ]),
            ),
          ],

          // contact
          const SizedBox(height: 20),
          const SectionHead('Phone or notes'),
          Row(children: [
            Expanded(child: TextField(controller: notes, maxLength: 60, keyboardType: TextInputType.phone, decoration: const InputDecoration(counterText: '', hintText: 'e.g. 0788 123 456'))),
            const SizedBox(width: 10),
            SizedBox(width: 96, child: AppButton(label: 'Save', onTap: () async { final e = await ref.read(repoProvider).setNotes(v.name, notes.text); if (context.mounted) showToast(context, e ?? 'Saved', good: e == null); })),
          ]),
        ]),
      ),
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress(this.value);
  final double value;
  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: value), duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 700), curve: Curves.easeOutCubic,
      builder: (_, v, _) => ClipRRect(
        borderRadius: BorderRadius.circular(99),
        child: Container(height: 8, color: b.surface2, alignment: Alignment.centerLeft, child: FractionallySizedBox(widthFactor: v.clamp(0.0, 1.0), child: Container(color: b.t))),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action({required this.icon, required this.label, required this.onTap, this.on = false});
  final Widget icon;
  final String label;
  final VoidCallback onTap;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    return Semantics(
      button: true, selected: on, label: label, excludeSemantics: true,
      child: Pressable(
        onTap: onTap, scale: .96,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic, height: 52,
          decoration: BoxDecoration(color: on ? b.accent.withValues(alpha: .16) : b.surface, borderRadius: BorderRadius.circular(18)),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            icon,
            const SizedBox(width: 8),
            Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: b.ink, fontWeight: FontWeight.w800, fontSize: 15.5))),
          ]),
        ),
      ),
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.e, {required this.last, required this.ago});
  final _Event e;
  final bool last;
  final String ago;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    final loan = e.kind == 'o';
    final part = loan && (e.remaining ?? e.amount) < e.amount;
    final due = loan && e.date.isNotEmpty ? dueDateOf(e.date) : null;
    final what = loan ? (e.late ? (part ? 'Part paid · overdue' : 'Overdue') : due == null ? (part ? 'Loan, part paid' : 'Loan') : 'Due ${dayLabel(due)}${part ? ' · part paid' : ''}') : 'Payment';
    return IntrinsicHeight(
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          width: 36,
          child: Column(children: [
            ShapeBadge(e.kind, size: 36),
            if (!last) Expanded(child: Center(child: Container(width: 3, margin: const EdgeInsets.symmetric(vertical: 3), decoration: BoxDecoration(color: b.surface2, borderRadius: BorderRadius.circular(2))))),
          ]),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(bottom: last ? 0 : 14),
            child: Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(e.date.isEmpty ? 'No date' : dayLabel(e.date, year: true), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15.5)),
                Text(ago.isEmpty ? what : '$what · $ago', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: e.late ? overdueInk(context) : b.muted, fontSize: 13.5, fontWeight: e.late ? FontWeight.w700 : FontWeight.w500)),
              ])),
              const SizedBox(width: 8),
              if (loan)
                Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(fmt(e.remaining ?? e.amount), style: num(const TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5))),
                  if (part) Text('of ${fmt(e.amount)}', style: num(TextStyle(color: b.muted, fontSize: 12.5))),
                ])
              else
                Text('+${fmt(e.amount)}', style: num(TextStyle(fontWeight: FontWeight.w800, fontSize: 16.5, color: paidInk(context)))),
            ]),
          ),
        ),
      ]),
    );
  }
}
