// Friends: who owes whom, IOUs, and Settle up over UPI (the payment's SMS later confirms it).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../../data/ids.dart';
import '../../schema/entities.g.dart';
import '../../shared/dates.dart';
import '../../shared/money.dart';
import '../share_money.dart';
import '../sync_sheet.dart';
import '../theme.dart';
import '../widgets.dart';

/// upi://pay link with the amount filled in.
String upiUri(Person p, int amountMinor, String note) => Uri(scheme: 'upi', host: 'pay', queryParameters: {
      'pa': p.upiId!,
      'pn': p.name,
      'am': (amountMinor / 100).toStringAsFixed(2),
      'cu': 'INR',
      'tn': note.length > 50 ? note.substring(0, 50) : note,
    }).toString();

class FriendsScreen extends ConsumerWidget {
  const FriendsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final report = ref.watch(reportsProvider).get('friends');
    final balances = ((report?['balances'] as Map?) ?? const {}).cast<String, dynamic>();
    final base = store.settings!.baseCurrency;
    final owed = balances.values.whereType<num>().where((v) => v > 0).fold<num>(0, (a, b) => a + b).toInt();
    final payments = ((report?['payments'] as List?) ?? const []).cast<Map>();
    final owe = -balances.values.whereType<num>().where((v) => v < 0).fold<num>(0, (a, b) => a + b).toInt();

    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, scrolledUnderElevation: 0, actions: [
        IconButton(tooltip: 'Receive from a friend nearby', onPressed: () => showSyncSheet(context), icon: Icon(Icons.contactless_outlined, color: c.inkQuiet)),
        TextButton(onPressed: () => editPerson(context, ref, null), child: const Text('Add a friend')),
      ]),
      body: RefreshIndicator(
        onRefresh: () async {
          await store.sync();
          await ref.read(reportsProvider).refresh('friends');
        },
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          Text('Friends', style: serifStyle(36, color: c.ink)),
          const SizedBox(height: 8),
          Text.rich(TextSpan(style: serifStyle(24, color: c.ink), children: [
            if (owed == 0 && owe == 0) const TextSpan(text: 'Everyone is settled.'),
            if (owed > 0) ...[
              const TextSpan(text: 'Friends owe you '),
              TextSpan(text: formatMoney(owed, base, minor: MinorMode.never), style: monoStyle(21, color: c.accent)),
              const TextSpan(text: '. '),
            ],
            if (owe > 0) ...[
              const TextSpan(text: 'You owe '),
              TextSpan(text: formatMoney(owe, base, minor: MinorMode.never), style: monoStyle(21, color: c.ink)),
              const TextSpan(text: '.'),
            ],
          ])),
          if (payments.isNotEmpty) ...[
            const SizedBox(height: 10),
            Align(alignment: Alignment.centerLeft, child: PillChip('Share settle-up', onTap: () => shareSettleUp(context, ref, payments))),
          ],
          const SizedBox(height: 18),
          const DoubleRule(),
          if (store.people.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text('A friend is just a name; they don\'t need Tabula. If they use it too, add their email and balances show up for them.',
                  style: TextStyle(color: c.inkQuiet)),
            ),
          for (final p in store.people) _PersonRow(p, (balances[p.id] as num?)?.toInt() ?? 0),
          if (store.groups.isNotEmpty) ...[
            const SizedBox(height: 24),
            const SectionHead('Groups'),
            for (final g in store.groups)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Text('${g.name} · ${g.memberIds.map((id) => store.person(id)?.name ?? '').where((n) => n.isNotEmpty).join(', ')}'),
              ),
          ],
        ]),
      ),
    );
  }
}

class _PersonRow extends ConsumerWidget {
  final Person p;
  final int balance;
  const _PersonRow(this.p, this.balance);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final base = ref.watch(storeProvider).settings!.baseCurrency;
    return InkWell(
      onTap: () => _personSheet(context, ref, p, balance),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
        child: Row(children: [
          Monogram(p.name),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(p.name, style: const TextStyle(fontSize: 16)),
              Text((p.email != null ? 'ON THIS SERVER' : 'JUST A NAME'), style: labelStyle(c)),
            ]),
          ),
          if (balance == 0)
            Text('settled', style: TextStyle(color: c.inkQuiet))
          else ...[
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(balance > 0 ? 'owes you' : 'you owe', style: labelStyle(c)),
              Money(balance.abs(), base, color: balance > 0 ? c.accent : c.ink),
            ]),
            IconButton(
              tooltip: balance > 0 ? 'Ask ${p.name} to pay' : 'Pay ${p.name}',
              onPressed: () => shareWithFriend(context, ref, p, balance),
              icon: Icon(Icons.ios_share, size: 20, color: c.inkQuiet),
            ),
          ],
        ]),
      ),
    );
  }
}

