// Private mode: the phone reads captured SMS and notifications itself with the Dart copy of the server's
// reader (lib/shared/inbound) and writes `detection` records to the local store; To confirm works as usual.
// In server mode capture uploads raw messages instead (capture.dart).

import 'dart:convert';

import '../shared/inbound/read.dart';
import 'db.dart';
import 'store.dart';

/// Stable id for a message (the server's raw_messages key: source, source_account, external_id).
String rawMessageId(String source, String sourceAccount, String externalId) {
  int fnv(String s, int seed) {
    var h = seed;
    for (final c in utf8.encode(s)) {
      h ^= c;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  final key = '$source|$sourceAccount|$externalId';
  String hex(int v) => v.toRadixString(16).padLeft(8, '0');
  return 'p${hex(fnv(key, 0x811c9dc5))}${hex(fnv(key, 0x050c5d1f))}';
}

String _cut(Object? v, int n) {
  final s = v?.toString() ?? '';
  return s.length > n ? s.substring(0, n) : s;
}

const _seenKey = 'inbound.seen';
const _seenMax = 3000;

/// Reads captured messages (the upload shape: source, source_account, external_id, sender, title, body,
/// received_at in ms) into detections. Messages already read are skipped. Returns counts like the server.
Future<Map<String, int>> readLocally(Store s, AppDb db, List<Map<String, dynamic>> messages) async {
  final counts = {'detected': 0, 'ignored': 0, 'known': 0, 'duplicate': 0};
  final seen = [for (final x in jsonDecode(await db.getMeta(_seenKey) ?? '[]') as List) x as String];
  final seenSet = seen.toSet();
  for (final m in messages) {
    final source = m['source'] == 'notification' ? 'notification' : m['source'] == 'sms' ? 'sms' : null;
    final at = m['received_at'];
    if (source == null || m['body'] is! String || m['external_id'] is! String || at is! num) continue;
    final sourceAccount = _cut(m['source_account'] ?? 'phone', 120);
    final id = rawMessageId(source, sourceAccount, _cut(m['external_id'], 200));
    if (!seenSet.add(id)) {
      counts['duplicate'] = counts['duplicate']! + 1;
      continue;
    }
    seen.add(id);
    final raw = RawMessage(
      id: id,
      source: source,
      sourceAccount: sourceAccount,
      sender: _cut(m['sender'], 200),
      subject: _cut(m['title'], 300),
      body: _cut(m['body'], 5000),
      receivedAt: DateTime.fromMillisecondsSinceEpoch(at.toInt(), isUtc: true),
    );
    final out = readMessage(raw, contextOf(s));
    if (out.writes.isNotEmpty) await s.write([for (final w in out.writes) ('detection', w)]);
    final k = switch (out.outcome) { 'detected' => 'detected', 'known-payment' => 'known', _ => 'ignored' };
    counts[k] = counts[k]! + 1;
  }
  await db.setMeta(_seenKey, jsonEncode(seen.length > _seenMax ? seen.sublist(seen.length - _seenMax) : seen));
  return counts;
}

/// The phone's records in the shape the reader takes (live ones only; the time zone is the phone's).
ReadContext contextOf(Store s) => ReadContext(
      accounts: [for (final a in s.accounts) {'id': a.id, 'last4': a.last4, 'kind': a.kind}],
      detections: [for (final d in s.detections) s.raw('detection', d.id)!],
      merchantRules: [for (final r in s.merchantRules) {'pattern': r.pattern, 'name': r.name, 'category_id': r.categoryId}],
      people: [for (final p in s.people) {'name': p.name, 'upi_id': p.upiId}],
      entries: [for (final e in s.entries) {'id': e.id, 'date': e.date, 'account_id': e.accountId, 'amount': e.amount, 'currency': e.currency}],
    );
