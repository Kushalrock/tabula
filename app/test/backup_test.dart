// Backup file format: export JSON, AES-GCM encryption with a password, and restore merging by id
// (newer updated_at wins, never duplicates). Uses an in-memory store; no server.

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/data/api.dart';
import 'package:tabula/data/backup.dart';
import 'package:tabula/data/db.dart';
import 'package:tabula/data/store.dart';

Future<Store> _store() async {
  final s = Store(AppDb(NativeDatabase.memory()), Api())..localOnly = true;
  await s.load();
  return s;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('export, encrypt, decrypt and restore into another phone; wrong password fails', () async {
    final a = await _store();
    await a.write([
      ('account', {'id': 'cash', 'name': 'Cash', 'kind': 'cash', 'currency': 'INR', 'opening_balance': 0, 'archived': false, 'sort': 0}),
      ('person', {'id': 'asha', 'name': 'Asha', 'archived': false}),
    ]);
    await a.remove('person', 'asha');
    final export = exportJson(a);
    expect(export['app'], 'tabula');
    expect(export['v'], 1);

    final bytes = await encryptBackup(export, 'correct horse');
    final file = readFile(bytes);
    expect(isEncrypted(file), isTrue);
    expect(String.fromCharCodes(bytes).contains('Cash'), isFalse);
    await expectLater(decryptBackup(file, 'wrong password'), throwsA(isA<BackupError>()));

    final b = await _store();
    final r = await b.merge(recordsOf(await decryptBackup(file, 'correct horse')));
    expect(r.added, 2);
    expect(b.account('cash')?.name, 'Cash');
    expect(b.person('asha'), isNull); // the deletion travelled
    // Importing twice never duplicates or changes anything.
    final again = await b.merge(recordsOf(export));
    expect((again.added, again.updated, again.skipped), (0, 0, 2));
  });

  test('restore keeps the newer copy on each side', () async {
    final phone = await _store();
    await phone.write([('person', {'id': 'p1', 'name': 'Old name', 'archived': false})]);
    final older = exportJson(phone);
    await phone.write([('person', {'id': 'p1', 'name': 'New name'})]);
    final r = await phone.merge(recordsOf(older));
    expect(r.skipped, 1);
    expect(phone.person('p1')?.name, 'New name');

    final other = await _store();
    await other.merge(recordsOf(older));
    await other.merge(recordsOf(exportJson(phone)));
    expect(other.person('p1')?.name, 'New name');
  });

  test('import maps same-name categories to the ones already on this phone', () async {
    final phone = await _store();
    await phone.write([('category', {'id': 'mine', 'name': 'Food', 'direction': 'expense', 'keywords': <String>[], 'archived': false, 'sort': 0})]);
    Map<String, dynamic> cat(String id, String name) =>
        {'id': id, 'updated_at': '0000000000009:0000:x', 'deleted': false, 'name': name, 'direction': 'expense', 'keywords': <String>[], 'archived': false, 'sort': 0};
    Map<String, dynamic> entry(String id, String cat) => {
          'id': id, 'updated_at': '0000000000009:0000:x', 'deleted': false, 'kind': 'expense', 'amount': 100, 'currency': 'INR',
          'base_amount': 100, 'rate': '1', 'account_id': 'cash', 'category_id': cat, 'note': '', 'date': '2026-12-01', 'tags': <String>[], 'source': 'phone',
        };
    final r = await phone.merge({
      'category': [cat('theirs', ' food '), cat('pets', 'Pets')],
      'entry': [entry('e1', 'theirs'), entry('e2', 'pets')],
    });
    expect((r.added, r.skipped), (3, 1));
    expect(phone.categories.where((c) => c.name.toLowerCase() == 'food'), hasLength(1));
    expect(phone.entry('e1')?.categoryId, 'mine');
    expect(phone.entry('e2')?.categoryId, 'pets');
  });

  test('not a Tabula file', () {
    expect(() => readFile('{"hello":1}'.codeUnits), throwsA(isA<BackupError>()));
    expect(() => readFile('not json'.codeUnits), throwsA(isA<BackupError>()));
  });
}
