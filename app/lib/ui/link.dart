// Linking a payment to what it was for (a Lineup item, something owed, an investment, a goal or a planned
// item) and the side effects that follow. Same rules as docs/MONEY-MODEL.md; used by the add sheet, the
// entry sheet, To confirm, the Lineup screen and the daily review. Editing, re-linking or deleting a linked
// entry undoes its old effect first, so items never drift from their payments.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app.dart';
import '../data/feel.dart';
import '../data/ledger.dart';
import '../data/store.dart';
import '../schema/entities.g.dart';
import '../shared/dates.dart';
import '../shared/lineup.dart';
import '../shared/money.dart';
import '../shared/owed.dart';
import 'entry_row.dart' show shortDate;
import 'theme.dart';
import 'widgets.dart';

const linkKindNames = {'lineup': 'Lineup', 'owed': 'I owe', 'investment': 'Investing', 'goal': 'Goal', 'planned': 'Planned'};

typedef Writes = List<(String, Map<String, dynamic>)>;

/// "Jio" for a linked entry, or null.
String? linkName(Store s, String? kind, String? id) {
  if (kind == null || id == null) return null;
  return switch (kind) {
    'lineup' => s.lineupItem(id)?.name,
    'owed' => s.owedItem(id)?.name,
    'investment' => s.investment(id)?.name,
    'goal' => s.goal(id)?.name,
    'planned' => s.plannedItem(id)?.name,
    'source' => s.source(id)?.name,
    _ => null,
  };
}

/// The link picked in [pickLink]. `kind` null = no link.
typedef Link = ({String? kind, String? id});

/// "Link to…": Lineup / Owed / Investment / Goal / Planned, and for money in the expected income it is
/// (kind `source`: callers set the entry's `source_id`, not `for_kind`). Null when dismissed.
Future<Link?> pickLink(BuildContext context, WidgetRef ref, {String? kind, String? id, bool income = false}) {
  final store = ref.read(storeProvider);
  return showSheet<Link>(context, (ctx) {
    final c = ctx.tc;
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 4), child: Label(t));
    Widget tile(String k, String i, String name, String meta) => ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(name),
          subtitle: Text(meta, style: TextStyle(color: c.inkQuiet, fontSize: 12)),
          trailing: k == kind && i == id ? Icon(Icons.check, color: c.accent) : null,
          onTap: () => Navigator.pop(ctx, (kind: k, id: i)),
        );
    String m(int v, String cur) => formatMoney(v, cur, minor: MinorMode.never);
    final base = store.settings?.baseCurrency ?? 'INR';
    final lineup = store.lineup.where((i) => i.active).toList();
    final owed = store.owed.where((o) => o.active).toList();
    final inv = store.investments.where((i) => i.active).toList();
    final goals = store.goals;
    final planned = store.planned.where((p) => p.direction == (income ? 'income' : 'expense')).toList();
    final sources = income ? store.sources.where((x) => x.direction == 'income' && !x.archived).toList() : <Source>[];
    return SheetBody(children: [
      Text('What was it for?', style: serifStyle(28, color: c.ink)),
      const SizedBox(height: 4),
      Text('Linking keeps Free to spend right: a renewal moves its end date, a loan payment lowers what is left.',
          style: TextStyle(color: c.inkQuiet, fontSize: 13)),
      if (kind != null)
        ListTile(contentPadding: EdgeInsets.zero, title: const Text('No link'), onTap: () => Navigator.pop(ctx, (kind: null, id: null))),
      if (sources.isNotEmpty) ...[
        head('Expected income'),
        for (final x in sources)
          tile('source', x.id, x.name, x.expected == null ? 'Income' : 'Usually ${m(x.expected!, base)}${x.day == null ? '' : ' · around the ${x.day}'}'),
      ],
      if (!income && lineup.isNotEmpty) ...[
        head('Comes round · Lineup'),
        for (final i in lineup) tile('lineup', i.id, i.name, 'Usually ${m(i.usualAmount, i.currency)} · ends ${shortDate(i.endsOn)}'),
      ],
      if (!income && owed.isNotEmpty) ...[
        head('I owe'),
        for (final o in owed) tile('owed', o.id, o.name, '${m(o.left, o.currency)} left${o.mustAmount > 0 ? ' · ${m(o.mustAmount, o.currency)} a month' : ''}'),
      ],
      if (inv.isNotEmpty) ...[
        head(income ? 'Taken out of an investment' : 'Investing'),
        for (final i in inv) tile('investment', i.id, i.name, '${m(i.putIn, i.currency)} put in so far'),
      ],
      if (!income && goals.isNotEmpty) ...[
        head('Paid from a goal'),
        for (final g in goals) tile('goal', g.id, g.name, '${m(g.saved, g.currency)} saved'),
      ],
      if (planned.isNotEmpty) ...[
        head('Planned'),
        for (final p in planned) tile('planned', p.id, p.name, '${m(p.amount, p.currency)} · ${shortDate(p.date)}'),
      ],
      if (sources.isEmpty && inv.isEmpty && planned.isEmpty && (income || (lineup.isEmpty && owed.isEmpty && goals.isEmpty)))
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: Text(
              income
                  ? 'Nothing to link yet. Add expected income (like Salary) in Coming up, or investments in the Lineup.'
                  : 'Nothing to link yet. Add things that come round, loans and investments in the Lineup.',
              style: TextStyle(color: c.inkQuiet)),
        ),
    ]);
  });
}

