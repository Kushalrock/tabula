// Dart copy of server/src/inbound/read.ts: reads one message into a detection without touching the store.
// app/lib/data/inbound.dart feeds it the phone's records in private mode and writes the result.
// Pinned by spec/cases/inbound.json.

import '../dates.dart';
import '../js.dart';
import 'rules.dart';
import 'text.dart';

class RawMessage {
  final String id;
  final String source;
  final String sourceAccount;
  final String sender;
  final String subject;
  final String body;
  final DateTime receivedAt;
  const RawMessage({
    required this.id,
    required this.source,
    required this.sourceAccount,
    required this.sender,
    required this.subject,
    required this.body,
    required this.receivedAt,
  });
}

/// The user's records as plain JSON maps (field names as stored). Deleted and archived ones are skipped.
class ReadContext {
  /// Accounts: id, last4, kind.
  final List<Map<String, dynamic>> accounts;
  final List<Map<String, dynamic>> detections;

  /// Learned clean-up rules: pattern, name, category_id.
  final List<Map<String, dynamic>> merchantRules;

  /// Friends: name, upi_id.
  final List<Map<String, dynamic>> people;

  /// Entries: id, date, account_id, amount, currency.
  final List<Map<String, dynamic>> entries;

  /// Money time zone (IANA name); the phone's own when null.
  final String? tz;
  const ReadContext({
    this.accounts = const [],
    this.detections = const [],
    this.merchantRules = const [],
    this.people = const [],
    this.entries = const [],
    this.tz,
  });
}

class ReadResult {
  /// "ignored", "known-payment" or "detected".
  final String outcome;
  final String? rule;

  /// Detection records to write (whole records).
  final List<Map<String, dynamic>> writes;
  const ReadResult(this.outcome, this.rule, this.writes);
  Map<String, Object?> toJson() => {
        'outcome': outcome,
        'rule': rule,
        'writes': [for (final w in writes) {'entity': 'detection', 'record': w}],
      };
}

bool _blank(Object? v) => v == null || v == '' || v == false;

List<Map<String, dynamic>> _live(List<Map<String, dynamic>> l) => l.where((x) => x['deleted'] != true && x['archived'] != true).toList();

int _daysApart(String a, String b) => daysBetween(a, b).abs();

final _refund = RegExp(r'\brefund|reversal|reversed|cashback\b');
final _cardBill = RegExp(r'credit card (?:bill|payment)|card payment|towards your card');
final _spaces = RegExp(r'\s+');

