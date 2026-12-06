// Phone store ↔ server sync against a running dev server (bun run dev:server, :8788).
// Skipped when the server is not reachable. Creates and removes a throwaway user with the server CLI.

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/data/api.dart';
import 'package:tabula/data/db.dart';
import 'package:tabula/data/ledger.dart';
import 'package:tabula/data/store.dart';

const server = 'http://localhost:8788';

Future<bool> _up() async {
  try {
    final c = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    final res = await (await c.getUrl(Uri.parse('$server/api/health'))).close();
    return res.statusCode == 200;
  } catch (_) {
    return false;
  }
}

Future<ProcessResult> _cli(List<String> args) =>
    Process.run('bun', ['src/cli.ts', 'user', ...args], workingDirectory: '../server', runInShell: true);

Future<Store> _device(String name, String password) async {
  final api = Api()..baseUrl = server;
  final res = await api.call('/auth/sign-in', body: {'email': name, 'password': password, 'platform': 'test'});
  api.token = res['token'] as String;
  final store = Store(AppDb(NativeDatabase.memory()), api);
  await store.load();
  return store;
}

void main() async {
  final up = await _up();
  final name = 'phone-test-${DateTime.now().millisecondsSinceEpoch % 100000}@test.local';
  const password = 'a long test password';

  setUpAll(() async {
    if (!up) return;
    final r = await _cli(['add', name]);
    final starting = RegExp(r'Starting password: (\S+)').firstMatch('${r.stdout}')!.group(1)!;
    final api = Api()..baseUrl = server;
    final s = await api.call('/auth/sign-in', body: {'email': name, 'password': starting});
    api.token = s['token'] as String;
    await api.call('/auth/password', body: {'current_password': starting, 'new_password': password});
  });

  tearDownAll(() async {
    if (up) await _cli(['remove', name, '--yes']);
  });

  test('two devices: seed pulls, offline write pushes, newer edit wins', () async {
    final phone = await _device(name, password);
    final tablet = await _device(name, password);

    await phone.sync();
    expect(phone.syncError, isNull);
    expect(phone.categories.length, greaterThan(10));

    await phone.write([
      ('settings', {
        'id': 'main', 'base_currency': 'INR', 'grouping': 'indian', 'fy_start_month': 4,
        'default_account_id': null, 'onboarded': true,
      }),
      ('account', {
        'id': 'acc-cash', 'name': 'Cash', 'nickname': 'cash', 'kind': 'cash', 'currency': 'INR',
        'opening_balance': 1000000, 'colour': null, 'last4': null, 'archived': false, 'sort': 0,
      }),
    ]);
    final rec = (await phone.write([
      ('entry', newEntryFields(
        income: false, amount: 560000, currency: 'INR', baseCurrency: 'INR',
        accountId: 'acc-cash', note: 'shoes', source: 'quick_add',
      )),
    ])).first;
    await phone.sync();
    expect(phone.syncError, isNull);

    await tablet.sync();
    expect(tablet.entries.single.note, 'shoes');
    expect(balanceOf(tablet.accounts.single, tablet.entries), 1000000 - 560000);

    // Tablet edits later; phone's stale copy must take the newer version.
    await tablet.write([('entry', {'id': rec['id'], 'note': 'running shoes'})]);
    await tablet.sync();
    expect(tablet.syncError, isNull);
    await phone.sync();
    expect(phone.entries.single.note, 'running shoes');

    // Delete syncs as a soft delete.
    await phone.remove('entry', rec['id'] as String);
    await phone.sync();
    await tablet.sync();
    expect(tablet.entries, isEmpty);
  }, skip: up ? false : 'Dev server not running on :8788');
}