// ---- Covering months (EMIs, SIPs) ------------------------------------------------------------------

/// First month ("YYYY-MM") a payment on `date` covers: after `paidUntil` when already ahead, the next month
/// when this month's instalment is already paid, else this month.
String coverStart(String? paidUntil, String date, bool monthDone) {
  final month = date.substring(0, 7);
  if (paidUntil != null && paidUntil.substring(0, 7).compareTo(month) >= 0) return addMonthsTo('${paidUntil.substring(0, 7)}-01', 1).substring(0, 7);
  return monthDone ? addMonthsTo('$month-01', 1).substring(0, 7) : month;
}

/// Last day of the `n`th month from `start` ("YYYY-MM"), counting `start` as the first.
String coverEnd(String start, int n) => monthEndOf(addMonthsTo('$start-01', n - 1));

int _paidExcept(Store s, String kind, String id, String month, String? exceptEntry) {
  var sum = 0;
  for (final e in s.entries) {
    if (e.id == exceptEntry || e.forKind != kind || e.forId != id || !e.date.startsWith(month) || e.kind == 'income' || e.kind == 'refund') continue;
    sum += e.baseAmount;
  }
  return sum;
}

Future<int?> _askCovers(BuildContext context, String what, int max) => ask<int>(
      context,
      'How many $what does this cover?',
      [for (final n in {1, 2, 3, 6, 12, max}.where((n) => n <= max && n <= 24).toList()..sort()) (n, '$n')],
    );

// ---- Applying and undoing --------------------------------------------------------------------------

