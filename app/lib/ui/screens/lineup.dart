// Lineup: everything that takes money on a rhythm. Three groups: things that come round again (Lineup
// items), what I owe (loans, EMIs) and what I'm investing. The header says what is needed by month end
// and what it all costs a month. Rules: docs/MONEY-MODEL.md.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../../data/ids.dart';
import '../../data/ledger.dart';
import '../../data/store.dart';
import '../../schema/entities.g.dart';
import '../../shared/dates.dart';
import '../../shared/lineup.dart';
import '../../shared/money.dart';
import '../../shared/owed.dart';
import '../entry_row.dart';
import '../link.dart';
import '../theme.dart';
import '../widgets.dart';

const lineupKinds = {'auto': 'Charges itself', 'prepaid': 'Prepaid', 'runs_out': 'Runs out', 'bill': 'Bill'};
const _monthsShort = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

LineupMath mathOf(LineupItem i) => LineupMath(
      startedOn: i.startedOn, endsOn: i.endsOn, usualAmount: i.usualAmount, usualDays: i.usualDays, active: i.active, setAside: i.setAside);

String ordinal(int d) {
  if (d >= 11 && d <= 13) return '${d}th';
  return switch (d % 10) { 1 => '${d}st', 2 => '${d}nd', 3 => '${d}rd', _ => '${d}th' };
}

String monthYear(String date) => '${_monthsShort[int.parse(date.substring(5, 7)) - 1]} ${date.substring(0, 4)}';

/// The month an EMI's last instalment falls in.
String emiEnds(Owed o, List<Entry> entries, String today) {
  final paidNow = o.mustAmount > 0 && owedMustLeft(o, entries, today.substring(0, 7)) == 0;
  final n = (o.monthsLeft ?? 0) - (paidNow ? 0 : 1);
  return monthYear(addMonthsTo('${today.substring(0, 7)}-01', n < 0 ? 0 : n));
}

/// Needed by month end and cost per month across Lineup, owed and investments (base currency).
({int needed, int perMonth, int lineup, int must, int plans}) lineupHeader(Store s, String today) {
  final base = s.settings!.baseCurrency;
  final end = monthEndOf(today);
  final month = today.substring(0, 7);
  var lineup = 0, must = 0, plans = 0, perMonth = 0;
  for (final i in s.lineup.where((i) => i.active && i.currency == base)) {
    final m = mathOf(i);
    lineup += m.neededBy(end);
    perMonth += m.costPerMonth;
  }
  for (final o in s.owed.where((o) => o.active && o.currency == base)) {
    must += owedMustLeft(o, s.entries, month);
    if (o.left > 0) perMonth += o.mustAmount < o.left ? o.mustAmount : o.left;
  }
  for (final i in s.investments.where((i) => i.active && i.currency == base)) {
    must += investmentMustLeft(i, s.entries, month);
    if (i.mode == 'fixed') perMonth += i.amount;
  }
  for (final p in s.monthPlans.where((p) => p.month == month)) {
    plans += planLeft(p, s.entries, s.owed, s.investments);
  }
  return (needed: lineup + must + plans, perMonth: perMonth, lineup: lineup, must: must, plans: plans);
}

List<({String label, int days, int amount})> _options(LineupItem i) {
  try {
    final list = jsonDecode(i.options ?? '[]') as List;
    return [for (final o in list) (label: o['label'] as String, days: (o['days'] as num).toInt(), amount: (o['amount'] as num).toInt())];
  } catch (_) {
    return const [];
  }
}

class LineupScreen extends ConsumerWidget {
  const LineupScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    ref.watch(sessionProvider.select((s) => s.hideAmounts));
    final base = store.settings!.baseCurrency;
    final today = localToday();
    final h = lineupHeader(store, today);
    String m(int v) => moneyText(ref, v, base);
    final items = store.lineup;
    final owed = store.owed.where((o) => o.active || o.left > 0).toList();
    final inv = store.investments;
    final canPlan = store.owed.any((o) => o.active && o.left > 0) || inv.any((i) => i.active);
    Widget group(String title, String hint, List<Widget> rows, String empty) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 26),
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: Text(title, style: serifStyle(26, color: c.ink))),
            Text(hint, style: TextStyle(color: c.inkQuiet, fontSize: 12)),
          ]),
          const SizedBox(height: 6),
          const DoubleRule(),
          if (rows.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Text(empty, style: TextStyle(color: c.inkQuiet))),
          ...rows,
        ]);
    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, scrolledUnderElevation: 0),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text('Lineup', style: serifStyle(36, color: c.ink)),
        const SizedBox(height: 8),
        Text.rich(TextSpan(style: serifStyle(24, color: c.ink), children: [
          const TextSpan(text: 'Needed by month end '),
          TextSpan(text: m(h.needed), style: monoStyle(21, color: c.accent)),
          const TextSpan(text: ' · costs you '),
          TextSpan(text: m(h.perMonth), style: monoStyle(21)),
          const TextSpan(text: ' / month.'),
        ])),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, children: [
          PillChip('New', selected: true, fill: c.accent, onTap: () => newLineupThing(context, ref)),
          if (canPlan) PillChip('Plan this month', onTap: () => showPlanMonth(context, ref)),
        ]),
        group('Comes round', 'per month', [for (final i in items) _LineupRow(i)],
            'Subscriptions, prepaid plans like Jio, things that run out like skincare, yearly bills. Each one\'s next cost is spread over the days until it ends.'),
        group('I owe', 'left', [for (final o in owed) _OwedRow(o)], 'Loans and EMIs. Enter what is left; Tabula keeps the monthly part aside.'),
        group('Investing', 'put in', [for (final i in inv) _InvestmentRow(i)], 'SIPs and money you put away when you choose.'),
      ]),
    );
  }
}

// ---- Rows ------------------------------------------------------------------------------------------

