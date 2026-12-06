// Local SQLite (drift). Every synced record is one row: entity + id + clock + JSON body + dirty flag.
// The typed classes in lib/schema/entities.g.dart read and write the JSON. Run after changing this file:
//   dart run build_runner build

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'db.g.dart';

class Records extends Table {
  TextColumn get entity => text()();
  TextColumn get id => text()();
  TextColumn get updatedAt => text()();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();
  TextColumn get data => text()();

  /// Changed on this device and not yet pushed.
  BoolColumn get dirty => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {entity, id};
}

class Meta extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}

@DriftDatabase(tables: [Records, Meta])
class AppDb extends _$AppDb {
  AppDb([QueryExecutor? e]) : super(e ?? driftDatabase(name: 'tabula'));

  @override
  int get schemaVersion => 1;

  Future<String?> getMeta(String key) async =>
      (await (select(meta)..where((m) => m.key.equals(key))).getSingleOrNull())?.value;

  Future<void> setMeta(String key, String? value) async {
    if (value == null) {
      await (delete(meta)..where((m) => m.key.equals(key))).go();
    } else {
      await into(meta).insertOnConflictUpdate(MetaCompanion.insert(key: key, value: value));
    }
  }

  /// Signing out removes this user's local copy. Device preferences (theme, node id) stay.
  Future<void> wipe() async {
    await delete(records).go();
    await (delete(meta)..where((m) => m.key.isIn(['cursor', 'hideAmounts']))).go();
  }
}
