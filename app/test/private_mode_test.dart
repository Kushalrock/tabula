// Private mode on the phone, offline: reading captured messages into To confirm, the local daily jobs, and
// the assistant's figures.

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/data/api.dart';
import 'package:tabula/data/assistant.dart';
import 'package:tabula/data/db.dart';
import 'package:tabula/data/inbound.dart';
import 'package:tabula/data/jobs.dart';
import 'package:tabula/data/store.dart';

Map<String, dynamic> _account(String id, String last4, [String kind = 'bank']) => {
      'id': id, 'name': id.toUpperCase(), 'kind': kind, 'currency': 'INR', 'opening_balance': 0, 'last4': last4, 'archived': false, 'sort': 0,
    };

Map<String, dynamic> _entry(String id, String date, int amount, String merchant, {String? forKind}) => {
      'id': id, 'kind': 'expense', 'amount': amount, 'currency': 'INR', 'base_amount': amount, 'rate': '1', 'account_id': 'hdfc',
      'note': merchant, 'merchant': merchant, 'date': date, 'tags': <String>[], 'source': 'sms', 'for_kind': forKind,
    };

Map<String, dynamic> _sms(String id, String sender, String body, String at) => {
      'source': 'sms', 'source_account': 'phone', 'external_id': id, 'sender': sender, 'body': body,
      'received_at': DateTime.parse(at).millisecondsSinceEpoch,
    };