class _Row extends StatelessWidget {
  final String title;
  final String meta;
  final String right;
  final String? rightHint;
  final double? progress;
  final String? detail;
  final bool active;
  final VoidCallback onTap;
  const _Row({required this.title, required this.meta, required this.right, this.rightHint, this.progress, this.detail, required this.active, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = context.tc;
    return Opacity(
      opacity: active ? 1 : 0.5,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: const TextStyle(fontSize: 16)),
                  const SizedBox(height: 2),
                  Text(meta.toUpperCase(), style: labelStyle(c).copyWith(letterSpacing: 1.2), maxLines: 2),
                ]),
              ),
              const SizedBox(width: 10),
              Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(right, style: monoStyle(16)),
                if (rightHint != null) Text(rightHint!, style: TextStyle(color: c.inkQuiet, fontSize: 11)),
              ]),
            ]),
            if (progress != null) ...[
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: SizedBox(
                  height: 6,
                  child: Stack(children: [
                    Container(color: c.surface2),
                    FractionallySizedBox(widthFactor: progress!.clamp(0, 1).toDouble(), child: Container(color: c.accent)),
                  ]),
                ),
              ),
            ],
            if (detail != null && detail!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(detail!, style: TextStyle(color: c.inkQuiet, fontSize: 12)),
            ],
          ]),
        ),
      ),
    );
  }
}

class _LineupRow extends ConsumerWidget {
  final LineupItem i;
  const _LineupRow(this.i);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(storeProvider);
    final today = localToday();
    final mm = mathOf(i);
    final left = mm.daysLeft(today);
    final est = i.kind == 'runs_out' ? '~' : '';
    String m(int v) => '$est${moneyText(ref, v, i.currency)}';
    final status = !i.active
        ? 'Paused'
        : left > 0
            ? '${i.kind == 'runs_out' ? 'Runs out' : i.kind == 'auto' ? 'Charges' : 'Ends'} ${shortDate(i.endsOn)} · $left ${left == 1 ? 'day' : 'days'}'
            : left == 0
                ? '${i.kind == 'runs_out' ? 'Runs out' : 'Ends'} today'
                : 'Ended ${shortDate(i.endsOn)}';
    final acc = store.account(i.accountId)?.name;
    final accrued = mm.accruedBy(today);
    return _Row(
      title: i.name,
      meta: [status, ?acc].join(' · '),
      right: m(mm.costPerMonth),
      rightHint: 'a month',
      progress: i.active && i.usualAmount > 0 ? accrued / i.usualAmount : null,
      detail: i.active ? '${m(accrued)} of ${m(i.usualAmount)} used so far${i.note != null && i.note!.isNotEmpty ? ' · ${i.note}' : ''}' : null,
      active: i.active,
      onTap: () => _lineupActions(context, ref, i),
    );
  }
}

class _OwedRow extends ConsumerWidget {
  final Owed o;
  const _OwedRow(this.o);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(storeProvider);
    final today = localToday();
    String m(int v) => moneyText(ref, v, o.currency);
    final paid = paidInMonth(store.entries, 'owed', o.id, today.substring(0, 7));
    final meta = <String>[
      if (!o.active) 'Closed',
      if (o.kind == 'emi') 'EMI ${m(o.mustAmount)}' else if (o.mustAmount > 0) '${m(o.mustAmount)} a month' else 'No fixed payment',
      if (o.kind == 'emi' && o.monthsLeft != null) '${o.monthsLeft} months left · ends ${emiEnds(o, store.entries, today)}',
      if (o.dueDay != null) 'due ${ordinal(o.dueDay!)}',
      ?store.account(o.accountId)?.name,
    ];
    return _Row(
      title: o.name,
      meta: meta.join(' · '),
      right: m(o.left),
      rightHint: o.left == 0 ? 'paid off' : 'left',
      progress: o.active && o.mustAmount > 0 ? paid / o.mustAmount : null,
      detail: !o.active
          ? null
          : o.paidUntil != null && o.paidUntil!.substring(0, 7).compareTo(today.substring(0, 7)) >= 0
              ? 'Paid ahead till ${monthYear(o.paidUntil!)}'
              : (o.mustAmount > 0 || paid > 0)
                  ? '${m(paid)} paid this month${o.mustAmount > 0 ? ' of ${m(o.mustAmount)}' : ''}'
                  : null,
      active: o.active,
      onTap: () => owedActions(context, ref, o),
    );
  }
}

class _InvestmentRow extends ConsumerWidget {
  final Investment i;
  const _InvestmentRow(this.i);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(storeProvider);
    final today = localToday();
    String m(int v) => moneyText(ref, v, i.currency);
    final paid = paidInMonth(store.entries, 'investment', i.id, today.substring(0, 7));
    final meta = <String>[
      if (!i.active) 'Paused',
      if (i.mode == 'fixed') 'Fixed ${m(i.amount)}${i.day != null ? ' on the ${ordinal(i.day!)}' : ''}' else 'When I choose',
      ?store.account(i.accountId)?.name,
    ];
    return _Row(
      title: i.name,
      meta: meta.join(' · '),
      right: m(i.putIn),
      rightHint: 'put in',
      progress: i.active && i.mode == 'fixed' && i.amount > 0 ? paid / i.amount : null,
      detail: [
        if (i.worth != null) 'Worth ${m(i.worth!)}${i.worthOn != null ? ' on ${shortDate(i.worthOn!)}' : ''}',
        if (i.paidUntil != null && i.paidUntil!.substring(0, 7).compareTo(today.substring(0, 7)) >= 0)
          'Paid ahead till ${monthYear(i.paidUntil!)}'
        else if (paid > 0 || i.mode == 'fixed')
          '${m(paid)} this month',
      ].join(' · '),
      active: i.active,
      onTap: () => _investmentActions(context, ref, i),
    );
  }
}

// ---- Actions ---------------------------------------------------------------------------------------