/// The linked item's side of a payment of `amount` on `date`. May ask a question (new Lineup price, how many
/// EMIs it covers, what is left on an open loan); sets `entry['interest']` for open loans. Returns the extra
/// writes, or null if cancelled.
///
/// Lineup: renewed from `date` (stacks on the end date unless `ranOut`), `days` = new length; `usual` given =
/// no price question. Owed: left −= paid; EMIs covered lower months left and move `paid_until`; open loans
/// ask what is left (any rise is interest). Investment: put in += amount (fixed ones cover months too).
/// Goal: the money came out of the goal, so its earmark drops.
Future<Writes?> linkEffects(
  BuildContext context,
  Store store, {
  required String kind,
  required String id,
  required int amount,
  required String date,
  required Map<String, dynamic> entry,
  int? days,
  bool ranOut = false,
  ({int amount, int days})? usual,
  int? covers,
  String? exceptEntry,
}) async {
  String m(int v, String cur) => formatMoney(v, cur, minor: MinorMode.never);
  final month = date.substring(0, 7);
  switch (kind) {
    case 'lineup':
      final i = store.lineupItem(id);
      if (i == null) return [];
      var u = usual ?? (amount: i.usualAmount, days: i.usualDays);
      if (usual == null && amount > 0 && amount != i.usualAmount) {
        final now = await ask<bool>(context, 'Paid ${m(amount, i.currency)}, usually ${m(i.usualAmount, i.currency)}', const [
          (false, 'Just this once'),
          (true, 'New price from now on'),
        ]);
        if (now == null) return null;
        if (now) u = (amount: amount, days: i.usualDays);
      }
      final f = renewedFields(ranOut ? date : i.endsOn, date, days ?? i.usualDays, u.amount);
      return [
        ('lineup_item', {'id': i.id, ...f, 'usual_amount': u.amount, 'usual_days': u.days, 'active': true}),
      ];
    case 'owed':
      final o = store.owedItem(id);
      if (o == null) return [];
      var n = covers ?? 0;
      if (covers == null && o.mustAmount > 0) {
        final most = amount ~/ o.mustAmount;
        if (most >= 2) {
          if (!context.mounted) return null;
          final picked = await _askCovers(context, 'EMIs', most);
          if (picked == null) return null;
          n = picked;
        } else {
          n = most;
        }
      }
      int? leftNow;
      if (o.kind == 'open') {
        final plain = o.left - amount < 0 ? 0 : o.left - amount;
        if (!context.mounted) return null;
        leftNow = await askAmount(context, 'How much is left now?', o.currency,
            initial: plain, text: 'From the lender\'s app or statement. Anything above ${m(plain, o.currency)} is interest they added.');
        if (leftNow == null) return null;
      }
      final a = afterPayment(o, amount, leftNow);
      if (a.interest > 0) entry['interest'] = a.interest;
      entry['covers'] = n > 0 ? n : null;
      final done = o.mustAmount > 0 && _paidExcept(store, 'owed', o.id, month, exceptEntry) >= o.mustAmount;
      return [
        ('owed', {
          'id': o.id,
          'left': a.left,
          'months_left': o.monthsLeft == null ? null : (o.monthsLeft! - n < 0 ? 0 : o.monthsLeft! - n),
          if (n > 0) 'paid_until': coverEnd(coverStart(o.paidUntil, date, done), n),
        }),
      ];
    case 'investment':
      final i = store.investment(id);
      if (i == null) return [];
      if (entry['kind'] == 'income') {
        // Taken out: less put in (not below 0), and less worth when a worth is kept.
        return [
          ('investment', {
            'id': i.id,
            'put_in': i.putIn - amount < 0 ? 0 : i.putIn - amount,
            if (i.worth != null) 'worth': i.worth! - amount < 0 ? 0 : i.worth! - amount,
            if (i.worth != null) 'worth_on': localToday(),
          }),
        ];
      }
      var n = covers ?? 0;
      if (covers == null && i.mode == 'fixed' && i.amount > 0) {
        final most = amount ~/ i.amount;
        if (most >= 2) {
          if (!context.mounted) return null;
          final picked = await _askCovers(context, 'months', most);
          if (picked == null) return null;
          n = picked;
        } else {
          n = most;
        }
      }
      entry['covers'] = n > 0 ? n : null;
      final done = i.mode == 'fixed' && i.amount > 0 && _paidExcept(store, 'investment', i.id, month, exceptEntry) >= i.amount;
      return [
        ('investment', {
          'id': i.id,
          'put_in': i.putIn + amount,
          if (n > 0 && i.mode == 'fixed') 'paid_until': coverEnd(coverStart(i.paidUntil, date, done), n),
        }),
      ];
    case 'goal':
      final g = store.goal(id);
      if (g == null) return [];
      return [
        ('goal', {'id': g.id, 'saved': g.saved - amount < 0 ? 0 : g.saved - amount}),
      ];
    default:
      return [];
  }
}

/// paid_until after taking back a payment that covered `n` instalments: N − 1 months earlier, cleared when
/// that lands before the payment's own month.
String? _untilBack(String? until, int n, String date) {
  if (until == null || n <= 1) return until;
  final back = coverEnd(until.substring(0, 7), 2 - n);
  return back.substring(0, 7).compareTo(date.substring(0, 7)) < 0 ? null : back;
}

int _amountOf(Entry e) => e.baseAmount > 0 ? e.baseAmount : e.amount;

/// Writes that take back what a linked entry did to its item. Lineup renewals roll back one cycle only
/// while the item still starts on the entry's date (nothing renewed since).
Writes undoEffects(Store store, Entry e) {
  final id = e.forId;
  if (id == null) return [];
  final amount = _amountOf(e);
  switch (e.forKind) {
    case 'lineup':
      final i = store.lineupItem(id);
      if (i == null || i.startedOn != e.date) return [];
      return [
        ('lineup_item', {'id': i.id, 'ends_on': i.startedOn, 'started_on': addDays(i.startedOn, -(i.usualDays < 1 ? 1 : i.usualDays))}),
      ];
    case 'owed':
      final o = store.owedItem(id);
      if (o == null) return [];
      final n = e.covers ?? (o.mustAmount > 0 && amount >= o.mustAmount ? 1 : 0);
      final until = _untilBack(o.paidUntil, n, e.date);
      return [
        ('owed', {
          'id': o.id,
          'left': o.left + amount - (e.interest ?? 0),
          'months_left': o.monthsLeft == null || o.kind != 'emi' ? o.monthsLeft : o.monthsLeft! + n,
          'paid_until': until,
        }),
      ];
    case 'investment':
      final i = store.investment(id);
      if (i == null) return [];
      if (e.kind == 'income') {
        return [
          ('investment', {'id': i.id, 'put_in': i.putIn + amount, if (i.worth != null) 'worth': i.worth! + amount}),
        ];
      }
      final n = e.covers ?? (i.mode == 'fixed' && i.amount > 0 && amount >= i.amount ? 1 : 0);
      final until = _untilBack(i.paidUntil, n, e.date);
      return [
        ('investment', {'id': i.id, 'put_in': i.putIn - amount < 0 ? 0 : i.putIn - amount, 'paid_until': until}),
      ];
    case 'goal':
      final g = store.goal(id);
      if (g == null) return [];
      return [
        ('goal', {'id': g.id, 'saved': g.saved + amount}),
      ];
    default:
      return [];
  }
}

