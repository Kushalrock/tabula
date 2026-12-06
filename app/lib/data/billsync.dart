// Link to sync and tap to sync on the phone (docs/PRIVATE-MODE.md section 3): builds payloads from this
// phone's records and applies payloads from friends. The rules live in lib/shared/syncpayload.dart (pinned
// with the TypeScript copy by spec/cases/syncpayload.json). Works the same in private and server mode.

import 'dart:convert';

import '../shared/money.dart';
import '../shared/syncpayload.dart';
import 'api.dart';
import 'db.dart';
import 'ids.dart';
import 'session.dart';
import 'store.dart';

class BillSync {
  final Store store;
  final Session session;
  final Api api;
  final AppDb db;
  BillSync(this.store, this.session, this.api, this.db);

  /// Where links point: the server in server mode, else the public page host (Settings).
  String get host => !session.private && (api.baseUrl ?? '').isNotEmpty ? api.baseUrl! : session.syncHost;

  /// The name friends see; from the email when not set.
  String get myName {
    final set = session.myName;
    if (set != null && set.isNotEmpty) return set;
    final n = (session.email ?? '').split('@').first.split(RegExp(r'[._+-]')).first;
    return n.isEmpty ? 'Me' : n[0].toUpperCase() + n.substring(1);
  }

  Map<String, dynamic>? _raw(String entity, String? id) => store.raw(entity, id);
  List<Map<String, dynamic>> get _people => store.rawAll('person');

  Map<String, dynamic> _payload(String kind, List<Map<String, dynamic>> items) =>
      syncPayload(kind, name: myName, upi: store.settings?.upiId, email: session.email, items: items);

  Map<String, dynamic>? _bill(String entryId) {
    final e = _raw('entry', entryId);
    if (e == null) return null;
    final shares = store.rawAll('share').where((s) => s['entry_id'] == entryId).toList();
    if (!shares.any((s) => s['person_id'] != null)) return null;
    final trip = _raw('event', e['event_id'] as String?)?['name'] as String?;
    return billItem(e, shares, _people, myName: myName, myEmail: session.email, tripName: trip);
  }

  /// One bill (a delete when the entry is gone). Null when it is not split with anyone.
  Map<String, dynamic>? forEntry(String entryId) {
    final item = _bill(entryId);
    if (item == null) return null;
    return _payload(item['x'] == 1 ? 'delete' : 'bill', [item]);
  }

  /// Every split bill and settlement in a trip.
  Map<String, dynamic>? forTrip(String eventId) {
    final ev = _raw('event', eventId);
    final ids = {for (final e in store.rawAll('entry')) if (e['event_id'] == eventId && (e['deleted'] != true || _sent.contains(e['id']))) e['id'] as String};
    final items = [for (final id in ids) ?_bill(id)];
    for (final i in store.rawAll('iou')) {
      if (i['event_id'] != eventId || (i['deleted'] == true && !_sent.contains(i['id']))) continue;
      final p = _raw('person', i['person_id'] as String?);
      if (p != null) items.add(iouItem(i, p, tripName: ev?['name'] as String?));
    }
    return items.isEmpty ? null : _payload('trip', items);
  }

  /// Everything shared with one friend: bills you both are on, and IOUs and settlements with them.
  Map<String, dynamic>? forPerson(String personId) {
    final ids = {
      for (final s in store.rawAll('share'))
        if (s['person_id'] == personId && s['deleted'] != true) s['entry_id'] as String,
    };
    final items = <Map<String, dynamic>>[
      for (final id in ids)
        if (_raw('entry', id) case final e? when e['deleted'] != true || _sent.contains(id)) ?_bill(id),
    ];
    final p = _raw('person', personId);
    for (final i in store.rawAll('iou')) {
      if (i['person_id'] != personId || p == null || (i['deleted'] == true && !_sent.contains(i['id']))) continue;
      items.add(iouItem(i, p, tripName: _raw('event', i['event_id'] as String?)?['name'] as String?));
    }
    return items.isEmpty ? null : _payload(items.length == 1 && items.first['k'] == 'i' ? 'settle' : 'bill', items);
  }

