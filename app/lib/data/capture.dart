// Automatic capture: transaction-like SMS and payment-app notifications go to the server raw; the
// server reads them with rules/ and puts payments in To confirm. Nothing else leaves the phone.
// In private mode (store.localOnly) the phone reads them itself (inbound.dart) and nothing leaves it.

import 'dart:convert';

import '../native/bridge.dart';
import 'api.dart';
import 'db.dart';
import 'inbound.dart';
import 'store.dart';

class Capture {
  final NativeBridge native;
  final Api api;
  final AppDb db;
  final Store? store;
  bool _running = false;
  Capture(this.native, this.api, this.db, [this.store]);

  bool get _local => store?.localOnly == true;

  Future<bool> get smsOn async => await db.getMeta('capture.sms') == '1';
  Future<bool> get notificationsOn async => await db.getMeta('capture.notifications') == '1';

  Future<void> setSms(bool on) async {
    if (on && await native.smsStatus() != 'granted' && await native.requestSms() != 'granted') return;
    await db.setMeta('capture.sms', on ? '1' : null);
    // First time: look back 30 days.
    if (on && await db.getMeta('capture.smsCursor') == null) {
      await db.setMeta('capture.smsCursor', '${DateTime.now().subtract(const Duration(days: 30)).millisecondsSinceEpoch}');
    }
  }

  Future<void> setNotifications(bool on) async {
    if (on && !await native.notificationStatus()) await native.openNotificationSettings();
    await db.setMeta('capture.notifications', on ? '1' : null);
  }

  /// Reads new messages and uploads them (or reads them here in private mode). Returns how many were handled.
  Future<int> run() async {
    if (_running || (!_local && api.token == null)) return 0;
    _running = true;
    try {
      final messages = <Map<String, dynamic>>[];
      var cursor = int.tryParse(await db.getMeta('capture.smsCursor') ?? '') ?? 0;
      if (await smsOn) {
        for (final m in await native.readSms(cursor)) {
          messages.add({
            'source': 'sms', 'source_account': 'phone', 'external_id': 'sms:${m.id}:${m.date}', 'sender': m.address,
            'body': m.body, 'received_at': m.date,
          });
          if (m.date > cursor) cursor = m.date;
        }
      }
      if (await notificationsOn) {
        for (final n in await native.drainNotifications()) {
          messages.add({
            'source': 'notification', 'source_account': n.package, 'external_id': 'n:${n.key}:${n.postedAt}', 'sender': n.package,
            'title': n.title, 'body': n.text, 'received_at': n.postedAt,
          });
        }
      }
      // Notifications are drained already, so unsent ones wait in the local queue until an upload works.
      final pending = [...await _pending(), ...messages];
      if (pending.isEmpty) return 0;
      await db.setMeta('capture.pending', jsonEncode(pending));
      await db.setMeta('capture.smsCursor', '$cursor');
      if (_local) {
        await readLocally(store!, db, pending);
      } else {
        for (var i = 0; i < pending.length; i += 400) {
          await api.call('/inbound/messages', body: {'messages': pending.sublist(i, (i + 400).clamp(0, pending.length))});
        }
      }
      await db.setMeta('capture.pending', null);
      return pending.length;
    } on ApiError {
      return 0;
    } finally {
      _running = false;
    }
  }

  Future<List<Map<String, dynamic>>> _pending() async {
    final s = await db.getMeta('capture.pending');
    if (s == null) return [];
    return [for (final m in jsonDecode(s) as List) (m as Map).cast<String, dynamic>()];
  }
}
