// To confirm: payments read from SMS and app notifications. Was this you?

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../../data/detections.dart';
import '../../data/store.dart';
import '../../schema/entities.g.dart';
import '../entry_row.dart' show shortDate;
import '../link.dart';
import '../theme.dart';
import '../widgets.dart';

const _sourceNames = {'email': 'Email', 'sms': 'SMS', 'notification': 'Notification', 'statement': 'Statement'};

class ConfirmScreen extends ConsumerWidget {
  const ConfirmScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final pending = pendingDetections(store);
    return Scaffold(
      appBar: AppBar(backgroundColor: c.bg, scrolledUnderElevation: 0),
      body: RefreshIndicator(
        onRefresh: store.sync,
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 40), children: [
          Text('To confirm', style: serifStyle(36, color: c.ink)),
          const SizedBox(height: 8),
          Text(
            pending.isEmpty
                ? 'Nothing waiting. Payments read from SMS and notifications show up here.'
                : '${pending.length} ${pending.length == 1 ? 'payment' : 'payments'} found. Was this you?',
            style: serifStyle(24, color: c.ink),
          ),
          const SizedBox(height: 16),
          const DoubleRule(),
          for (final d in pending) _DetectionCard(d.id),
        ]),
      ),
    );
  }
}

class _DetectionCard extends ConsumerWidget {
  final String id;
  const _DetectionCard(this.id);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.tc;
    final store = ref.watch(storeProvider);
    final d = store.detections.firstWhere((x) => x.id == id);
    final acc = store.account(d.accountId);
    final match = store.entry(d.matchEntryId);
    final income = d.direction == 'income';
    final meta = [kindNames[d.suggestedKind], _sourceNames[d.source], d.sourceAccount, acc?.name ?? (d.last4 != null ? '··${d.last4}' : null)]
        .whereType<String>()
        .join(' · ');
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.rule))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Monogram(d.merchant ?? '?'),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.merchant ?? 'Unknown payee', style: const TextStyle(fontSize: 16)),
              const SizedBox(height: 2),
              Text('${shortDate(d.date)} · $meta'.toUpperCase(),
                  style: labelStyle(c).copyWith(letterSpacing: 1.2), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          Money(d.amount, d.currency, size: 17, signIn: income, color: income ? c.accent : c.ink),
        ]),
        const SizedBox(height: 8),
        Text(d.snippet, style: TextStyle(color: c.inkQuiet, fontSize: 13), maxLines: 3, overflow: TextOverflow.ellipsis),
        if (match != null) ...[
          const SizedBox(height: 8),
          Text('Looks like “${match.note.isNotEmpty ? match.note : (match.merchant ?? 'an entry')}” on ${shortDate(match.date)}, already written down.',
              style: const TextStyle(fontSize: 13)),
        ],
        const SizedBox(height: 10),
        Wrap(spacing: 8, runSpacing: 8, children: [
          if (match != null) ...[
            PillChip('Same payment', selected: true, fill: c.accent, onTap: () {
              Feel.saved();
              linkDetection(store, d, match.id);
            }),
            PillChip('Add as new', onTap: () => acceptFound(context, ref, d)),
          ] else
            PillChip('Yes, add it', selected: true, fill: c.accent, onTap: () => acceptFound(context, ref, d)),
          if (d.suggestedKind != 'transfer' && d.suggestedKind != 'card_payment')
            PillChip('Link to…', onTap: () => acceptLinked(context, ref, d)),
          // Already written down by hand or recorded by the Lineup: let it go quietly.
          PillChip('Already recorded', onTap: () {
            Feel.tap();
            dismissDetection(store, d);
          }),
          PillChip('Not mine', onTap: () {
            Feel.tap();
            dismissDetection(store, d);
          }),
        ]),
      ]),
    );
  }
}

/// Which account a found payment moved, when the message did not say (no last four, or a last four no
/// account has yet). Asks once, starting with [preferred] (the linked item's account) or the account whose
/// name matches the sender (HDFCBK → HDFC Savings, BOBSMS → Bank of Baroda), and remembers the last four on
/// that account so the next message from it needs no question. Null when cancelled.
Future<String?> accountFor(BuildContext context, Store store, Detection d, {String? preferred}) async {
  if (d.accountId != null && store.account(d.accountId) != null) return d.accountId;
  final accounts = store.accounts.where((a) => !a.archived).toList();
  if (accounts.length == 1) return accounts.first.id;
  final sender = d.sender.toUpperCase();
  bool fromSender(Account a) {
    final words = a.name.toUpperCase().split(RegExp(r'[^A-Z0-9]+')).where((w) => w.isNotEmpty).toList();
    final initials = words.map((w) => w[0]).join();
    return (initials.length >= 3 && sender.contains(initials)) || words.any((w) => w.length >= 4 && sender.contains(w));
  }
  int rank(Account a) => a.id == preferred ? 0 : (fromSender(a) ? 1 : 2);
  accounts.sort((a, b) => rank(a).compareTo(rank(b)));
  final picked = await ask<String>(
    context,
    d.direction == 'income' ? 'Which account did it come into?' : 'Which account did it go from?',
    [for (final a in accounts.take(5)) (a.id, a.name)],
    text: d.last4 == null ? d.snippet : 'The message says ··${d.last4}. Tabula will remember it.',
  );
  if (picked == null) return null;
  final acc = store.account(picked);
  if (d.last4 != null && acc != null && (acc.last4 == null || acc.last4!.isEmpty) && acc.kind != 'cash') {
    await store.write([('account', {'id': picked, 'last4': d.last4})]);
  }
  return picked;
}

/// Accept a found payment as it is, after making sure of its account.
Future<void> acceptFound(BuildContext context, WidgetRef ref, Detection d) async {
  final store = ref.read(storeProvider);
  final account = await accountFor(context, store, d);
  if (account == null) return;
  await acceptDetection(store, d, extra: {'account_id': account});
  Feel.saved();
}

/// The account a linked item is paid from, if it has one.
String? linkedAccount(Store store, String? kind, String? id) => switch (kind) {
      'lineup' => store.lineupItem(id ?? '')?.accountId,
      'owed' => store.owedItem(id ?? '')?.accountId,
      'investment' => store.investment(id ?? '')?.accountId,
      'planned' => store.plannedItem(id ?? '')?.accountId,
      _ => null,
    };

/// Accept a found payment as a payment towards something (Lineup, a loan covering 2 EMIs, a SIP, a goal,
/// a planned item) in one go: pick the link, answer its question, done.
Future<void> acceptLinked(BuildContext context, WidgetRef ref, Detection d) async {
  final store = ref.read(storeProvider);
  final l = await pickLink(context, ref, income: d.direction == 'income');
  if (l == null || l.kind == null || l.id == null || !context.mounted) return;
  final account = await accountFor(context, store, d, preferred: linkedAccount(store, l.kind, l.id));
  if (account == null || !context.mounted) return;
  if (l.kind == 'source') {
    // Expected income arrived: tying it to its source stops Free to spend counting it as still coming.
    await acceptDetection(store, d, extra: {'source_id': l.id, 'account_id': account});
    Feel.saved();
    return;
  }
  final entry = <String, dynamic>{'for_kind': l.kind, 'for_id': l.id, 'account_id': account};
  final w = await linkEffects(context, store,
      kind: l.kind!, id: l.id!, amount: d.amount, date: d.date, entry: entry);
  if (w == null) return;
  await acceptDetection(store, d, extra: entry, alsoWrite: w);
  Feel.saved();
}