Widget _action(BuildContext ctx, String title, VoidCallback onTap, {String? hint, bool main = false}) {
  final c = ctx.tc;
  return ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(title, style: TextStyle(fontSize: 16, color: main ? c.accent : c.ink, fontWeight: main ? FontWeight.w500 : null)),
    subtitle: hint == null ? null : Text(hint, style: TextStyle(color: c.inkQuiet, fontSize: 12)),
    onTap: () {
      Navigator.pop(ctx);
      onTap();
    },
  );
}

/// Stretch a Lineup item's end date without paying.
Future<void> stretchLineup(Store store, LineupItem i, int days) async {
  await store.write([('lineup_item', {'id': i.id, 'ends_on': addDays(i.endsOn, days)})]);
  Feel.saved();
}

Future<void> _lineupActions(BuildContext context, WidgetRef ref, LineupItem i) async {
  final store = ref.read(storeProvider);
  await showSheet<void>(context, (ctx) {
    final c = ctx.tc;
    return SheetBody(children: [
      Text(i.name, style: serifStyle(28, color: c.ink)),
      Text('${lineupKinds[i.kind]} · ${formatMoney(i.usualAmount, i.currency, minor: MinorMode.never)} every ${i.usualDays} days · ends ${shortDate(i.endsOn)}',
          style: TextStyle(color: c.inkQuiet)),
      const SizedBox(height: 8),
      _action(ctx, i.kind == 'runs_out' ? 'Bought again' : 'Paid / Renew', () => renewLineup(context, ref, i), main: true,
          hint: 'Records the payment and moves the end date. Early renewals add on to the end.'),
      if (i.kind == 'runs_out') _action(ctx, 'Ran out', () => renewLineup(context, ref, i, ranOut: true), hint: 'It finished today: start the next one from today.'),
      const SizedBox(height: 6),
      const Label('It lasts longer'),
      const SizedBox(height: 6),
      Wrap(spacing: 8, children: [
        for (final d in const [7, 15, 30])
          PillChip('+$d days', onTap: () {
            Navigator.pop(ctx);
            stretchLineup(store, i, d);
          }),
      ]),
      const SizedBox(height: 6),
      _action(ctx, 'Change end date', () async {
        final d = await showDatePicker(context: context, initialDate: DateTime.parse(i.endsOn), firstDate: DateTime(2020), lastDate: DateTime(2100));
        if (d != null) {
          await store.write([('lineup_item', {'id': i.id, 'ends_on': ymd(d.year, d.month, d.day)})]);
          Feel.saved();
        }
      }),
      _action(ctx, 'Edit', () => editLineup(context, ref, i)),
      _action(ctx, i.active ? 'Pause' : 'Resume', () => store.write([('lineup_item', {'id': i.id, 'active': !i.active})]),
          hint: i.active ? 'Stops keeping money aside for it.' : null),
      _action(ctx, 'History', () => _history(context, i.name, 'lineup', i.id, match: i.match)),
    ]);
  });
}

Future<void> owedActions(BuildContext context, WidgetRef ref, Owed o) async {
  final store = ref.read(storeProvider);
  await showSheet<void>(context, (ctx) {
    final c = ctx.tc;
    return SheetBody(children: [
      Text(o.name, style: serifStyle(28, color: c.ink)),
      Text('${formatMoney(o.left, o.currency, minor: MinorMode.never)} left', style: TextStyle(color: c.inkQuiet)),
      const SizedBox(height: 8),
      if (o.active)
        _action(ctx, 'Pay', () => payTowards(context, ref, kind: 'owed', id: o.id), main: true,
            hint: o.kind == 'open' ? 'Then say what is left; any rise is interest.' : 'Lowers what is left.'),
      _action(ctx, 'Edit', () => editOwed(context, ref, o)),
      _action(ctx, 'History', () => _history(context, o.name, 'owed', o.id)),
      _action(ctx, o.active ? 'Close' : 'Reopen', () => store.write([('owed', {'id': o.id, 'active': !o.active})]),
          hint: o.active ? 'Paid off or no longer tracked. Payments stay in the ledger.' : null),
    ]);
  });
}

/// Take money out of an investment into an account: an income entry linked to it (not counted as income;
/// it lowers Built), put in −= amount, worth −= amount when kept.
Future<void> takeOut(BuildContext context, WidgetRef ref, Investment i) async {
  final store = ref.read(storeProvider);
  final ctl = TextEditingController();
  var accountId = i.accountId ?? store.settings?.defaultAccountId ?? store.accounts.firstOrNull?.id;
  final go = await showSheet<bool>(context, (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final c = ctx.tc;
        final v = parseAmount(ctl.text, i.currency) ?? 0;
        return SheetBody(children: [
          Text('Take out of ${i.name}', style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 4),
          Text('${formatMoney(i.putIn, i.currency, minor: MinorMode.never)} put in${i.worth != null ? ' · worth ${formatMoney(i.worth!, i.currency, minor: MinorMode.never)}' : ''}',
              style: TextStyle(color: c.inkQuiet)),
          const SizedBox(height: 14),
          AmountField(ctl, 'Amount', autofocus: true, onChanged: (_) => setS(() {})),
          const SizedBox(height: 12),
          const Label('Into'),
          const SizedBox(height: 6),
          AccountChips(value: accountId, onChanged: (a) => setS(() => accountId = a)),
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: v <= 0 || accountId == null ? null : () => Navigator.pop(ctx, true)),
        ]);
      }));
  final v = parseAmount(ctl.text, i.currency) ?? 0;
  if (go != true || v <= 0 || accountId == null || !context.mounted) return;
  final entry = newEntryFields(
    income: true, amount: v, currency: i.currency, baseCurrency: store.settings!.baseCurrency, accountId: accountId!,
    note: 'Taken out of ${i.name}', source: 'keypad',
  )
    ..['for_kind'] = 'investment'
    ..['for_id'] = i.id;
  final extra = await linkEffects(context, store, kind: 'investment', id: i.id, amount: v, date: entry['date'] as String, entry: entry);
  if (extra == null) return;
  await store.write([('entry', entry), ...extra]);
  Feel.saved();
}

