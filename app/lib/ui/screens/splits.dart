// Splits mode (settings.mode == "splits"): Tabula as a simple way to split with friends. Home shows who owes
// whom and the trips; + opens "Add a split".

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../../data/ledger.dart';
import '../../shared/money.dart';
import '../entry_row.dart';
import '../sync_sheet.dart';
import '../theme.dart';
import '../widgets.dart';
import 'events.dart';
import 'friends.dart';

class SplitsHome extends ConsumerWidget {
  final VoidCallback onOpenFriends;
  final VoidCallback onOpenTrips;
  const SplitsHome({super.key, required this.onOpenFriends, required this.onOpenTrips});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final reports = ref.watch(reportsProvider);
    ref.watch(sessionProvider.select((s) => s.hideAmounts));
    final base = store.settings!.baseCurrency;
    final balances = ((reports.get('friends')?['balances'] as Map?) ?? const {}).cast<String, dynamic>();
    final owedToMe = balances.values.whereType<num>().where((v) => v > 0).fold<num>(0, (a, b) => a + b).toInt();
    final iOwe = -balances.values.whereType<num>().where((v) => v < 0).fold<num>(0, (a, b) => a + b).toInt();
    final open = store.people.where((p) => ((balances[p.id] as num?) ?? 0) != 0).toList()
      ..sort((a, b) => ((balances[b.id] as num).abs()).compareTo((balances[a.id] as num).abs()));
    final trips = store.events.where((e) => !e.settled).toList();
    final recent = sortedEntries(store.entries.where((e) => store.shares.any((s) => s.entryId == e.id)) ).take(5).toList();
    String m(int v) => moneyText(ref, v, base);
    return RefreshIndicator(
      onRefresh: () async {
        await store.sync();
        await reports.refresh('friends');
      },
      child: ListView(padding: const EdgeInsets.fromLTRB(20, 12, 20, 32), children: [
        Text('Tabula', style: serifStyle(28, color: c.accent)),
        const SizedBox(height: 14),
        Text.rich(TextSpan(style: serifStyle(30, color: c.ink, height: 1.2), children: [
          if (owedToMe == 0 && iOwe == 0) const TextSpan(text: 'Everyone is settled.'),
          if (owedToMe > 0) ...[
            const TextSpan(text: 'Friends owe you '),
            TextSpan(text: m(owedToMe), style: monoStyle(26, color: c.accent)),
            const TextSpan(text: '. '),
          ],
          if (iOwe > 0) ...[
            const TextSpan(text: 'You owe '),
            TextSpan(text: m(iOwe), style: monoStyle(26)),
            const TextSpan(text: '.'),
          ],
        ])),
        const SizedBox(height: 16),
        PrimaryButton('Add a split', onPressed: () => showSplitSheet(context, ref)),
        const SizedBox(height: 26),
        SectionHead('Who owes whom', link: 'Friends', onLink: onOpenFriends),
        if (open.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text('Nothing open.', style: TextStyle(color: c.inkQuiet))),
        for (final p in open.take(6))
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(children: [
              Monogram(p.name),
              const SizedBox(width: 12),
              Expanded(child: Text(p.name, style: const TextStyle(fontSize: 16))),
              Text(((balances[p.id] as num) > 0) ? 'owes you ' : 'you owe ', style: TextStyle(color: c.inkQuiet, fontSize: 13)),
              Money((balances[p.id] as num).toInt().abs(), base, color: (balances[p.id] as num) > 0 ? c.accent : c.ink),
            ]),
          ),
        const SizedBox(height: 20),
        SectionHead('Trips', link: trips.isEmpty ? 'New trip' : 'All', onLink: trips.isEmpty ? () => editEvent(context, ref, null) : onOpenTrips),
        for (final ev in trips.take(3))
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Container(width: 10, height: 36, color: parseHex(ev.colour)),
            title: Text(ev.name),
            subtitle: Text(shortDate(ev.start)),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => EventScreen(eventId: ev.id))),
          ),
        if (recent.isNotEmpty) ...[
          const SizedBox(height: 20),
          const SectionHead('Recent splits'),
          for (final e in recent) EntryRow(e, showDate: true),
        ],
      ]),
    );
  }
}

