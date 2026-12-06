// Dart copy of shared/src/syncpayload.ts: link to sync and tap to sync (docs/PRIVATE-MODE.md section 3).
// A bill, a trip's bills or a settlement travels as compact JSON → raw deflate → base64url. The receiver
// records it from its own side; ids get "m_" (or lose it on the way back), the server mirror's scheme, so a
// bill arriving by tap, link and server mirror is one record. Latest wins by `updated_at`.
// Pinned by spec/cases/syncpayload.json. Records are plain JSON maps (the store's raw form).

import 'dart:convert';
import 'dart:io' show ZLibDecoder, ZLibEncoder;

const syncTag = 'tabula-sync';

/// The other side's id for a record: "m_" added, or taken off when it already has it.
String syncId(String id) => id.startsWith('m_') ? id.substring(2) : 'm_$id';

// ---- Encoding ------------------------------------------------------------------------------------

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int>? _unb64(String s) {
  var t = s.trim().replaceAll('+', '-').replaceAll('/', '_').replaceAll('=', '');
  if (t.isEmpty || !RegExp(r'^[A-Za-z0-9_\-]+$').hasMatch(t)) return null;
  if (t.length % 4 == 1) return null;
  t = t.padRight(t.length + (4 - t.length % 4) % 4, '=');
  try {
    return base64Url.decode(t);
  } catch (_) {
    return null;
  }
}

/// Drops null and empty-string fields so the JSON stays small (like the TS copy).
Object? _compact(Object? v) => switch (v) {
      Map m => {
          for (final e in m.entries)
            if (e.value != null && e.value != '') e.key as String: _compact(e.value),
        },
      List l => [for (final x in l) _compact(x)],
      _ => v,
    };

/// Payload without compression (base64url of the JSON). Every decoder accepts it.
String encodeSyncPlain(Map<String, dynamic> payload) => _b64(utf8.encode(jsonEncode(_compact(payload))));

/// Compact JSON → raw deflate → base64url.
String encodeSync(Map<String, dynamic> payload) =>
    _b64(ZLibEncoder(raw: true, level: 9).convert(utf8.encode(jsonEncode(_compact(payload)))));

/// A payload when the JSON is one; null otherwise.
Map<String, dynamic>? parseSyncJson(String text) {
  try {
    final p = jsonDecode(text);
    if (p is! Map || p['t'] != syncTag || p['v'] != 1 || p['items'] is! List || p['from'] is! Map || p['from']['name'] is! String) return null;
    return p.cast<String, dynamic>();
  } catch (_) {
    return null;
  }
}

/// Reads an encoded payload (deflated or plain), or a whole link containing one. Null when it is not one.
Map<String, dynamic>? decodeSync(String encoded) {
  final bytes = _unb64(payloadFromLink(encoded) ?? encoded.trim());
  if (bytes == null || bytes.isEmpty) return null;
  if (bytes.first == 0x7b) {
    final plain = parseSyncJson(utf8.decode(bytes, allowMalformed: true));
    if (plain != null) return plain;
  }
  try {
    return parseSyncJson(utf8.decode(ZLibDecoder(raw: true).convert(bytes)));
  } catch (_) {
    return null;
  }
}

/// `https://<host>/s#<payload>`.
/// With no host (no server and no public link address set) the link is `tabula://s#<payload>`, which only opens
/// in Tabula.
String syncLink(String host, String encoded) =>
    host.trim().isEmpty ? 'tabula://s#$encoded' : '${host.trim().replaceAll(RegExp(r'/+$'), '')}/s#$encoded';

final _linkRe = RegExp(r'(?:https?://[^\s/#]+/s|tabula://s)/?#([A-Za-z0-9_\-]+)');

/// The payload part of a sync link (https://…/s#…, tabula://s#…) inside any text, or null.
String? payloadFromLink(String text) => _linkRe.firstMatch(text)?.group(1);