void main() {
  late AppDb db;
  late Store store;

  setUp(() async {
    db = AppDb(NativeDatabase.memory());
    store = Store(db, Api())..localOnly = true;
    await store.load();
    await store.write([
      ('account', _account('hdfc', '1234')),
      ('account', _account('sbi', '5678')),
      ('settings', {'id': 'main', 'base_currency': 'INR', 'grouping': 'indian', 'fy_start_month': 4, 'onboarded': true}),
    ]);
  });

  test('messages are read on the phone; repeats are skipped; both sides of a transfer become one', () async {
    final first = await readLocally(store, db, [
      _sms('s1', 'VM-HDFCBK', 'Rs.450.00 debited from a/c **1234 to VPA swiggy@icici SWIGGY LTD on 02-12-26', '2026-12-02T10:00:00Z'),
      _sms('s2', 'VM-HDFCBK', 'Rs.25,000.00 debited from a/c **1234 on 02-12-26 NEFT to own a/c', '2026-12-02T10:00:00Z'),
      _sms('s3', 'SBIINB', 'Your A/c X5678 credited by Rs.25,000.00 on 02Dec26 transfer from ARJUN Ref No 1', '2026-12-02T10:01:00Z'),
      _sms('s4', 'VM-HDFCBK', 'Your OTP is 123456 for Rs 10', '2026-12-02T10:01:00Z'),
    ]);
    expect(first, {'detected': 2, 'ignored': 1, 'known': 1, 'duplicate': 0});
    final again = await readLocally(store, db, [_sms('s1', 'VM-HDFCBK', 'dup', '2026-12-02T10:00:00Z')]);
    expect(again['duplicate'], 1);
    expect(store.detections, hasLength(2));
    final transfer = store.detections.firstWhere((d) => d.amount == 2500000);
    expect([transfer.suggestedKind, transfer.accountId, transfer.toAccountId], ['transfer', 'hdfc', 'sbi']);
    expect(store.detections.firstWhere((d) => d.amount == 45000).accountId, 'hdfc');
  });

  test('a learned merchant rule renames the detection', () async {
    await store.write([('merchant_rule', {'id': 'mr1', 'pattern': 'swiggy', 'name': 'Swiggy food', 'category_id': null})]);
    await readLocally(store, db, [
      _sms('s1', 'VM-HDFCBK', 'Rs.450.00 debited from a/c **1234 to VPA swiggy@icici SWIGGY LTD on 02-12-26', '2026-12-02T10:00:00Z'),
    ]);
    expect(store.detections.single.merchant, 'Swiggy food');
  });

  test('auto Lineup items record each missed charge and roll forward', () async {
    await store.write([
      ('lineup_item', {
        'id': 'nf', 'name': 'Netflix', 'kind': 'auto', 'ends_on': '2026-11-01', 'started_on': '2026-10-02', 'usual_amount': 64900,
        'usual_days': 30, 'currency': 'INR', 'match': 'netflix', 'account_id': 'hdfc', 'remind_days': 3, 'set_aside': 0, 'active': true,
      }),
    ]);
    await store.write(autoLineupWrites(store.lineup, store.entries, '2026-12-05'));
    expect(store.entries.map((e) => e.id).toList()..sort(), ['auto_nf_2026-11-01', 'auto_nf_2026-12-01']);
    expect(store.entries.every((e) => e.forKind == 'lineup' && e.forId == 'nf' && e.source == 'auto'), isTrue);
    expect([store.lineupItem('nf')!.startedOn, store.lineupItem('nf')!.endsOn], ['2026-12-01', '2026-12-31']);
    expect(autoLineupWrites(store.lineup, store.entries, '2026-12-05'), isEmpty);
  });

  test('repeat charges become auto items; a charge rolls an item forward only after half a cycle', () async {
    await store.write([
      ('entry', _entry('n1', '2026-09-05', 64900, 'Spotify')),
      ('entry', _entry('n2', '2026-10-05', 64900, 'Spotify')),
      ('lineup_item', {
        'id': 'gym', 'name': 'Gym', 'kind': 'auto', 'ends_on': '2026-12-01', 'started_on': '2026-11-01', 'usual_amount': 200000,
        'usual_days': 30, 'currency': 'INR', 'match': 'gym', 'account_id': null, 'remind_days': 3, 'set_aside': 0, 'active': true,
      }),
      ('entry', _entry('g1', '2026-11-03', 200000, 'Gym')),
    ]);
    var ids = 0;
    await store.write(subscriptionWrites(store.entries, store.lineup, () => 'x${ids++}'));
    final spotify = store.lineup.firstWhere((l) => l.match == 'spotify');
    expect([spotify.id, spotify.endsOn, spotify.usualDays, spotify.kind], ['ln_x0', '2026-11-05', 30, 'auto']);
    expect(store.lineupItem('gym')!.startedOn, '2026-11-01', reason: 'two days in is the same charge');

    await store.write([('entry', _entry('g2', '2026-11-29', 210000, 'Gym'))]);
    await store.write(subscriptionWrites(store.entries, store.lineup, () => 'y${ids++}'));
    final gym = store.lineupItem('gym')!;
    expect([gym.startedOn, gym.endsOn, gym.usualAmount], ['2026-11-29', '2026-12-31', 210000]);
    expect(store.entry('g2')!.forId, 'gym');
  });

  test('local jobs run once per day', () async {
    final jobs = LocalJobs(db);
    await store.write([('entry', _entry('a', '2026-09-05', 1000, 'Paper')), ('entry', _entry('b', '2026-10-05', 1000, 'Paper'))]);
    await jobs.runIfDue(store);
    expect(store.lineup, hasLength(1));
    await store.remove('lineup_item', store.lineup.single.id);
    await jobs.runIfDue(store);
    expect(store.lineup, isEmpty, reason: 'already ran today');
  });

  test('assistant figures: totals only by default, merchants and entries when widened', () async {
    await store.write([('entry', _entry('e1', '2026-12-03', 45000, 'Swiggy'))]);
    final totals = assistantContext(store, '2026-12-05');
    expect(totals, startsWith('Today is 2026-12-05. Base currency INR.\nThis month: spent ₹450, came in ₹0, kept −₹450.'));
    expect(totals, isNot(contains('Swiggy')));
    final merchants = assistantContext(store, '2026-12-05', 'merchants');
    expect(merchants, contains('Top merchants this month: Swiggy ₹450.'));
    expect(merchants, contains('Lineup: none.'));
    expect(assistantContext(store, '2026-12-05', 'everything'), contains('Entries this month:\n2026-12-03 expense ₹450 Swiggy [Uncategorised]'));
  });
}