/// Exact copies of the items an entry's link touches, for Undo.
Writes _snapshot(Store store, Iterable<(String?, String?)> links) {
  const entities = {'lineup': 'lineup_item', 'owed': 'owed', 'investment': 'investment', 'goal': 'goal'};
  final out = <(String, Map<String, dynamic>)>[];
  for (final (kind, id) in links) {
    final entity = entities[kind];
    final raw = entity == null ? null : store.raw(entity, id);
    if (raw != null) out.add((entity!, raw));
  }
  return out;
}

/// Saving an entry (new or edited) with its link. Undoes the old effect when the link or amount changed, then
/// applies the new one. Returns writes for the linked items plus `restore` (the items as they were, for Undo),
/// or null when cancelled (nothing is changed then).
Future<({Writes writes, Writes restore})?> relink(BuildContext context, Store store, {Entry? before, required Map<String, dynamic> after}) async {
  final kind = after['for_kind'] as String?, id = after['for_kind'] == null ? null : after['for_id'] as String?;
  final amount = (after['base_amount'] as int?) ?? 0;
  final newAmount = amount > 0 ? amount : (after['amount'] as int? ?? 0);
  final sameLink = before != null && before.forKind == kind && before.forId == id;
  final sameAmount = before != null && _amountOf(before) == newAmount;
  if (sameLink && sameAmount) {
    // Only the date moved on a renewal: the window starts on the new date.
    final newDate = after['date'] as String?;
    final i = kind == 'lineup' ? store.lineupItem(id) : null;
    if (i != null && newDate != null && newDate != before.date && i.startedOn == before.date) {
      return (writes: <(String, Map<String, dynamic>)>[('lineup_item', {'id': i.id, 'started_on': newDate})], restore: _snapshot(store, [(kind, id)]));
    }
    return (writes: <(String, Map<String, dynamic>)>[], restore: <(String, Map<String, dynamic>)>[]);
  }
  final restore = _snapshot(store, [(before?.forKind, before?.forId), (kind, id)]);
  // A Lineup renewal that can't be rolled back (renewed again since) is left alone when only the amount changed.
  final lineupStuck = sameLink && kind == 'lineup' && store.lineupItem(id)?.startedOn != before.date;
  if (lineupStuck) return (writes: <(String, Map<String, dynamic>)>[], restore: <(String, Map<String, dynamic>)>[]);
  if (before != null && before.forKind != null) {
    final undo = undoEffects(store, before);
    if (undo.isNotEmpty) await store.write(undo);
  }
  if (kind == null || id == null) return (writes: <(String, Map<String, dynamic>)>[], restore: restore);
  if (!context.mounted) return null;
  final w = await linkEffects(context, store,
      kind: kind, id: id, amount: newAmount, date: after['date'] as String, entry: after, exceptEntry: before?.id);
  if (w == null) {
    if (restore.isNotEmpty) await store.write(restore);
    return null;
  }
  return (writes: w, restore: restore);
}

/// Deletes an entry and takes back what its link did. Returns writes that put everything back (for Undo).
Future<Writes> deleteEntry(Store store, Entry e) async {
  final restore = _snapshot(store, [(e.forKind, e.forId)]);
  await store.write([
    ('entry', {'id': e.id, 'deleted': true}),
    ...undoEffects(store, e),
  ]);
  Feel.removed();
  return [('entry', {...e.toJson(), 'deleted': false}), ...restore];
}

/// A plain payment entry towards something.
Map<String, dynamic> linkedEntry(Store store,
        {required int amount, required String currency, required String accountId, required String date, required String name, required String kind, required String id, String? categoryId}) =>
    newEntryFields(
      income: false, amount: amount, currency: currency, baseCurrency: store.settings!.baseCurrency, accountId: accountId,
      categoryId: categoryId, note: name, date: date, source: 'keypad',
    )
      ..['merchant'] = name
      ..['for_kind'] = kind
      ..['for_id'] = id;

