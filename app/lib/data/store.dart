// The phone's copy of the user's records. Writes go to SQLite first (works offline), then sync
// pushes dirty rows and pulls everything after the server cursor. Newer clock wins per record.

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' hide Category;

import '../schema/entities.g.dart';
import 'api.dart';
import 'db.dart';
import 'ids.dart';

class Store extends ChangeNotifier {
  final AppDb db;
  final Api api;
  late Clock clock;

  final Map<String, Map<String, Map<String, dynamic>>> _data = {for (final e in entityNames) e: {}};
  final Map<String, List<Object>> _typed = {};
  Timer? _syncTimer;
  bool _syncing = false;
  bool _syncAgain = false;

  /// Last sync problem, shown quietly in Settings. Null when fine.
  String? syncError;
  DateTime? lastSynced;

  /// Called after each successful sync (capture upload, widget refresh, reports).
  Future<void> Function()? beforeSync;
  void Function()? onSynced;

  /// Private mode ("Just this phone, no server"): the sync engine is off. [sync] then only runs the
  /// local hooks (capture, widget, reminders) and never touches the network.
  bool localOnly = false;

  Store(this.db, this.api);

  Future<void> load() async {
    var node = await db.getMeta('node');
    if (node == null) {
      node = 'p${newId().substring(18)}';
      await db.setMeta('node', node);
    }
    clock = Clock(node);
    for (final m in _data.values) {
      m.clear();
    }
    for (final r in await db.select(db.records).get()) {
      final map = _data[r.entity];
      if (map == null) continue;
      map[r.id] = jsonDecode(r.data) as Map<String, dynamic>;
      clock.receive(r.updatedAt);
    }
    _typed.clear();
    notifyListeners();
  }

  // ---- Reading -------------------------------------------------------------------------------

  List<T> _all<T extends Object>(String entity, T Function(Map<String, dynamic>) from) {
    final cached = _typed[entity];
    if (cached != null) return cached.cast<T>();
    final list = <T>[
      for (final j in _data[entity]!.values)
        if (j['deleted'] != true) from(j),
    ];
    _typed[entity] = list;
    return list;
  }

  List<Account> get accounts =>
      _all(Account.entity, Account.fromJson).where((a) => !a.archived).toList()..sort((a, b) => a.sort.compareTo(b.sort));
  /// Every account, archived ones included (the planning maths filters them itself, like the server).
  List<Account> get allAccounts => _all(Account.entity, Account.fromJson).toList()..sort((a, b) => a.sort.compareTo(b.sort));
  List<Category> get categories => _all(Category.entity, Category.fromJson).where((c) => !c.archived).toList()
    ..sort((a, b) => a.sort.compareTo(b.sort));
  List<Entry> get entries => _all(Entry.entity, Entry.fromJson);
  List<Detection> get detections => _all(Detection.entity, Detection.fromJson);
  Entry? entry(String? id) => _find(Entry.entity, id, Entry.fromJson);
  List<Share> get shares => _all(Share.entity, Share.fromJson);
  List<Person> get people => _all(Person.entity, Person.fromJson).where((p) => !p.archived).toList()
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  /// Every friend, archived ones included (names on old balances).
  List<Person> get allPeople => _all(Person.entity, Person.fromJson);
  Person? person(String? id) => _find(Person.entity, id, Person.fromJson);
  List<Group> get groups => _all(Group.entity, Group.fromJson).where((g) => !g.archived).toList();
  List<Iou> get ious => _all(Iou.entity, Iou.fromJson);
  List<Event> get events => _all(Event.entity, Event.fromJson).where((e) => !e.archived).toList()
    ..sort((a, b) => b.start.compareTo(a.start));
  Event? event(String? id) => _find(Event.entity, id, Event.fromJson);
  List<Goal> get goals => _all(Goal.entity, Goal.fromJson).where((g) => !g.archived).toList();
  List<Owed> get owed => _all(Owed.entity, Owed.fromJson).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  List<Investment> get investments =>
      _all(Investment.entity, Investment.fromJson).toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  List<Subscription> get subscriptions => _all(Subscription.entity, Subscription.fromJson);
  List<MerchantRule> get merchantRules => _all(MerchantRule.entity, MerchantRule.fromJson);
  List<MonthPlan> get monthPlans => _all(MonthPlan.entity, MonthPlan.fromJson);
  /// All planned items, paused ones included (for editing).
  List<Planned> get allPlanned => _all(Planned.entity, Planned.fromJson).toList()..sort((a, b) => a.date.compareTo(b.date));
  List<Planned> get planned => _all(Planned.entity, Planned.fromJson).where((p) => p.active).toList();
  List<Source> get sources => _all(Source.entity, Source.fromJson).where((s) => !s.archived).toList();
  List<LineupItem> get lineup => _all(LineupItem.entity, LineupItem.fromJson).toList()..sort((a, b) => a.endsOn.compareTo(b.endsOn));
  Settings? get settings {
    final j = _data[Settings.entity]!['main'];
    return j == null || j['deleted'] == true ? null : Settings.fromJson(j);
  }