/// "What is it worth now?" for an investment.
Future<void> updateWorth(BuildContext context, WidgetRef ref, Investment i) async {
  final v = await askAmount(context, 'What is ${i.name} worth now?', i.currency, initial: i.worth ?? i.putIn);
  if (v == null) return;
  await ref.read(storeProvider).write([('investment', {'id': i.id, 'worth': v, 'worth_on': localToday()})]);
  Feel.saved();
}

Future<void> _investmentActions(BuildContext context, WidgetRef ref, Investment i) async {
  final store = ref.read(storeProvider);
  await showSheet<void>(context, (ctx) {
    final c = ctx.tc;
    return SheetBody(children: [
      Text(i.name, style: serifStyle(28, color: c.ink)),
      Text('${formatMoney(i.putIn, i.currency, minor: MinorMode.never)} put in so far', style: TextStyle(color: c.inkQuiet)),
      const SizedBox(height: 8),
      _action(ctx, 'Put in', () => payTowards(context, ref, kind: 'investment', id: i.id), main: true),
      _action(ctx, 'Take money out', () => takeOut(context, ref, i), hint: 'Into one of your accounts. Lowers what is put in.'),
      _action(ctx, 'Update worth', () => updateWorth(context, ref, i)),
      _action(ctx, 'Edit', () => editInvestment(context, ref, i)),
      _action(ctx, 'History', () => _history(context, i.name, 'investment', i.id)),
      _action(ctx, i.active ? 'Pause' : 'Resume', () => store.write([('investment', {'id': i.id, 'active': !i.active})])),
    ]);
  });
}

void _history(BuildContext context, String name, String kind, String id, {String? match}) {
  Feel.open();
  Navigator.of(context).push(MaterialPageRoute(builder: (_) => _HistoryScreen(name: name, kind: kind, id: id, match: match)));
}

class _HistoryScreen extends ConsumerWidget {
  final String name, kind, id;
  final String? match;
  const _HistoryScreen({required this.name, required this.kind, required this.id, this.match});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final words = (match ?? '').toLowerCase().split(',').map((w) => w.trim()).where((w) => w.isNotEmpty).toList();
    final list = sortedEntries(store.entries.where((e) {
      if (e.forKind == kind && e.forId == id) return true;
      if (words.isEmpty || e.forKind != null || !isSpending(e)) return false;
      final hay = '${e.note} ${e.merchant ?? ''}'.toLowerCase();
      return words.any(hay.contains);
    }));
    final total = list.fold<int>(0, (a, e) => a + e.baseAmount);
    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, scrolledUnderElevation: 0),
      body: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
        Text(name, style: serifStyle(36, color: c.ink)),
        const SizedBox(height: 6),
        Text(list.isEmpty ? 'No payments yet.' : '${list.length} payments · ${moneyText(ref, total, store.settings!.baseCurrency)} in all',
            style: TextStyle(color: c.inkQuiet)),
        const SizedBox(height: 12),
        const DoubleRule(),
        for (final e in list) EntryRow(e, showDate: true),
      ]),
    );
  }
}

// ---- Renew -----------------------------------------------------------------------------------------