/// "Add a split": amount, what for, who paid (you or any friend) and who it is split between (you and/or
/// friends), equal by default or by amounts. Recorded as one entry with shares: the payer's share carries
/// what was paid; your share is what it cost you (0 when you are not in it, so it is not your spending).
/// A friend paid: the entry carries `paid_by`, so it never touches your accounts.
Future<bool> showSplitSheet(BuildContext context, WidgetRef ref, {int? amount, String? note}) async {
  final store = ref.read(storeProvider);
  final messenger = ScaffoldMessenger.of(context);
  final settings = store.settings!;
  final base = settings.baseCurrency;
  final total = TextEditingController(text: amount == null ? '' : amountInput(amount, base));
  final what = TextEditingController(text: note);
  final trip = store.event(settings.activeEventId);
  // null = me.
  final between = <String?>{null, ...?trip?.memberIds};
  String? paidBy;
  var byAmounts = false;
  final parts = <String?, TextEditingController>{};
  var eventId = trip?.id;
  var accountId = settings.defaultAccountId ?? store.accounts.where((a) => a.kind == 'cash').firstOrNull?.id ?? store.accounts.firstOrNull?.id;
  String nameOf(String? id) => id == null ? 'You' : (store.person(id)?.name ?? '');
  List<int> equal(int v, int n) {
    if (n == 0) return const [];
    final each = v ~/ n;
    var left = v - each * n;
    return [for (var i = 0; i < n; i++) each + (left-- > 0 ? 1 : 0)];
  }

  final go = await showSheet<bool>(context, (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final c = ctx.tc;
        final v = parseAmount(total.text, base) ?? 0;
        final list = between.toList();
        final eq = equal(v, list.length);
        final sum = byAmounts ? list.fold<int>(0, (a, id) => a + (parseAmount(parts[id]?.text ?? '', base) ?? 0)) : v;
        final ok = v > 0 && list.isNotEmpty && sum == v && (paidBy != null || accountId != null) && (paidBy != null || list.any((x) => x != null));
        Widget who(String? id, bool on, VoidCallback tap) => PillChip(nameOf(id), selected: on, fill: c.accent, onTap: tap);
        return SheetBody(children: [
          Text('Add a split', style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 12),
          AmountField(total, 'Amount', autofocus: amount == null, onChanged: (_) => setS(() {})),
          const SizedBox(height: 8),
          TextField(controller: what, decoration: const InputDecoration(labelText: 'What for', hintText: 'Dinner')),
          const SizedBox(height: 12),
          const Label('Paid by'),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            who(null, paidBy == null, () => setS(() => paidBy = null)),
            for (final p in store.people) who(p.id, paidBy == p.id, () => setS(() => paidBy = p.id)),
          ]),
          const SizedBox(height: 12),
          const Label('Split between'),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            who(null, between.contains(null), () => setS(() => between.contains(null) ? between.remove(null) : between.add(null))),
            for (final p in store.people) who(p.id, between.contains(p.id), () => setS(() => between.contains(p.id) ? between.remove(p.id) : between.add(p.id))),
            PillChip('+ Friend', dashed: true, onTap: () async {
              final id = await editPerson(ctx, ref, null);
              if (id != null) setS(() => between.add(id));
            }),
          ]),
          const SizedBox(height: 10),
          Segmented<bool>(options: const [(false, 'Equally'), (true, 'By amounts')], value: byAmounts, onChanged: (b) => setS(() {
                byAmounts = b;
                for (var k = 0; k < list.length; k++) {
                  parts.putIfAbsent(list[k], TextEditingController.new).text = amountInput(eq[k], base);
                }
              })),
          const SizedBox(height: 8),
          if (!byAmounts && list.isNotEmpty && v > 0)
            Text(list.length == 1 ? 'All on ${nameOf(list.first)}.' : '${formatMoney(eq.first, base)} each.', style: TextStyle(color: c.inkQuiet)),
          if (byAmounts) ...[
            for (final id in list)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(children: [
                  Expanded(child: Text(nameOf(id))),
                  SizedBox(width: 140, child: AmountField(parts.putIfAbsent(id, TextEditingController.new), 'Share', onChanged: (_) => setS(() {}))),
                ]),
              ),
            if (sum != v)
              Text('Adds up to ${formatMoney(sum, base)} of ${formatMoney(v, base)}.', style: TextStyle(color: c.inkQuiet)),
          ],
          if (paidBy == null) ...[
            const SizedBox(height: 10),
            const Label('Paid from'),
            const SizedBox(height: 6),
            AccountChips(value: accountId, onChanged: (a) => setS(() => accountId = a)),
          ],
          if (store.events.any((e) => !e.settled)) ...[
            const SizedBox(height: 10),
            ChipRow([
              PillChip('No trip', selected: eventId == null, onTap: () => setS(() => eventId = null)),
              for (final e in store.events.where((e) => !e.settled))
                PillChip(e.name, selected: eventId == e.id, fill: parseHex(e.colour), onTap: () => setS(() => eventId = e.id)),
            ]),
          ],
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: ok ? () => Navigator.pop(ctx, true) : null),
        ]);
      }));
  if (go != true) return false;
  final v = parseAmount(total.text, base) ?? 0;
  final list = between.toList();
  if (v <= 0 || list.isEmpty) return false;
  final eq = equal(v, list.length);
  final owed = <String?, int>{for (var k = 0; k < list.length; k++) list[k]: byAmounts ? (parseAmount(parts[list[k]]?.text ?? '', base) ?? 0) : eq[k]};
  final people = <String?>{null, ...list, paidBy};
  final account = accountId ?? store.accounts.firstOrNull?.id;
  if (account == null) return false;
  final label = what.text.trim().isEmpty ? 'Split' : what.text.trim();
  final rec = (await store.write([
    ('entry', newEntryFields(income: false, amount: v, currency: base, baseCurrency: base, accountId: account, note: label, source: 'keypad')
      ..['event_id'] = eventId
      ..['just_me'] = eventId == null ? null : false
      ..['paid_by'] = paidBy),
  ]))
      .first;
  await store.write([
    for (final p in people) ('share', {'entry_id': rec['id'], 'person_id': p, 'owed': owed[p] ?? 0, 'paid': p == paidBy ? v : 0}),
  ]);
  ref.read(reportsProvider).invalidate();
  Feel.saved();
  // Friends with Tabula can have it too: by tap, QR or link.
  offerSend(messenger, 'Split saved.', ref.read(billSyncProvider).forEntry(rec['id'] as String), action: 'Send to friends');
  return true;
}