  // Lookups include archived items so old entries keep their names.
  Account? account(String? id) => _find(Account.entity, id, Account.fromJson);
  LineupItem? lineupItem(String? id) => _find(LineupItem.entity, id, LineupItem.fromJson);
  Owed? owedItem(String? id) => _find(Owed.entity, id, Owed.fromJson);
  Investment? investment(String? id) => _find(Investment.entity, id, Investment.fromJson);
  Goal? goal(String? id) => _find(Goal.entity, id, Goal.fromJson);
  Planned? plannedItem(String? id) => _find(Planned.entity, id, Planned.fromJson);
  Source? source(String? id) => _find(Source.entity, id, Source.fromJson);
  Category? category(String? id) => _find(Category.entity, id, Category.fromJson);

  /// A record's stored fields (for putting it back exactly on undo), or null.
  Map<String, dynamic>? raw(String entity, String? id) {
    final j = id == null ? null : _data[entity]?[id];
    return j == null ? null : Map<String, dynamic>.from(j);
  }

  /// Every stored record of an entity, deleted ones included (link and tap sync compare against tombstones).
  List<Map<String, dynamic>> rawAll(String entity) => [for (final r in _data[entity]!.values) Map<String, dynamic>.from(r)];

  T? _find<T extends Object>(String entity, String? id, T Function(Map<String, dynamic>) from) {
    if (id == null) return null;
    final j = _data[entity]![id];
    return j == null || j['deleted'] == true ? null : from(j);
  }

  // ---- Writing -------------------------------------------------------------------------------

  /// Creates or merges records (`fields` may be partial for existing ids), saves them locally, syncs soon.
  Future<List<Map<String, dynamic>>> write(List<(String entity, Map<String, dynamic> fields)> changes) async {
    final out = <Map<String, dynamic>>[];
    await db.transaction(() async {
      for (final (entity, fields) in changes) {
        final id = (fields['id'] as String?) ?? newId();
        final prev = _data[entity]![id];
        final rec = {...?prev, 'deleted': false, ...fields, 'id': id, 'updated_at': clock.now()};
        _data[entity]![id] = rec;
        _typed.remove(entity);
        await db.into(db.records).insertOnConflictUpdate(RecordsCompanion.insert(
              entity: entity,
              id: id,
              updatedAt: rec['updated_at'] as String,
              deleted: Value(rec['deleted'] == true),
              data: jsonEncode(rec),
              dirty: const Value(true),
            ));
        out.add(rec);
      }
    });
    notifyListeners();
    scheduleSync();
    return out;
  }

  Future<void> remove(String entity, String id) => write([
        (entity, {'id': id, 'deleted': true}),
      ]);

  // ---- Sync ----------------------------------------------------------------------------------

  void scheduleSync([Duration delay = const Duration(milliseconds: 600)]) {
    _syncTimer?.cancel();
    _syncTimer = Timer(delay, sync);
  }

  Future<void> sync() async {
    if (localOnly) return _localRefresh();
    if (api.token == null) return;
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    _syncing = true;
    try {
      await beforeSync?.call();
      await _push();
      await _pull();
      syncError = null;
      lastSynced = DateTime.now();
      onSynced?.call();
    } on ApiError catch (e) {
      syncError = e.message;
    } finally {
      _syncing = false;
      notifyListeners();
    }
    if (_syncAgain) {
      _syncAgain = false;
      scheduleSync(Duration.zero);
    }
  }

  Future<void> _localRefresh() async {
    if (_syncing) return;
    _syncing = true;
    try {
      await beforeSync?.call();
      onSynced?.call();
    } catch (e) {
      debugPrint('local refresh: $e');
    } finally {
      _syncing = false;
    }
  }

  Future<void> _push() async {
    for (;;) {
      final dirty = await (db.select(db.records)..where((r) => r.dirty.equals(true))..limit(500)).get();
      if (dirty.isEmpty) return;
      await api.call('/sync/push', body: {
        'changes': [
          for (final r in dirty) {'entity': r.entity, 'record': jsonDecode(r.data)},
        ],
      });
      // Clear the flag only where nothing changed meanwhile.
      for (final r in dirty) {
        await (db.update(db.records)
              ..where((x) => x.entity.equals(r.entity) & x.id.equals(r.id) & x.updatedAt.equals(r.updatedAt)))
            .write(const RecordsCompanion(dirty: Value(false)));
      }
    }
  }