Future<void> _personSheet(BuildContext context, WidgetRef ref, Person p, int balance) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) {
      final c = ctx.tc;
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(p.name, style: serifStyle(30, color: c.ink)),
          const SizedBox(height: 14),
          if (balance != 0) PrimaryButton('Settle up', onPressed: () => _settle(ctx, ref, p, balance)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (balance > 0) PillChip('Forgive all', onTap: () => _forgive(ctx, ref, p, balance)),
            if (balance < 0) PillChip('They let me off', onTap: () => _forgive(ctx, ref, p, balance)),
            PillChip('I lent ${p.name}', onTap: () => _iou(ctx, ref, p, 'lent')),
            PillChip('${p.name} lent me', onTap: () => _iou(ctx, ref, p, 'borrowed')),
            if (balance != 0) PillChip(balance > 0 ? 'Ask to pay' : 'Pay or message', onTap: () => shareWithFriend(ctx, ref, p, balance)),
            PillChip('Sync with ${p.name}', onTap: () {
              final payload = ref.read(billSyncProvider).forPerson(p.id);
              Navigator.pop(ctx);
              showSyncSheet(context, payload: payload, title: payload == null ? null : 'Everything you share with ${p.name}');
            }),
            PillChip('Edit', onTap: () => editPerson(ctx, ref, p)),
          ]),
        ]),
      );
    },
  );
}

Future<void> _settle(BuildContext context, WidgetRef ref, Person p, int balance) async {
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final iOwe = balance < 0;
  final amount = balance.abs();
  if (!iOwe) return _theyPaid(context, ref, p, amount);
  if (p.upiId != null) {
    final ok = await ref.read(nativeProvider).openUpi(upiUri(p, amount, 'Tabula settle up'));
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No UPI app found.')));
      return;
    }
  }
  if (!context.mounted) return;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Did the payment go through?'),
      content: Text(formatMoney(amount, base)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Not yet')),
        TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Yes, settled')),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final id = newId();
  await store.write([
    ('iou', {
      'id': id, 'person_id': p.id, 'kind': 'settle_paid', 'amount': amount, 'currency': base,
      'date': localToday(), 'note': 'Settled up', 'account_id': null, 'event_id': null,
    }),
  ]);
  ref.read(reportsProvider).invalidate();
  if (context.mounted) Navigator.of(context).pop();
  _offerSettle(ref, messenger, p, [id]);
}

/// After settling: send it to the friend too (tap, QR or link), so their balance matches.
void _offerSettle(WidgetRef ref, ScaffoldMessengerState messenger, Person p, List<String> iouIds) =>
    offerSend(messenger, 'Saved.', ref.read(billSyncProvider).forIous(iouIds), action: 'Send to ${p.name}');

Map<String, dynamic> _iouRec(String personId, String kind, int amount, String currency, String note) => {
      'id': newId(), 'person_id': personId, 'kind': kind, 'amount': amount, 'currency': currency, 'date': localToday(), 'note': note,
      'account_id': null, 'event_id': null,
    };

