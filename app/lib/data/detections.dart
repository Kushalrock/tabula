// Accepting or dismissing detections from To confirm. Same behaviour as web/src/detections.ts.

import '../schema/entities.g.dart';
import '../shared/quickadd.dart';
import 'ids.dart';
import 'ledger.dart';
import 'store.dart';

List<Detection> pendingDetections(Store s) => s.detections.where((d) => d.status == 'pending').toList()
  ..sort((a, b) => b.date.compareTo(a.date));

const kindNames = {
  'transfer': 'Transfer between your accounts',
  'card_payment': 'Card bill payment',
  'refund': 'Refund',
  'settlement': 'A friend settling up',
};

/// Creates the entry and marks the detection (and its pair) accepted. A renamed merchant or a changed
/// category is learned as a clean-up rule.
/// `extra` adds entry fields (a link: for_kind, for_id, interest); `alsoWrite` goes in the same write (the
/// linked item's side).
Future<void> acceptDetection(Store s, Detection d,
    {String? name, String? categoryId, Map<String, dynamic> extra = const {}, List<(String, Map<String, dynamic>)> alsoWrite = const []}) async {
  final ctx = quickAddContext(s);
  final settings = s.settings!;
  final kind = d.suggestedKind ?? (d.direction == 'income' ? 'income' : 'expense');
  final moving = kind == 'transfer' || kind == 'card_payment';
  final title = (name?.trim().isNotEmpty ?? false) ? name!.trim() : (d.merchant ?? '');
  final category = moving ? null : (categoryId ?? d.categoryId ?? guessCategory(title, ctx, d.direction));
  final fields = newEntryFields(
    income: d.direction == 'income',
    amount: d.amount,
    currency: d.currency,
    baseCurrency: settings.baseCurrency,
    accountId: d.accountId ?? ctx.defaultAccountId ?? ctx.lastUsedAccountId ?? s.accounts.first.id,
    categoryId: category,
    note: title,
    date: d.date,
    source: switch (d.source) { 'email' => 'email', 'sms' => 'sms', 'notification' => 'notification', _ => 'statement' },
  )
    ..['kind'] = kind
    ..['merchant'] = title.isEmpty ? null : title
    ..['to_account_id'] = moving ? d.toAccountId : null
    ..['event_id'] = moving ? null : settings.activeEventId;
  fields.addAll(extra);
  final rec = (await s.write([('entry', fields), ...alsoWrite])).first;
  final raw = d.merchant?.trim().toLowerCase();
  await s.write([
    ('detection', {'id': d.id, 'status': 'accepted', 'entry_id': rec['id']}),
    if (d.pairId != null) ('detection', {'id': d.pairId, 'status': 'accepted', 'entry_id': rec['id']}),
    if (raw != null && raw.isNotEmpty && ((name != null && name.trim() != d.merchant) || (categoryId != null && categoryId != d.categoryId)))
      ('merchant_rule', {'id': newId(), 'pattern': raw, 'name': title, 'category_id': category}),
  ]);
}

Future<void> linkDetection(Store s, Detection d, String entryId) =>
    s.write([('detection', {'id': d.id, 'status': 'accepted', 'entry_id': entryId})]);

Future<void> dismissDetection(Store s, Detection d) => s.write([('detection', {'id': d.id, 'status': 'dismissed'})]);