/// Reads one message against the user's records: ignore it, call it a known payment, or detect it.
ReadResult readMessage(RawMessage raw, ReadContext ctx, [Rules? rules]) {
  final text = '${raw.subject}\n${raw.body}';
  final parsed = parseMessage(raw.source, raw.sender, text, rules);
  if (parsed == null) return const ReadResult('ignored', null, []);
  final date = dayOf(raw.receivedAt, ctx.tz);
  final rawId = raw.id;

  final accounts = _live(ctx.accounts);
  final String? accountId =
      parsed.last4 != null ? (accounts.where((a) => a['last4'] == parsed.last4).firstOrNull?['id'] as String?) : null;
  final account = accounts.where((a) => a['id'] == accountId).firstOrNull;

  // The same payment seen from another source (SMS + notification) is one detection, not two.
  final recent = _live(ctx.detections)
      .where((d) => d['amount'] == parsed.amount && d['currency'] == parsed.currency && d['source_ref'] != rawId)
      .toList();
  final near = recent.where((d) => _daysApart(d['date'] as String, date) <= 2).toList();
  final twin = near
      .where((d) => d['direction'] == parsed.direction && (_blank(d['last4']) || _blank(parsed.last4) || d['last4'] == parsed.last4))
      .firstOrNull;
  if (twin != null) return ReadResult('known-payment', parsed.rule, const []);

  // Money leaving one of my accounts and arriving in another is one transfer (or a card bill payment).
  final other = near
      .where((d) =>
          d['direction'] != parsed.direction &&
          d['status'] == 'pending' &&
          !_blank(d['account_id']) &&
          !_blank(accountId) &&
          d['account_id'] != accountId)
      .firstOrNull;
  if (other != null) {
    final from = parsed.direction == 'expense' ? accountId! : other['account_id'] as String;
    final to = parsed.direction == 'expense' ? other['account_id'] as String : accountId!;
    final toKind = accounts.where((a) => a['id'] == to).firstOrNull?['kind'];
    return ReadResult('known-payment', parsed.rule, [
      {
        ...other,
        'account_id': from,
        'to_account_id': to,
        'suggested_kind': toKind == 'credit_card' ? 'card_payment' : 'transfer',
        'pair_id': 'd_$rawId',
      },
    ]);
  }

  // Learned clean-up rules (from corrections) rename the merchant and pick the category.
  final hay = '${parsed.merchant ?? ''} $text'.toLowerCase();
  final matching = sortStable(
    _live(ctx.merchantRules).where((r) => !_blank(r['pattern']) && hay.contains((r['pattern'] as String).toLowerCase())).toList(),
    (a, b) => (b['pattern'] as String).length - (a['pattern'] as String).length,
  );
  final rule = matching.firstOrNull;

  String? suggested;
  String? toAccount;
  final lower = text.toLowerCase();
  if (parsed.direction == 'income' && _refund.hasMatch(lower)) suggested = 'refund';
  if (parsed.direction == 'income' && account?['kind'] == 'credit_card') {
    suggested = 'card_payment';
    toAccount = account!['id'] as String;
  }
  if (parsed.direction == 'expense' && _cardBill.hasMatch(lower)) {
    final card = accounts
        .where((a) => a['kind'] == 'credit_card' && !_blank(a['last4']) && lower.contains(a['last4'] as String))
        .firstOrNull;
    if (card != null) {
      suggested = 'card_payment';
      toAccount = card['id'] as String;
    }
  }
  if (parsed.direction == 'income' && suggested == null) {
    final from = (parsed.merchant ?? '').toLowerCase();
    final friend = _live(ctx.people).any((p) {
      final upi = p['upi_id'] as String?;
      final name = (p['name'] as String?) ?? '';
      return (!_blank(upi) && lower.contains(upi!.toLowerCase())) || (name.length > 2 && from.contains(name.toLowerCase().split(' ')[0]));
    });
    if (friend) suggested = 'settlement';
  }

  // An entry already written by hand for this payment is shown alongside, so accepting doesn't double count.
  final match = _live(ctx.entries)
      .where((e) =>
          e['amount'] == parsed.amount &&
          e['currency'] == parsed.currency &&
          _daysApart(e['date'] as String, date) <= 2 &&
          (_blank(accountId) || e['account_id'] == accountId))
      .firstOrNull;

  var snippet = '${raw.subject.isNotEmpty ? '${raw.subject} — ' : ''}${raw.body}'.replaceAll(_spaces, ' ');
  if (snippet.length > 280) snippet = snippet.substring(0, 280);
  return ReadResult('detected', parsed.rule, [
    {
      'id': 'd_$rawId',
      'source': raw.source,
      'source_ref': rawId,
      'source_account': raw.sourceAccount,
      'sender': raw.sender,
      'snippet': snippet,
      'rule_id': parsed.rule,
      'direction': parsed.direction,
      'amount': parsed.amount,
      'currency': parsed.currency,
      'account_id': suggested == 'card_payment' && toAccount == accountId ? null : accountId,
      'last4': parsed.last4,
      'merchant': rule?['name'] ?? parsed.merchant,
      'date': date,
      'status': 'pending',
      'entry_id': null,
      'match_entry_id': match?['id'],
      'suggested_kind': suggested,
      'to_account_id': toAccount,
      'category_id': rule?['category_id'],
      'pair_id': null,
    },
  ]);
}