// ---- Building (sender side) -------------------------------------------------------------------------

Map<String, dynamic> _party(String name, String? email) => {'n': name, if (email != null && email.isNotEmpty) 'e': email};

String _maxAt(Iterable<String> xs) => xs.fold('', (a, b) => b.compareTo(a) > 0 ? b : a);

/// One split entry as a payload item (from my side: my share is marked as the sender's).
Map<String, dynamic> billItem(Map<String, dynamic> entry, List<Map<String, dynamic>> shares, List<Map<String, dynamic>> people,
    {String? myName, String? myEmail, String? tripName}) {
  final byId = {for (final p in people) p['id']: p};
  final own = shares.where((s) => s['entry_id'] == entry['id']).toList();
  final sh = <Map<String, dynamic>>[
    for (final s in own.where((s) => s['deleted'] != true))
      {
        'i': s['id'],
        ...(s['person_id'] != null
            ? _party((byId[s['person_id']]?['name'] as String?) ?? 'Friend', byId[s['person_id']]?['email'] as String?)
            : _party((myName == null || myName.isEmpty) ? 'Me' : myName, myEmail)),
        'o': s['owed'],
        'p': s['paid'],
        if (s['person_id'] == null) 'f': 1,
      },
  ];
  final byPaid = [...sh]..sort((a, b) => (b['p'] as num).compareTo(a['p'] as num));
  final payer = byPaid.firstOrNull;
  final merchant = entry['merchant'] as String?, note = entry['note'] as String?;
  return {
    'id': entry['id'],
    'u': _maxAt([entry['updated_at'] as String, for (final s in own) s['updated_at'] as String]),
    'd': entry['date'],
    'n': (merchant != null && merchant.isNotEmpty) ? merchant : (note != null && note.isNotEmpty) ? note : 'Shared bill',
    'a': entry['amount'],
    'c': entry['currency'],
    'sh': sh,
    if (payer != null && (payer['p'] as num) > 0) 'py': _party(payer['n'] as String, payer['e'] as String?),
    if (tripName != null && tripName.isNotEmpty) 'tr': tripName,
    if (entry['deleted'] == true) 'x': 1,
  };
}

/// One IOU (a settlement, a loan) with `person` as a payload item.
Map<String, dynamic> iouItem(Map<String, dynamic> iou, Map<String, dynamic> person, {String? tripName}) => {
      'k': 'i',
      'id': iou['id'],
      'u': iou['updated_at'],
      'd': iou['date'],
      'n': iou['note'],
      'a': iou['amount'],
      'c': iou['currency'],
      'ik': iou['kind'],
      'w': _party(person['name'] as String, person['email'] as String?),
      if (tripName != null && tripName.isNotEmpty) 'tr': tripName,
      if (iou['deleted'] == true) 'x': 1,
    };

Map<String, dynamic> syncPayload(String kind, {required String name, String? upi, String? email, required List<Map<String, dynamic>> items}) => {
      't': syncTag,
      'v': 1,
      'kind': kind,
      'from': {'name': name, if (upi != null && upi.isNotEmpty) 'upi': upi, if (email != null && email.isNotEmpty) 'email': email},
      'items': items,
    };

// ---- Applying (receiver side) -----------------------------------------------------------------------

/// The receiver's records (deleted ones included, so newer-wins sees tombstones).
class SyncBooks {
  final List<Map<String, dynamic>> people, entries, shares, ious, events;
  final String baseCurrency;

  /// Placeholder account for bills (only moves when I paid).
  final String? accountId;
  const SyncBooks({
    this.people = const [],
    this.entries = const [],
    this.shares = const [],
    this.ious = const [],
    this.events = const [],
    required this.baseCurrency,
    required this.accountId,
  });
}

class SyncItemResult {
  final String id, status, note, currency;
  final int amount;