/// They owe me: "They paid ₹[amount]", and when it is less, "Write off the rest" (counted as gone).
Future<void> _theyPaid(BuildContext context, WidgetRef ref, Person p, int owed) async {
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final ctl = TextEditingController(text: amountInput(owed, base));
  var writeOff = false;
  final go = await showSheet<bool>(context, (ctx) => StatefulBuilder(builder: (ctx, setS) {
        final c = ctx.tc;
        final v = parseAmount(ctl.text, base) ?? 0;
        final rest = owed - v;
        return SheetBody(children: [
          Text('${p.name} paid you', style: serifStyle(28, color: c.ink)),
          const SizedBox(height: 4),
          Text('They owe ${formatMoney(owed, base)}.', style: TextStyle(color: c.inkQuiet)),
          const SizedBox(height: 14),
          AmountField(ctl, 'They paid', autofocus: true, onChanged: (_) => setS(() {})),
          if (rest > 0) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: writeOff,
              onChanged: (b) => setS(() => writeOff = b),
              title: Text('Write off the rest (${formatMoney(rest, base)})'),
              subtitle: const Text('Counted as gone this month.'),
            ),
          ],
          const SizedBox(height: 16),
          PrimaryButton('Save', onPressed: v < 0 || (v == 0 && !writeOff) ? null : () => Navigator.pop(ctx, true)),
        ]);
      }));
  if (go != true) return;
  final v = (parseAmount(ctl.text, base) ?? 0).clamp(0, owed);
  final rest = owed - v;
  if (!context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final recs = [
    if (v > 0) ('iou', _iouRec(p.id, 'settle_received', v, base, 'Settled up')),
    if (writeOff && rest > 0) ('iou', _iouRec(p.id, 'forgave', rest, base, 'Written off')),
  ];
  await store.write(recs);
  Feel.saved();
  ref.read(reportsProvider).invalidate();
  if (context.mounted) Navigator.of(context).pop();
  _offerSettle(ref, messenger, p, [for (final (_, r) in recs) r['id'] as String]);
}

/// Forgive all (they owe me) or "They let me off" (I owe them): no money moves.
Future<void> _forgive(BuildContext context, WidgetRef ref, Person p, int balance) async {
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final mine = balance > 0;
  final ok = await ask<bool>(context, mine ? 'Forgive ${p.name} ${formatMoney(balance, base)}?' : '${p.name} let you off ${formatMoney(-balance, base)}?',
      [(false, 'Cancel'), (true, mine ? 'Forgive all' : 'Yes')],
      text: mine ? 'It is written off and counted as gone this month.' : 'You no longer owe it.');
  if (ok != true || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context);
  final rec = _iouRec(p.id, mine ? 'forgave' : 'forgiven', balance.abs(), base, mine ? 'Forgiven' : 'Let off');
  await store.write([('iou', rec)]);
  Feel.saved();
  ref.read(reportsProvider).invalidate();
  if (context.mounted) Navigator.of(context).pop();
  _offerSettle(ref, messenger, p, [rec['id'] as String]);
}

Future<void> _iou(BuildContext context, WidgetRef ref, Person p, String kind) async {
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final amount = TextEditingController();
  final note = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(kind == 'lent' ? 'You lent ${p.name}' : '${p.name} lent you'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(hintText: 'Amount')),
        const SizedBox(height: 8),
        TextField(controller: note, decoration: const InputDecoration(hintText: 'What for')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save'))],
    ),
  );
  final v = parseAmount(amount.text, base);
  if (ok != true || v == null) return;
  await store.write([
    ('iou', {
      'id': newId(), 'person_id': p.id, 'kind': kind, 'amount': v, 'currency': base, 'date': localToday(), 'note': note.text.trim(),
      'account_id': null, 'event_id': null,
    }),
  ]);
  ref.read(reportsProvider).invalidate();
  if (context.mounted) Navigator.of(context).pop();
}

/// Add or edit a friend. Only a name is needed. Returns the person's id when saved.
Future<String?> editPerson(BuildContext context, WidgetRef ref, Person? p) async {
  final store = ref.read(storeProvider);
  final name = TextEditingController(text: p?.name);
  final email = TextEditingController(text: p?.email);
  final upi = TextEditingController(text: p?.upiId);
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(p == null ? 'Add a friend' : 'Edit ${p.name}'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        TextField(controller: name, autofocus: p == null, decoration: const InputDecoration(labelText: 'Name')),
        const SizedBox(height: 6),
        const Text('That is all you need. They don\'t need Tabula.', style: TextStyle(fontSize: 12)),
        const SizedBox(height: 10),
        TextField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email (optional)', hintText: 'If they use Tabula')),
        const SizedBox(height: 8),
        TextField(controller: upi, decoration: const InputDecoration(labelText: 'UPI id (optional)', hintText: 'name@okaxis')),
      ]),
      actions: [TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save'))],
    ),
  );
  if (ok != true || name.text.trim().isEmpty) return null;
  final id = p?.id ?? newId();
  await store.write([
    ('person', {
      'id': id, 'name': name.text.trim(), 'email': email.text.trim().isEmpty ? null : email.text.trim().toLowerCase(),
      'upi_id': upi.text.trim().isEmpty ? null : upi.text.trim(), 'archived': false,
    }),
  ]);
  return id;
}