/// Paid / Renew. Plan chips (the usual plus `options`), an amount, and EITHER a length in days OR a "valid till"
/// date (no day maths when moving to a long plan). "Pay for more cycles" ×2/×3/×12 stacks on the end date.
/// After a different plan, asks once "Make this my usual plan?" (yes: it becomes the usual and the old one is
/// kept as a choice). Records the payment linked to the item. Returns true when saved.
Future<bool> renewLineup(BuildContext context, WidgetRef ref, LineupItem i, {bool ranOut = false}) async {
  final store = ref.read(storeProvider);
  final today = localToday();
  final choices = [(label: 'Usual', days: i.usualDays, amount: i.usualAmount), ..._options(i).where((o) => o.days != i.usualDays || o.amount != i.usualAmount)];
  var planDays = i.usualDays, planAmount = i.usualAmount, cycles = 1;
  var byDate = false;
  // Plan and cycle chips fill in the amount only until the user types one.
  var typed = false;
  String? validTill;
  final amount = TextEditingController(text: amountInput(i.usualAmount, i.currency));
  final daysCtl = TextEditingController(text: '$planDays');
  var accountId = i.accountId ?? store.settings?.defaultAccountId ?? store.accounts.firstOrNull?.id;
  var date = today;
  String from() => ranOut || i.endsOn.compareTo(date) < 0 ? date : i.endsOn;
  int lengthDays() {
    if (byDate && validTill != null) {
      final d = DateTime.parse(validTill!).difference(DateTime.parse(from())).inDays;
      return d < 1 ? 1 : d;
    }
    return (int.tryParse(daysCtl.text) ?? planDays) * cycles;
  }

  final go = await showSheet<String>(context, (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final c = ctx.tc;
        final v = parseAmount(amount.text, i.currency) ?? 0;
        final ends = addDays(from(), lengthDays());
        void pick(int days, int amt, int n) => setS(() {
              planDays = days;
              planAmount = amt;
              cycles = n;
              byDate = false;
              daysCtl.text = '$days';
              if (!typed) amount.text = amountInput(amt * n, i.currency);
            });
        return SheetBody(children: [
          Text('${ranOut ? 'Ran out:' : i.kind == 'runs_out' ? 'Bought' : 'Renew'} ${i.name}', style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 12),
          if (choices.length > 1) ...[
            const Label('Plan'),
            const SizedBox(height: 6),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final o in choices)
                PillChip('${o.label} · ${formatMoney(o.amount, i.currency, minor: MinorMode.never)} / ${o.days}d',
                    selected: !byDate && planDays == o.days && planAmount == o.amount, fill: c.accent, onTap: () => pick(o.days, o.amount, cycles)),
            ]),
            const SizedBox(height: 12),
          ],
          AmountField(amount, 'Paid', onChanged: (_) => setS(() => typed = true)),
          const SizedBox(height: 10),
          Segmented<bool>(options: const [(false, 'Days'), (true, 'Valid till')], value: byDate, onChanged: (b) => setS(() => byDate = b)),
          const SizedBox(height: 8),
          if (!byDate)
            TextField(
              controller: daysCtl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Days it lasts'),
              onChanged: (_) => setS(() {}),
            )
          else
            Align(
              alignment: Alignment.centerLeft,
              child: PillChip(validTill == null ? 'Pick the date' : 'Valid till ${shortDate(validTill!)}', dashed: validTill == null, onTap: () async {
                final d = await showDatePicker(
                    context: ctx, initialDate: DateTime.parse(addDays(from(), planDays)), firstDate: DateTime.parse(date), lastDate: DateTime(2100));
                if (d != null) setS(() => validTill = ymd(d.year, d.month, d.day));
              }),
            ),
          if (!byDate) ...[
            const SizedBox(height: 10),
            const Label('Pay for more cycles'),
            const SizedBox(height: 6),
            ChipRow([
              for (final n in const [1, 2, 3, 12])
                PillChip(n == 1 ? 'Just one' : '×$n', selected: cycles == n, fill: c.accent, onTap: () => pick(int.tryParse(daysCtl.text) ?? planDays, planAmount, n)),
            ]),
          ],
          const SizedBox(height: 10),
          const Label('Paid from'),
          const SizedBox(height: 6),
          AccountChips(value: accountId, onChanged: (a) => setS(() => accountId = a)),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: PillChip(date == today ? 'Today' : shortDate(date), dashed: date == today, onTap: () async {
              final d = await showDatePicker(context: ctx, initialDate: DateTime.parse(date), firstDate: DateTime(2020), lastDate: DateTime(2100));
              if (d != null) setS(() => date = ymd(d.year, d.month, d.day));
            }),
          ),
          const SizedBox(height: 12),
          Text('Runs until ${shortDate(ends)}${!ranOut && i.endsOn.compareTo(date) > 0 ? ': added on to the current end date, nothing lost.' : '.'}',
              style: TextStyle(color: c.inkQuiet)),
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: accountId == null || v <= 0 || (byDate && validTill == null) ? null : () => Navigator.pop(ctx, 'save')),
          if (ranOut)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'ended'),
              child: Text('Not bought yet: mark it ended today', style: TextStyle(color: c.inkQuiet)),
            ),
        ]);
      }));
  if (go == 'ended') {
    await store.write([('lineup_item', {'id': i.id, 'ends_on': today})]);
    Feel.saved();
    return true;
  }
  if (go != 'save' || !context.mounted || accountId == null) return false;
  final v = parseAmount(amount.text, i.currency) ?? 0;
  if (v <= 0) return false;
  final days = lengthDays();
  // One cycle of what was paid (a 12-cycle payment is 12 of the plan).
  final n = byDate ? 1 : cycles;
  final perAmount = (v / n).round(), perDays = (days / n).round();
  var usual = (amount: i.usualAmount, days: i.usualDays);
  final options = _options(i).toList();
  if (perAmount != i.usualAmount || perDays != i.usualDays) {
    final make = await ask<bool>(context, 'Make this my usual plan?',
        [(false, 'Just this once'), (true, 'Yes, from now on')],
        text: '${formatMoney(perAmount, i.currency, minor: MinorMode.never)} for $perDays days, instead of '
            '${formatMoney(i.usualAmount, i.currency, minor: MinorMode.never)} for ${i.usualDays} days.');
    if (make == null) return false;
    if (make) {
      usual = (amount: perAmount, days: perDays);
      if (!options.any((o) => o.days == i.usualDays && o.amount == i.usualAmount)) {
        options.add((label: 'Before', days: i.usualDays, amount: i.usualAmount));
      }
    }
  }
  if (!context.mounted) return false;
  final entry = linkedEntry(store,
      amount: v, currency: i.currency, accountId: accountId!, date: date, name: i.name, kind: 'lineup', id: i.id, categoryId: i.categoryId)
    ..['note'] = '${i.name} · $days days';
  final extra = await linkEffects(context, store, kind: 'lineup', id: i.id, amount: v, date: date, entry: entry, days: days, ranOut: ranOut, usual: usual);
  if (extra == null) return false;
  await store.write([
    ('entry', entry),
    ...extra,
    if (usual.amount != i.usualAmount || usual.days != i.usualDays)
      ('lineup_item', {
        'id': i.id,
        'options': jsonEncode([for (final o in options) {'label': o.label, 'days': o.days, 'amount': o.amount}]),
      }),
  ]);
  Feel.saved();
  return true;
}

// ---- New / edit ------------------------------------------------------------------------------------

/// "What is it?" → Comes round again | I owe it | I'm investing.
Future<void> newLineupThing(BuildContext context, WidgetRef ref) async {
  final pick = await showSheet<String>(context, (ctx) {
    final c = ctx.tc;
    Widget choice(String key, String title, String hint, IconData icon) => InkWell(
          onTap: () => Navigator.pop(ctx, key),
          child: Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: c.ruleStrong)),
            child: Row(children: [
              Icon(icon, color: c.accent),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: serifStyle(22, color: c.ink)),
                  Text(hint, style: TextStyle(color: c.inkQuiet, fontSize: 13)),
                ]),
              ),
            ]),
          ),
        );
    return SheetBody(children: [
      Text('What is it?', style: serifStyle(28, color: c.ink)),
      const SizedBox(height: 14),
      choice('lineup', 'Comes round again', 'Netflix, Jio, skincare, a yearly fee', Icons.autorenew),
      choice('owed', 'I owe it', 'A loan, an EMI, a card instalment', Icons.account_balance_outlined),
      choice('investment', 'I\'m investing', 'A SIP, or money I put away when I choose', Icons.trending_up),
    ]);
  });
  if (pick == null || !context.mounted) return;
  switch (pick) {
    case 'lineup':
      await editLineup(context, ref, null);
    case 'owed':
      await editOwed(context, ref, null);
    case 'investment':
      await editInvestment(context, ref, null);
  }
}

