// To confirm actions on the phone, offline (no server needed).

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/data/api.dart';
import 'package:tabula/data/db.dart';
import 'package:tabula/data/detections.dart';
import 'package:tabula/data/store.dart';

Map<String, dynamic> _detection(String id, {String? match}) => {
      'id': id, 'source': 'email', 'source_ref': 'raw-$id', 'source_account': 'me@gmail.com',
      'sender': 'alerts@hdfcbank.net', 'snippet': 'Rs.450.00 debited', 'rule_id': 'hdfc', 'direction': 'expense',
      'amount': 45000, 'currency': 'INR', 'account_id': 'acc-hdfc', 'last4': '1234', 'merchant': 'Swiggy',
      'date': '2026-12-02', 'status': 'pending', 'entry_id': null, 'match_entry_id': match,
    };

void main() {
  late Store store;

  setUp(() async {
    store = Store(AppDb(NativeDatabase.memory()), Api()); // no token: sync is a no-op
    await store.load();
    await store.write([
      ('category', {'id': 'food', 'name': 'Food', 'direction': 'expense', 'keywords': ['swiggy'], 'archived': false, 'sort': 0}),
      ('account', {
        'id': 'acc-hdfc', 'name': 'HDFC', 'nickname': 'hdfc', 'kind': 'bank', 'currency': 'INR', 'opening_balance': 0,
        'colour': null, 'last4': '1234', 'archived': false, 'sort': 0,
      }),
      ('settings', {
        'id': 'main', 'base_currency': 'INR', 'grouping': 'indian', 'fy_start_month': 4,
        'default_account_id': null, 'onboarded': true,
      }),
    ]);
  });

  test('accept creates an entry with guessed category and links it', () async {
    await store.write([('detection', _detection('d1'))]);
    expect(pendingDetections(store), hasLength(1));
    await acceptDetection(store, store.detections.single);
    final e = store.entries.single;
    expect([e.amount, e.accountId, e.categoryId, e.merchant, e.source, e.date],
        [45000, 'acc-hdfc', 'food', 'Swiggy', 'email', '2026-12-02']);
    expect(store.detections.single.status, 'accepted');
    expect(store.detections.single.entryId, e.id);
    expect(pendingDetections(store), isEmpty);
  });

  test('same payment links to the existing entry without adding one', () async {
    final existing = (await store.write([
      ('entry', {
        'kind': 'expense', 'amount': 45000, 'currency': 'INR', 'base_amount': 45000, 'rate': '1', 'account_id': 'acc-hdfc',
        'to_account_id': null, 'category_id': 'food', 'note': 'swiggy', 'merchant': null,
        'date': '2026-12-02', 'tags': <String>[], 'source': 'quick_add',
      }),
    ])).first;
    await store.write([('detection', _detection('d2', match: existing['id'] as String))]);
    await linkDetection(store, store.detections.single, existing['id'] as String);
    expect(store.entries, hasLength(1));
    expect(store.detections.single.status, 'accepted');
  });

  test('dismiss leaves no entry', () async {
    await store.write([('detection', _detection('d3'))]);
    await dismissDetection(store, store.detections.single);
    expect(store.entries, isEmpty);
    expect(store.detections.single.status, 'dismissed');
  });
}