  Future<void> _pull() async {
    var cursor = int.tryParse(await db.getMeta('cursor') ?? '0') ?? 0;
    var changed = false;
    for (;;) {
      final res = await api.call('/sync/pull?cursor=$cursor');
      await db.transaction(() async {
        for (final c in res['changes'] as List) {
          final entity = c['entity'] as String;
          final rec = (c['record'] as Map).cast<String, dynamic>();
          final map = _data[entity];
          if (map == null) continue;
          final cur = map[rec['id']];
          final remoteAt = rec['updated_at'] as String;
          clock.receive(remoteAt);
          if (cur != null && (cur['updated_at'] as String).compareTo(remoteAt) >= 0) continue;
          map[rec['id'] as String] = rec;
          _typed.remove(entity);
          changed = true;
          await db.into(db.records).insertOnConflictUpdate(RecordsCompanion.insert(
                entity: entity,
                id: rec['id'] as String,
                updatedAt: remoteAt,
                deleted: Value(rec['deleted'] == true),
                data: jsonEncode(rec),
                dirty: const Value(false),
              ));
        }
      });
      cursor = res['cursor'] as int;
      await db.setMeta('cursor', '$cursor');
      if (res['more'] != true) break;
    }
    if (changed) notifyListeners();
  }

  // ---- Backup and restore -----------------------------------------------------------------

  /// Every record of every entity, deleted ones included (so a restore carries deletions too).
  Map<String, List<Map<String, dynamic>>> allRecords() => {
        for (final e in entityNames) e: [for (final r in _data[e]!.values) Map<String, dynamic>.from(r)],
      };

  /// Merges records from a backup or export by id: the newer `updated_at` wins, older copies are skipped,
  /// so importing the same file twice changes nothing. Merged rows are marked to push (signed in).
  /// `repull: false` (link and tap sync) skips pulling everything again afterwards.
  Future<({int added, int updated, int skipped})> merge(Map<String, List<Map<String, dynamic>>> records, {bool repull = true}) async {
    var added = 0, updated = 0, skipped = 0;
    final before = records.values.fold(0, (a, l) => a + l.length);
    records = remapCategories(records, _data[Category.entity]!.values.toList());
    skipped += before - records.values.fold(0, (a, l) => a + l.length);
    await db.transaction(() async {
      for (final MapEntry(key: entity, value: list) in records.entries) {
        final map = _data[entity];
        if (map == null) {
          skipped += list.length;
          continue;
        }
        for (final rec in list) {
          final id = rec['id'], at = rec['updated_at'];
          if (id is! String || id.isEmpty || at is! String || at.isEmpty) {
            skipped++;
            continue;
          }
          final cur = map[id];
          if (cur != null && (cur['updated_at'] as String).compareTo(at) >= 0) {
            skipped++;
            continue;
          }
          clock.receive(at);
          final full = {'deleted': false, ...rec};
          map[id] = full;
          _typed.remove(entity);
          cur == null ? added++ : updated++;
          await db.into(db.records).insertOnConflictUpdate(RecordsCompanion.insert(
                entity: entity,
                id: id,
                updatedAt: at,
                deleted: Value(full['deleted'] == true),
                data: jsonEncode(full),
                dirty: const Value(true),
              ));
        }
      }
      // Signed in: pull everything once more, so a server copy newer than the file wins on the phone too.
      if (repull && !localOnly && added + updated > 0) await db.setMeta('cursor', null);
    });
    notifyListeners();
    scheduleSync();
    return (added: added, updated: updated, skipped: skipped);
  }

  /// Like POST /api/import on the server (server/src/export.ts remapCategories): an imported category with
  /// the same name and direction as a live one already here (but another id) is dropped, and every
  /// `category_id` in the imported records points at the existing id, so importing never duplicates "Food".
  static Map<String, List<Map<String, dynamic>>> remapCategories(
      Map<String, List<Map<String, dynamic>>> records, List<Map<String, dynamic>> existing) {
    String key(Object? name, Object? direction) => '$direction|${'${name ?? ''}'.trim().toLowerCase()}';
    final byKey = {for (final c in existing) if (c['deleted'] != true) key(c['name'], c['direction']): c['id'] as String};
    final known = {for (final c in existing) c['id']};
    final remap = <String, String>{};
    for (final c in records[Category.entity] ?? const <Map<String, dynamic>>[]) {
      if (c['deleted'] == true || known.contains(c['id'])) continue;
      final target = byKey[key(c['name'], c['direction'])];
      if (target != null && c['id'] is String) remap[c['id'] as String] = target;
    }
    if (remap.isEmpty) return records;
    return {
      for (final MapEntry(key: entity, value: list) in records.entries)
        entity: [
          for (final r in list)
            if (!(entity == Category.entity && remap.containsKey(r['id'])))
              remap.containsKey(r['category_id']) ? {...r, 'category_id': remap[r['category_id']]} : r,
        ],
    };
  }

  Future<void> clear() async {
    _syncTimer?.cancel();
    await db.wipe();
    await load();
  }
}