Widget _remindChips(BuildContext ctx, int value, ValueChanged<int> on) {
  final c = ctx.tc;
  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    const Label('Remind me'),
    const SizedBox(height: 6),
    ChipRow([
      for (final d in const [0, 1, 3, 7]) PillChip(d == 0 ? 'On the day' : '$d ${d == 1 ? 'day' : 'days'} before', selected: value == d, fill: c.accent, onTap: () => on(d)),
    ]),
  ]);
}

Future<void> editLineup(BuildContext context, WidgetRef ref, LineupItem? i) async {
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final today = localToday();
  final name = TextEditingController(text: i?.name);
  final amount = TextEditingController(text: i == null ? '' : amountInput(i.usualAmount, i.currency));
  final note = TextEditingController(text: i?.note);
  final days = TextEditingController(text: '${i?.usualDays ?? 30}');
  final match = TextEditingController(text: i?.match);
  var kind = i?.kind ?? 'prepaid';
  var endsOn = i?.endsOn ?? addDays(today, 30);
  var startedOn = i?.startedOn ?? today;
  var accountId = i?.accountId;
  var remind = i?.remindDays ?? 3;
  await showSheet<void>(context, (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final c = ctx.tc;
        Future<String?> pick(String d) async {
          final r = await showDatePicker(context: ctx, initialDate: DateTime.parse(d), firstDate: DateTime(2020), lastDate: DateTime(2100));
          return r == null ? null : ymd(r.year, r.month, r.day);
        }

        return SheetBody(children: [
          Text(i == null ? 'Comes round again' : i.name, style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: InputDecoration(labelText: 'Name', hintText: kind == 'runs_out' ? 'Sunscreen' : 'Jio prepaid')),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in lineupKinds.entries) PillChip(e.value, selected: kind == e.key, fill: c.accent, onTap: () => setS(() => kind = e.key)),
          ]),
          const SizedBox(height: 4),
          Text(switch (kind) {
            'auto' => 'Takes the money itself (Netflix, a card fee). Recorded for you when the date passes.',
            'prepaid' => 'You renew it when it ends (Jio, a VPS).',
            'runs_out' => 'Lasts about this long, then you buy again. Amounts show as estimates.',
            _ => 'A bill that comes every so often (insurance, a yearly fee).',
          }, style: TextStyle(color: c.inkQuiet, fontSize: 12)),
          const SizedBox(height: 12),
          AmountField(amount, kind == 'runs_out' ? 'Costs about' : 'Costs'),
          const SizedBox(height: 8),
          TextField(controller: note, decoration: const InputDecoration(labelText: 'Note (optional)', hintText: '₹400 + ₹17 GST/DCC')),
          const SizedBox(height: 12),
          const Label('Every'),
          const SizedBox(height: 6),
          Row(children: [
            Expanded(
              child: ChipRow([
                for (final d in const [30, 84, 90, 365])
                  PillChip(d == 365 ? 'Year' : '$d days', selected: days.text == '$d', fill: c.accent, onTap: () => setS(() => days.text = '$d')),
              ]),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 84,
              child: TextField(controller: days, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Days'), onChanged: (_) => setS(() {})),
            ),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            PillChip('${kind == 'runs_out' ? 'Runs out' : 'Ends'} ${shortDate(endsOn)}', onTap: () async {
              final d = await pick(endsOn);
              if (d != null) setS(() => endsOn = d);
            }),
            PillChip('Started ${shortDate(startedOn)}', dashed: true, onTap: () async {
              final d = await pick(startedOn);
              if (d != null) setS(() => startedOn = d);
            }),
          ]),
          const SizedBox(height: 12),
          Label(kind == 'auto' ? 'Charged to' : 'Paid from'),
          const SizedBox(height: 6),
          AccountChips(value: accountId, allowNone: true, onChanged: (v) => setS(() => accountId = v)),
          const SizedBox(height: 8),
          TextField(controller: match, decoration: const InputDecoration(labelText: 'Words in its payments', hintText: 'jio, ovh')),
          const SizedBox(height: 12),
          if (kind != 'auto') _remindChips(ctx, remind, (d) => setS(() => remind = d)),
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: () async {
            if (name.text.trim().isEmpty) return;
            final n = name.text.trim();
            final len = int.tryParse(days.text) ?? 30;
            await store.write([
              ('lineup_item', {
                'id': i?.id ?? newId(), 'name': n, 'kind': kind, 'ends_on': endsOn,
                'started_on': startedOn.compareTo(endsOn) >= 0 ? addDays(endsOn, -len) : startedOn,
                'usual_amount': parseAmount(amount.text, i?.currency ?? base) ?? 0, 'usual_days': len,
                'currency': i?.currency ?? base, 'options': i?.options,
                'match': match.text.trim().isEmpty ? n.toLowerCase() : match.text.trim().toLowerCase(),
                'account_id': accountId, 'category_id': i?.categoryId, 'remind_days': remind,
                'set_aside': i?.setAside ?? 0, 'active': i?.active ?? true, 'note': note.text.trim().isEmpty ? null : note.text.trim(),
              }),
            ]);
            Feel.saved();
            if (ctx.mounted) Navigator.pop(ctx);
          }),
          if (i != null)
            TextButton(
                onPressed: () async {
                  await store.remove('lineup_item', i.id);
                  Feel.removed();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: Text('Delete', style: TextStyle(color: c.inkQuiet))),
        ]);
      }));
}

