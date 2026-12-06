// Asking friends to pay and paying them, through the Android share sheet (any chat app), so it works for
// friends who never use Tabula. Your own UPI id (settings.upi_id) goes into "pay me" links.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../app.dart';
import '../data/feel.dart';
import '../data/store.dart';
import '../schema/entities.g.dart';
import '../shared/money.dart';
import 'theme.dart';
import 'widgets.dart';

/// upi://pay link with the amount filled in, to `upiId` (named `name`).
String upiPayLink(String upiId, String name, int amountMinor, [String note = 'Tabula']) => Uri(scheme: 'upi', host: 'pay', queryParameters: {
      'pa': upiId,
      'pn': name,
      'am': (amountMinor / 100).toStringAsFixed(2),
      'cu': 'INR',
      'tn': note.length > 50 ? note.substring(0, 50) : note,
    }).toString();

String _myName(WidgetRef ref) {
  final email = ref.read(sessionProvider).email ?? '';
  final n = email.split('@').first.split(RegExp(r'[._+-]')).first;
  return n.isEmpty ? 'Me' : n[0].toUpperCase() + n.substring(1);
}

/// Your UPI id; asks once ("so friends can pay in one tap") and saves it. Null when skipped.
Future<String?> myUpi(BuildContext context, WidgetRef ref) async {
  final store = ref.read(storeProvider);
  final have = store.settings?.upiId;
  if (have != null && have.isNotEmpty) return have;
  final db = ref.read(dbProvider);
  if (await db.getMeta('ask.myUpi') != null || !context.mounted) return null;
  final ctl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Text('Your UPI id'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('So friends can pay you in one tap.'),
        const SizedBox(height: 10),
        TextField(controller: ctl, autofocus: true, decoration: const InputDecoration(hintText: 'name@okaxis')),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Skip')),
        TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
      ],
    ),
  );
  await db.setMeta('ask.myUpi', '1');
  final v = ctl.text.trim();
  if (ok != true || v.isEmpty) return null;
  await store.write([('settings', {'id': 'main', 'upi_id': v})]);
  return v;
}

/// Unsettled trips with this person, for context in a message: " (Goa, Manali)".
String _tripsWith(Store store, String personId) {
  final names = store.events.where((e) => !e.settled && e.memberIds.contains(personId)).map((e) => e.name).take(2).toList();
  return names.isEmpty ? '' : ' (${names.join(', ')})';
}

/// Share for one friend, by direction. They owe me: a message with my UPI link. I owe them: a "Paying you"
/// message and a Pay now button (their UPI id, asked once and saved on the person).
Future<void> shareWithFriend(BuildContext context, WidgetRef ref, Person p, int balance) async {
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final amount = formatMoney(balance.abs(), base);
  if (balance > 0) {
    final upi = await myUpi(context, ref);
    final link = upi == null ? '' : ' Pay here: ${upiPayLink(upi, _myName(ref), balance)}';
    Feel.open();
    await SharePlus.instance.share(ShareParams(text: 'Hi ${p.name}, you owe me $amount${_tripsWith(store, p.id)}.$link'));
    return;
  }
  if (balance == 0 || !context.mounted) return;
  await showSheet<void>(context, (ctx) {
    final c = ctx.tc;
    return SheetBody(children: [
      Text('You owe ${p.name} $amount', style: serifStyle(26, color: c.ink)),
      const SizedBox(height: 14),
      PrimaryButton('Pay now', onPressed: () async {
        Navigator.pop(ctx);
        var upi = p.upiId;
        if (upi == null || upi.isEmpty) {
          final ctl = TextEditingController();
          final ok = await showDialog<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: Text('${p.name}\'s UPI id'),
              content: TextField(controller: ctl, autofocus: true, decoration: const InputDecoration(hintText: 'name@okaxis')),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')),
                TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('Save')),
              ],
            ),
          );
          upi = ctl.text.trim();
          if (ok != true || upi.isEmpty) return;
          await store.write([('person', {'id': p.id, 'upi_id': upi})]);
        }
        final opened = await ref.read(nativeProvider).openUpi(upiPayLink(upi, p.name, -balance));
        if (!opened && context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No UPI app found.')));
      }),
      const SizedBox(height: 8),
      OutlinedButton(
        onPressed: () async {
          Navigator.pop(ctx);
          await SharePlus.instance.share(ShareParams(text: 'Hi ${p.name}, paying you $amount${_tripsWith(store, p.id)}.'));
        },
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48), shape: const StadiumBorder()),
        child: const Text('Send a message'),
      ),
    ]);
  });
}

/// One message with who pays whom (simplified), and my UPI link for each payment to me.
/// `payments` are {from, to, amount} with "me" for you.
Future<void> shareSettleUp(BuildContext context, WidgetRef ref, List<Map> payments, {String? title}) async {
  if (payments.isEmpty) return;
  final store = ref.read(storeProvider);
  final base = store.settings!.baseCurrency;
  final toMe = payments.any((p) => p['to'] == 'me');
  final upi = toMe ? await myUpi(context, ref) : null;
  String who(Object? id) => id == 'me' ? 'me' : (store.person(id as String?)?.name ?? 'Someone');
  final lines = <String>[title == null ? 'Settling up:' : 'Settling up for $title:'];
  for (final p in payments) {
    final amount = (p['amount'] as num).toInt();
    final from = p['from'] == 'me' ? 'I pay' : '${who(p['from'])} pays';
    var line = '• $from ${who(p['to'])} ${formatMoney(amount, base)}';
    if (p['to'] == 'me' && upi != null) line += ': ${upiPayLink(upi, _myName(ref), amount)}';
    lines.add(line);
  }
  Feel.open();
  await SharePlus.instance.share(ShareParams(text: lines.join('\n')));
}