  /// Settlements or loans just written.
  Map<String, dynamic>? forIous(List<String> iouIds) {
    final items = <Map<String, dynamic>>[];
    for (final id in iouIds) {
      final i = _raw('iou', id);
      final p = _raw('person', i?['person_id'] as String?);
      if (i != null && p != null) items.add(iouItem(i, p, tripName: _raw('event', i['event_id'] as String?)?['name'] as String?));
    }
    return items.isEmpty ? null : _payload('settle', items);
  }

  String link(Map<String, dynamic> payload) => syncLink(host, encodeSync(payload));

  /// The message that goes with a link: what it is, then the link.
  String shareText(Map<String, dynamic> payload) => '${describeSend(payload)}\nOpen in Tabula: ${link(payload)}';

  /// "Goa dinner · ₹8,277", "Goa · 5 bills", "Settled up · ₹2,759".
  String describeSend(Map<String, dynamic> payload) {
    final items = (payload['items'] as List).cast<Map>();
    if (items.isEmpty) return 'Nothing to send';
    final first = items.first;
    if (items.length == 1) {
      final money = formatMoney((first['a'] as num).toInt(), first['c'] as String, minor: MinorMode.never);
      return '${first['x'] == 1 ? 'Deleted: ' : ''}${first['n']} · $money';
    }
    final trip = first['tr'] as String?;
    final bills = items.where((i) => i['k'] != 'i').length;
    final rest = items.length - bills;
    final parts = [if (bills > 0) '$bills ${bills == 1 ? 'bill' : 'bills'}', if (rest > 0) '$rest ${rest == 1 ? 'settlement' : 'settlements'}'];
    return '${trip ?? 'Shared with you'} · ${parts.join(', ')}';
  }

  // ---- Receiving -------------------------------------------------------------------------------

  String? get _accountId {
    final s = store.settings;
    final accounts = store.accounts;
    return s?.defaultAccountId ?? accounts.where((a) => a.kind == 'cash').firstOrNull?.id ?? accounts.firstOrNull?.id;
  }

  /// What receiving `payload` would change. `needMe` set = ask which participant is me first.
  SyncApplyResult preview(Map<String, dynamic> payload, {String? meName}) => applySync(
        payload,
        SyncBooks(
          people: store.rawAll('person'),
          entries: store.rawAll('entry'),
          shares: store.rawAll('share'),
          ious: store.rawAll('iou'),
          events: store.rawAll('event'),
          baseCurrency: store.settings?.baseCurrency ?? 'INR',
          accountId: _accountId,
        ),
        myName: session.myName,
        myEmail: session.email,
        meName: meName,
        newId: newId,
      );

  /// Writes a preview: new friends and trips with this phone's clock, bills and IOUs with the sender's
  /// `updated_at` (newer wins, so receiving twice changes nothing).
  Future<void> apply(SyncApplyResult r) async {
    if (r.local.isNotEmpty) await store.write([for (final c in r.local) (c.entity, c.record)]);
    final merge = <String, List<Map<String, dynamic>>>{};
    for (final c in r.merge) {
      (merge[c.entity] ??= []).add(c.record);
    }
    if (merge.isNotEmpty) await store.merge(merge, repull: false);
    await _remember(r.items.where((i) => i.changes).map((i) => i.id));
  }

  // ---- Bills shared with friends ------------------------------------------------------------------

  Set<String> _sent = {};
  bool _loaded = false;

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    final raw = await db.getMeta('sync.sent');
    if (raw != null) _sent = {...(jsonDecode(raw) as List).cast<String>()};
  }

  Future<void> _remember(Iterable<String> ids) async {
    await load();
    _sent.addAll(ids);
    final list = _sent.toList();
    if (list.length > 2000) _sent = list.sublist(list.length - 2000).toSet();
    await db.setMeta('sync.sent', jsonEncode(_sent.toList()));
  }

  /// Marks what a payload carries as sent, so a later edit offers "Send update".
  Future<void> markSent(Map<String, dynamic> payload) => _remember([for (final i in (payload['items'] as List).cast<Map>()) i['id'] as String]);

  /// Did this bill come from a friend or go to one by link or tap?
  Future<bool> wasShared(String id) async {
    await load();
    return id.startsWith('m_') || _sent.contains(id);
  }
}