  /// From my side: positive = they owe me, negative = I owe.
  final int net;
  const SyncItemResult(this.id, this.status, this.note, this.amount, this.currency, this.net);
  bool get changes => status == 'new' || status == 'update';
  Map<String, dynamic> toJson() => {'id': id, 'status': status, 'note': note, 'amount': amount, 'currency': currency, 'net': net};
}

typedef SyncChange = ({String entity, Map<String, dynamic> record});

class SyncApplyResult {
  /// Write with a fresh local clock: new friends and trips, retired mirror IOUs.
  final List<SyncChange> local = [];

  /// Merge with the `updated_at` they carry (newer wins): entries, shares, IOUs.
  final List<SyncChange> merge = [];
  final List<SyncItemResult> items = [];

  /// Set when it is unclear which participant is me: the names to choose from. Nothing is applied then.
  List<String>? needMe;

  Map<String, dynamic> toJson() => {
        'local': [for (final c in local) {'entity': c.entity, 'record': c.record}],
        'merge': [for (final c in merge) {'entity': c.entity, 'record': c.record}],
        'items': [for (final i in items) i.toJson()],
        if (needMe != null) 'needMe': needMe,
      };
}

const _invert = {
  'lent': 'borrowed',
  'borrowed': 'lent',
  'settle_received': 'settle_paid',
  'settle_paid': 'settle_received',
  'forgave': 'forgiven',
  'forgiven': 'forgave',
};

String _low(Object? s) => '${s ?? ''}'.trim().toLowerCase();

bool _sameParty(Map a, String? name, String? email) =>
    (email != null && email.isNotEmpty && a['e'] != null && _low(a['e']) == _low(email)) || (name != null && name.isNotEmpty && _low(a['n']) == _low(name));

List<Map> _others(Map<String, dynamic> payload) => [
      for (final it in (payload['items'] as List).cast<Map>())
        if (it['k'] == 'i') it['w'] as Map else ...[for (final s in (it['sh'] as List).cast<Map>()) if (s['f'] != 1) s],
    ];

/// Which participant is me: by email, then name, then the only one left. Null = ask; 'none' = nobody but the sender.
Object? findMe(Map<String, dynamic> payload, List<Map<String, dynamic>> people, {String? myName, String? myEmail, String? meName}) {
  final unique = <String, Map>{};
  for (final o in _others(payload)) {
    unique.putIfAbsent(_low(o['n']), () => o);
  }
  final list = unique.values.toList();
  if (list.isEmpty) return 'none';
  if (meName != null && meName.isNotEmpty) return list.where((o) => _low(o['n']) == _low(meName)).firstOrNull ?? {'n': meName};
  if (myEmail != null && myEmail.isNotEmpty) {
    final m = list.where((o) => o['e'] != null && _low(o['e']) == _low(myEmail)).firstOrNull;
    if (m != null) return m;
  }
  if (myName != null && myName.isNotEmpty) {
    final m = list.where((o) => _low(o['n']) == _low(myName)).firstOrNull;
    if (m != null) return m;
  }
  if (list.length == 1) return list.first;
  final strangers = list
      .where((o) => !people.any((p) => p['deleted'] != true && ((o['e'] != null && _low(p['email']) == _low(o['e'])) || _low(p['name']) == _low(o['n']))))
      .toList();
  return strangers.length == 1 ? strangers.first : null;
}