/// Pay an owed item or put money into an investment: amount (prefilled with what is due), how many months it
/// covers (1 / 2 / 3 / 12, for paying ahead), account and date, then the side effects. Returns true when saved.
Future<bool> payTowards(BuildContext context, WidgetRef ref, {required String kind, required String id}) async {
  final store = ref.read(storeProvider);
  final today = localToday();
  final month = today.substring(0, 7);
  late final String name, currency, hint, unit;
  late final int monthly;
  String? accountId;
  if (kind == 'owed') {
    final o = store.owedItem(id)!;
    name = o.name;
    currency = o.currency;
    monthly = o.mustAmount;
    unit = 'EMIs';
    accountId = o.accountId;
    hint = '${formatMoney(o.left, o.currency, minor: MinorMode.never)} left'
        '${o.paidUntil != null && o.paidUntil!.compareTo(today) >= 0 ? ' · paid until ${shortDate(o.paidUntil!)}' : ''}';
  } else {
    final i = store.investment(id)!;
    name = i.name;
    currency = i.currency;
    monthly = i.mode == 'fixed' ? i.amount : 0;
    unit = 'months';
    accountId = i.accountId;
    hint = '${formatMoney(i.putIn, i.currency, minor: MinorMode.never)} put in so far';
  }
  final dueNow = kind == 'owed' ? owedMustLeft(store.owedItem(id)!, store.entries, month) : investmentMustLeft(store.investment(id)!, store.entries, month);
  final usual = kind == 'owed' ? store.owedItem(id)!.usualAmount : store.investment(id)!.amount;
  final first = dueNow > 0 ? dueNow : (monthly > 0 ? monthly : (usual ?? 0));
  final ctl = TextEditingController(text: amountInput(first, currency));
  var covers = monthly > 0 ? 1 : 0;
  // Chips fill in the amount only until the user types one; after that they change covers only.
  var typed = false;
  var date = today;
  accountId ??= store.settings?.defaultAccountId ?? store.accounts.firstOrNull?.id;
  final go = await showSheet<bool>(context, (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final c = ctx.tc;
        final v = parseAmount(ctl.text, currency) ?? 0;
        final extra = monthly > 0 ? v - monthly * covers : 0;
        return SheetBody(children: [
          Text(kind == 'owed' ? 'Pay $name' : 'Put into $name', style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 4),
          Text(hint, style: TextStyle(color: c.inkQuiet)),
          const SizedBox(height: 14),
          AmountField(ctl, 'Amount', onChanged: (_) => setS(() => typed = true)),
          if (monthly > 0) ...[
            const SizedBox(height: 12),
            Label('Covers $unit'),
            const SizedBox(height: 6),
            ChipRow([
              for (final n in const [1, 2, 3, 12])
                PillChip('$n', selected: covers == n, fill: c.accent, onTap: () => setS(() {
                      covers = n;
                      if (!typed) ctl.text = amountInput(monthly * n, currency);
                    })),
            ]),
            if (extra > 0)
              Text('${formatMoney(extra, currency, minor: MinorMode.never)} above what is due counts as extra.', style: TextStyle(color: c.inkQuiet, fontSize: 12)),
          ],
          const SizedBox(height: 12),
          const Label('From'),
          const SizedBox(height: 6),
          AccountChips(value: accountId, onChanged: (a) => setS(() => accountId = a)),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: PillChip(date == today ? 'Today' : shortDate(date), dashed: date == today, onTap: () async {
              final d = await showDatePicker(context: ctx, initialDate: DateTime.parse(date), firstDate: DateTime(2020), lastDate: DateTime(2100));
              if (d != null) setS(() => date = ymd(d.year, d.month, d.day));
            }),
          ),
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: accountId == null || v <= 0 ? null : () => Navigator.pop(ctx, true)),
        ]);
      }));
  if (go != true || !context.mounted) return false;
  final v = parseAmount(ctl.text, currency) ?? 0;
  if (v <= 0 || accountId == null) return false;
  final entry = linkedEntry(store, amount: v, currency: currency, accountId: accountId!, date: date, name: name, kind: kind, id: id);
  final extra = await linkEffects(context, store, kind: kind, id: id, amount: v, date: date, entry: entry, covers: covers);
  if (extra == null) return false;
  await store.write([('entry', entry), ...extra]);
  Feel.saved();
  return true;
}
