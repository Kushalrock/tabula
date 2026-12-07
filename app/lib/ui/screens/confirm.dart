// To confirm: payments read from SMS and app notifications. Was this you?

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app.dart';
import '../../data/feel.dart';
import '../../data/detections.dart';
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
            PillChip('Add as new', onTap: () {
              Feel.saved();
              acceptDetection(store, d);
            }),
          ] else
            PillChip('Yes, add it', selected: true, fill: c.accent, onTap: () {
              Feel.saved();
              acceptDetection(store, d);
            }),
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

/// Accept a found payment as a payment towards something (Lineup, a loan covering 2 EMIs, a SIP, a goal,
/// a planned item) in one go: pick the link, answer its question, done.
Future<void> acceptLinked(BuildContext context, WidgetRef ref, Detection d) async {
  final store = ref.read(storeProvider);
  final l = await pickLink(context, ref, income: d.direction == 'income');
  if (l == null || l.kind == null || l.id == null || !context.mounted) return;
  if (l.kind == 'source') {
    // Expected income arrived: tying it to its source stops Free to spend counting it as still coming.
    await acceptDetection(store, d, extra: {'source_id': l.id});
    Feel.saved();
    return;
  }
  final entry = <String, dynamic>{'for_kind': l.kind, 'for_id': l.id};
  final w = await linkEffects(context, store,
      kind: l.kind!, id: l.id!, amount: d.amount, date: d.date, entry: entry);
  if (w == null) return;
  await acceptDetection(store, d, extra: entry, alsoWrite: w);
  Feel.saved();
}