Future<void> editOwed(BuildContext context, WidgetRef ref, Owed? o) async {
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final cur = o?.currency ?? base;
  final today = localToday();
  final name = TextEditingController(text: o?.name);
  var kind = o?.kind ?? 'emi';
  final monthly = TextEditingController(text: o == null ? '' : amountInput(o.mustAmount, cur));
  final months = TextEditingController(text: o?.monthsLeft == null ? '' : '${o!.monthsLeft}');
  final left = TextEditingController(text: o == null ? '' : amountInput(o.left, cur));
  final must = TextEditingController(text: o == null ? '' : amountInput(o.mustAmount, cur));
  final usual = TextEditingController(text: o?.usualAmount == null ? '' : amountInput(o!.usualAmount!, cur));
  final due = TextEditingController(text: o?.dueDay == null ? '' : '${o!.dueDay}');
  var accountId = o?.accountId;
  var remind = o?.remindDays ?? 3;
  await showSheet<void>(context, (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final c = ctx.tc;
        final mv = parseAmount(monthly.text, cur) ?? 0;
        final n = int.tryParse(months.text) ?? 0;
        final emiSummary = mv > 0 && n > 0
            ? '${formatMoney(emiLeft(mv, n), cur, minor: MinorMode.never)} left, ends ${monthYear(addMonthsTo('${today.substring(0, 7)}-01', n - 1))}'
            : 'Monthly amount × months left.';
        return SheetBody(children: [
          Text(o == null ? 'I owe it' : o.name, style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', hintText: 'Education loan, speaker EMI')),
          const SizedBox(height: 12),
          Segmented<String>(options: const [('emi', 'EMI'), ('open', 'No fixed end')], value: kind, onChanged: (v) => setS(() => kind = v)),
          const SizedBox(height: 12),
          if (kind == 'emi') ...[
            Row(children: [
              Expanded(child: AmountField(monthly, 'Monthly', onChanged: (_) => setS(() {}))),
              const SizedBox(width: 10),
              SizedBox(
                width: 120,
                child: TextField(controller: months, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Months left'), onChanged: (_) => setS(() {})),
              ),
            ]),
            const SizedBox(height: 6),
            Text(emiSummary, style: TextStyle(color: c.inkQuiet)),
          ] else ...[
            AmountField(left, 'Amount left now'),
            const SizedBox(height: 8),
            AmountField(must, 'Must pay each month (0 is fine)'),
          ],
          const SizedBox(height: 8),
          AmountField(usual, 'Usually I pay (optional)'),
          const SizedBox(height: 8),
          TextField(controller: due, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Due on day', hintText: '1–31')),
          const SizedBox(height: 12),
          const Label('Paid from'),
          const SizedBox(height: 6),
          AccountChips(value: accountId, allowNone: true, onChanged: (v) => setS(() => accountId = v)),
          const SizedBox(height: 12),
          _remindChips(ctx, remind, (d) => setS(() => remind = d)),
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: () async {
            if (name.text.trim().isEmpty) return;
            final isEmi = kind == 'emi';
            final mustAmount = isEmi ? mv : (parseAmount(must.text, cur) ?? 0);
            final leftValue = isEmi ? emiLeft(mv, n) : (parseAmount(left.text, cur) ?? 0);
            final d = int.tryParse(due.text);
            await store.write([
              ('owed', {
                'id': o?.id ?? newId(), 'name': name.text.trim(), 'kind': kind, 'left': leftValue, 'must_amount': mustAmount,
                'due_day': d == null || d < 1 || d > 31 ? null : d, 'months_left': isEmi ? n : null,
                'usual_amount': parseAmount(usual.text, cur), 'currency': cur, 'account_id': accountId,
                'remind_days': remind, 'active': o?.active ?? true, 'note': o?.note,
              }),
            ]);
            Feel.saved();
            if (ctx.mounted) Navigator.pop(ctx);
          }),
          if (o != null)
            TextButton(
                onPressed: () async {
                  await store.remove('owed', o.id);
                  Feel.removed();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: Text('Delete', style: TextStyle(color: c.inkQuiet))),
        ]);
      }));
}

Future<void> editInvestment(BuildContext context, WidgetRef ref, Investment? i) async {
  final store = ref.read(storeProvider);
  final cur = i?.currency ?? store.settings!.baseCurrency;
  final name = TextEditingController(text: i?.name);
  var mode = i?.mode ?? 'fixed';
  final amount = TextEditingController(text: i == null ? '' : amountInput(i.amount, cur));
  final day = TextEditingController(text: i?.day == null ? '' : '${i!.day}');
  final putIn = TextEditingController(text: i == null ? '' : amountInput(i.putIn, cur));
  final worth = TextEditingController(text: i?.worth == null ? '' : amountInput(i!.worth!, cur));
  var accountId = i?.accountId;
  var remind = i?.remindDays ?? 1;
  await showSheet<void>(context, (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final c = ctx.tc;
        return SheetBody(children: [
          Text(i == null ? 'I\'m investing' : i.name, style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Name', hintText: 'Flexi cap fund')),
          const SizedBox(height: 12),
          Segmented<String>(options: const [('fixed', 'Fixed every month'), ('choice', 'When I choose')], value: mode, onChanged: (v) => setS(() => mode = v)),
          const SizedBox(height: 4),
          Text(mode == 'fixed' ? 'Kept aside each month like a bill.' : 'Only kept aside when you plan it for the month.',
              style: TextStyle(color: c.inkQuiet, fontSize: 12)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: AmountField(amount, mode == 'fixed' ? 'Each month' : 'Usual amount')),
            if (mode == 'fixed') ...[
              const SizedBox(width: 10),
              SizedBox(width: 110, child: TextField(controller: day, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'On day'))),
            ],
          ]),
          const SizedBox(height: 12),
          const Label('From'),
          const SizedBox(height: 6),
          AccountChips(value: accountId, allowNone: true, onChanged: (v) => setS(() => accountId = v)),
          const SizedBox(height: 8),
          AmountField(putIn, 'Put in so far'),
          const SizedBox(height: 8),
          AmountField(worth, 'Worth now (optional)'),
          if (mode == 'fixed') ...[
            const SizedBox(height: 12),
            _remindChips(ctx, remind, (d) => setS(() => remind = d)),
          ],
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: () async {
            if (name.text.trim().isEmpty) return;
            final d = int.tryParse(day.text);
            final w = parseAmount(worth.text, cur);
            await store.write([
              ('investment', {
                'id': i?.id ?? newId(), 'name': name.text.trim(), 'mode': mode, 'amount': parseAmount(amount.text, cur) ?? 0,
                'day': mode == 'fixed' && d != null && d >= 1 && d <= 31 ? d : null, 'currency': cur, 'account_id': accountId,
                'put_in': parseAmount(putIn.text, cur) ?? 0, 'worth': w,
                'worth_on': w == null ? null : (w == i?.worth ? i?.worthOn : localToday()),
                'remind_days': remind, 'active': i?.active ?? true, 'note': i?.note,
              }),
            ]);
            Feel.saved();
            if (ctx.mounted) Navigator.pop(ctx);
          }),
          if (i != null)
            TextButton(
                onPressed: () async {
                  await store.remove('investment', i.id);
                  Feel.removed();
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: Text('Delete', style: TextStyle(color: c.inkQuiet))),
        ]);
      }));
}