/// What receiving `payload` changes in `books`. Pure: the caller writes `local` and merges `merge`.
SyncApplyResult applySync(Map<String, dynamic> payload, SyncBooks books,
    {String? myName, String? myEmail, String? meName, required String Function() newId}) {
  final out = SyncApplyResult();
  final meParty = findMe(payload, books.people, myName: myName, myEmail: myEmail, meName: meName);
  if (meParty == null) {
    out.needMe = {for (final o in _others(payload)) o['n'] as String}.toList();
    return out;
  }
  bool isMe(Map p) =>
      meParty is Map &&
      (_sameParty(p, meParty['n'] as String?, meParty['e'] as String?) ||
          (myEmail != null && myEmail.isNotEmpty && p['e'] != null && _low(p['e']) == _low(myEmail)));

  final from = (payload['from'] as Map).cast<String, dynamic>();
  final upi = from['upi'] as String?;
  final people = [for (final p in books.people) if (p['deleted'] != true) Map<String, dynamic>.from(p)];
  String personFor(Map p, [String? upiId]) {
    final email = p['e'] as String?;
    final found = (email != null ? people.where((x) => _low(x['email']) == _low(email)).firstOrNull : null) ??
        people.where((x) => _low(x['name']) == _low(p['n'])).firstOrNull;
    if (found != null) {
      if (upiId != null && upiId.isNotEmpty && (found['upi_id'] == null || found['upi_id'] == '')) {
        found['upi_id'] = upiId;
        out.local.add((entity: 'person', record: Map<String, dynamic>.from(found)));
      }
      return found['id'] as String;
    }
    final name = '${p['n'] ?? ''}'.trim();
    final rec = <String, dynamic>{
      'id': newId(),
      'name': name.isEmpty ? 'Friend' : name,
      'email': email == null ? null : _low(email),
      'upi_id': upiId,
      'archived': false,
    };
    people.add(rec);
    out.local.add((entity: 'person', record: rec));
    return rec['id'] as String;
  }

  final sender = _party(from['name'] as String, from['email'] as String?);
  final items = (payload['items'] as List).cast<Map>();
  final events = [for (final e in books.events) if (e['deleted'] != true) e];
  String? tripFor(String? name, Map it, List<String> members) {
    if (name == null || name.isEmpty) return null;
    final found = events.where((e) => _low(e['name']) == _low(name)).firstOrNull;
    if (found != null) return found['id'] as String;
    final dates = [for (final x in items) if (x['tr'] != null && _low(x['tr']) == _low(name)) x['d'] as String]..sort();
    final rec = <String, dynamic>{
      'id': newId(), 'name': name.trim(), 'kind': 'trip', 'start': dates.firstOrNull ?? it['d'], 'end': null, 'budget': null,
      'currency': it['c'], 'member_ids': members, 'trip_rate': null, 'colour': '#2F3E6B', 'settled': false, 'archived': false,
    };
    events.add(rec);
    out.local.add((entity: 'event', record: rec));
    return rec['id'] as String;
  }

  void result(Map it, String status, int net) =>
      out.items.add(SyncItemResult(syncId(it['id'] as String), status, it['n'] as String? ?? '', (it['a'] as num).toInt(), it['c'] as String, net));

  for (final it in items) {
    final id = syncId(it['id'] as String);
    final u = it['u'] as String;
    final gone = it['x'] == 1;
    final amount = (it['a'] as num).toInt();
    if (it['k'] == 'i') {
      final kind = _invert[it['ik']]!;
      // My side of it: lent / settle_paid / forgiven mean they owe me more (or I owe less).
      final net = const {'lent', 'settle_paid', 'forgiven'}.contains(kind) ? amount : -amount;
      final cur = books.ious.where((x) => x['id'] == id).firstOrNull;
      if (cur != null && (cur['updated_at'] as String).compareTo(u) >= 0) {
        result(it, cur['updated_at'] == u ? 'same' : 'older', net);
        continue;
      }
      // Only settlements between the sender and me are mine to record.
      if ((cur == null && gone) || !isMe(it['w'] as Map)) {
        result(it, 'skip', net);
        continue;
      }
      final personId = personFor(sender, upi);
      final eventId = it['tr'] != null ? tripFor(it['tr'] as String, it, [personId]) : cur?['event_id'];
      out.merge.add((
        entity: 'iou',
        record: {
          ...?cur, 'id': id, 'updated_at': u, 'deleted': gone, 'person_id': personId, 'kind': kind, 'amount': amount, 'currency': it['c'],
          'date': it['d'], 'note': it['n'], 'account_id': cur?['account_id'], 'event_id': eventId,
        },
      ));
      result(it, cur == null ? 'new' : 'update', net);
      continue;
    }

    final sh = (it['sh'] as List).cast<Map>();
    final mine = sh.where((s) => s['f'] != 1 && isMe(s)).firstOrNull;
    final net = mine == null ? 0 : (mine['p'] as num).toInt() - (mine['o'] as num).toInt();
    final cur = books.entries.where((x) => x['id'] == id).firstOrNull;
    if (cur != null && (cur['updated_at'] as String).compareTo(u) >= 0) {
      result(it, cur['updated_at'] == u ? 'same' : 'older', net);
      continue;
    }
    if (mine == null || books.accountId == null || (cur == null && gone)) {
      result(it, 'skip', net);
      continue;
    }
    // Everyone else on the bill becomes (or is) a friend; the sender too.
    final ids = <Map, String?>{};
    for (final s in sh) {
      ids[s] = identical(s, mine)
          ? null
          : s['f'] == 1
              ? personFor({'n': (s['n'] as String?)?.isNotEmpty == true ? s['n'] : sender['n'], 'e': s['e'] ?? sender['e']}, upi)
              : personFor(s);
    }
    final byPaid = [...sh]..sort((a, b) => (b['p'] as num).compareTo(a['p'] as num));
    final payerShare = byPaid.firstOrNull;
    final paidBy = (mine['p'] as num) > 0 || payerShare == null || (payerShare['p'] as num) == 0 ? null : ids[payerShare];
    final members = {for (final v in ids.values) ?v}.toList();
    final eventId = it['tr'] != null ? tripFor(it['tr'] as String, it, members) : cur?['event_id'];
    final sameMoney = cur != null && cur['amount'] == amount && cur['currency'] == it['c'];
    final base = it['c'] == books.baseCurrency;
    out.merge.add((
      entity: 'entry',
      record: {
        'kind': 'expense', 'category_id': null, 'merchant': null, 'tags': <String>[], 'source': 'import',
        ...?cur,
        'id': id, 'updated_at': u, 'deleted': gone, 'amount': amount, 'currency': it['c'],
        'base_amount': sameMoney ? cur['base_amount'] : (base ? amount : 0),
        'rate': sameMoney ? cur['rate'] : (base ? '1' : '0'),
        'account_id': cur?['account_id'] ?? books.accountId, 'note': it['n'], 'date': it['d'], 'event_id': eventId,
        'just_me': eventId != null ? false : null, 'paid_by': paidBy,
      },
    ));
    final keep = <String>{};
    for (final s in sh) {
      final sid = syncId(s['i'] as String);
      keep.add(sid);
      out.merge.add((
        entity: 'share',
        record: {'id': sid, 'updated_at': u, 'deleted': gone, 'entry_id': id, 'person_id': ids[s], 'owed': s['o'], 'paid': s['p']},
      ));
      // The server's friend mirror may have written this bill as an IOU (m_<share id>): one record, not two.
      final mirror = books.ious.where((x) => x['id'] == sid && x['deleted'] != true).firstOrNull;
      if (mirror != null) out.local.add((entity: 'iou', record: {...mirror, 'deleted': true}));
    }
    for (final s in books.shares) {
      if (s['entry_id'] == id && s['deleted'] != true && !keep.contains(s['id'])) {
        out.merge.add((entity: 'share', record: {...s, 'updated_at': u, 'deleted': true}));
      }
    }
    result(it, cur == null ? 'new' : 'update', net);
  }
  return out;
}

/// Net from my side per currency over the items that would change: positive = they owe me.
Map<String, int> syncNet(List<SyncItemResult> items) {
  final out = <String, int>{};
  for (final i in items) {
    if (i.changes) out[i.currency] = (out[i.currency] ?? 0) + i.net;
  }
  return out;
}