// ---- Plan this month -------------------------------------------------------------------------------

/// True when the month has no plans yet but there is something to plan for.
bool shouldSuggestPlan(Store s, String today) {
  final month = today.substring(0, 7);
  if (s.monthPlans.any((p) => p.month == month)) return false;
  return s.owed.any((o) => o.active && o.left > 0) || s.investments.any((i) => i.active);
}

/// "This month: education loan extra ₹52,000, mutual fund ₹5,000." Writes month_plan records.
Future<void> showPlanMonth(BuildContext context, WidgetRef ref) async {
  final store = ref.read(storeProvider);
  final today = localToday();
  final month = today.substring(0, 7);
  final last = addMonthsTo('$month-01', -1).substring(0, 7);
  String m(int v, String cur) => formatMoney(v, cur, minor: MinorMode.never);
  final targets = <({String kind, String id, String name, String currency, String hint})>[
    for (final o in store.owed.where((o) => o.active && o.left > 0))
      (kind: 'owed', id: o.id, name: o.name, currency: o.currency, hint: o.mustAmount > 0 ? 'Extra on top of the ${m(o.mustAmount, o.currency)} due' : 'Towards ${m(o.left, o.currency)} left'),
    for (final i in store.investments.where((i) => i.active))
      (kind: 'investment', id: i.id, name: i.name, currency: i.currency, hint: i.mode == 'fixed' ? 'Extra on top of the ${m(i.amount, i.currency)} each month' : 'When I choose'),
  ];
  MonthPlan? planFor(String mo, String kind, String id) =>
      store.monthPlans.where((p) => p.month == mo && p.targetKind == kind && p.targetId == id).firstOrNull;
  int prefill(String kind, String id) {
    final now = planFor(month, kind, id);
    if (now != null) return now.amount;
    final before = planFor(last, kind, id);
    if (before != null) return before.amount;
    if (kind == 'owed') {
      final o = store.owedItem(id)!;
      final extra = (o.usualAmount ?? 0) - o.mustAmount;
      return extra > 0 ? extra : 0;
    }
    final i = store.investment(id)!;
    return i.mode == 'choice' ? i.amount : 0;
  }

  final ctls = {for (final t in targets) '${t.kind}:${t.id}': TextEditingController(text: amountInput(prefill(t.kind, t.id), t.currency))};
  final result = await showSheet<String>(context, (ctx) {
    final c = ctx.tc;
    return SheetBody(children: [
      Text('Plan this month', style: serifStyle(28, color: c.ink)),
      const SizedBox(height: 4),
      Text('What you mean to put towards these, beyond what is due. It is kept out of Free to spend until paid.',
          style: TextStyle(color: c.inkQuiet)),
      const SizedBox(height: 12),
      if (targets.isEmpty) Text('Add a loan or an investment first.', style: TextStyle(color: c.inkQuiet)),
      for (final t in targets)
        Builder(builder: (_) {
          final p = planFor(month, t.kind, t.id);
          final paid = p == null ? 0 : planPaid(p, store.entries, store.owed, store.investments);
          return Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(t.name, style: const TextStyle(fontSize: 16))),
                if (p != null && p.closed) Text('done', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
              ]),
              Text(t.hint, style: TextStyle(color: c.inkQuiet, fontSize: 12)),
              const SizedBox(height: 6),
              AmountField(ctls['${t.kind}:${t.id}']!, 'This month'),
              if (p != null && p.amount > 0) ...[
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: (paid / p.amount).clamp(0, 1).toDouble(),
                  minHeight: 6,
                  color: c.accent,
                  backgroundColor: c.surface2,
                  borderRadius: BorderRadius.circular(99),
                ),
                const SizedBox(height: 2),
                Text('${m(paid, t.currency)} of ${m(p.amount, t.currency)} done', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
              ],
            ]),
          );
        }),
      const SizedBox(height: 8),
      PrimaryButton('Save plan', onPressed: targets.isEmpty ? null : () => Navigator.pop(ctx, 'save')),
      if (store.monthPlans.any((p) => p.month == month && !p.closed))
        TextButton(onPressed: () => Navigator.pop(ctx, 'done'), child: const Text('Done for this month')),
    ]);
  });
  if (result == 'done') {
    await store.write([
      for (final p in store.monthPlans.where((p) => p.month == month && !p.closed)) ('month_plan', {'id': p.id, 'closed': true}),
    ]);
    Feel.saved();
    return;
  }
  if (result != 'save') return;
  final writes = <(String, Map<String, dynamic>)>[];
  for (final t in targets) {
    final v = parseAmount(ctls['${t.kind}:${t.id}']!.text, t.currency) ?? 0;
    final p = planFor(month, t.kind, t.id);
    if (v <= 0) {
      if (p != null) writes.add(('month_plan', {'id': p.id, 'deleted': true}));
      continue;
    }
    writes.add(('month_plan', {
      'id': p?.id ?? newId(), 'month': month, 'target_kind': t.kind, 'target_id': t.id, 'amount': v, 'closed': p?.closed ?? false,
    }));
  }
  if (writes.isEmpty) return;
  await store.write(writes);
  Feel.saved();
}
