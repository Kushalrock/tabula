// Runs the planning cases in ../spec/cases (free, month_report, position, friends, coming_up, planning, trips) against
// the Dart copies in lib/shared. shared/src/cases.test.ts runs the same files against the TypeScript maths.
// Outputs are compared as JSON with null fields left out.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/schema/entities.g.dart';
import 'package:tabula/shared/cards.dart';
import 'package:tabula/shared/free.dart';
import 'package:tabula/shared/friends.dart';
import 'package:tabula/shared/planning.dart';
import 'package:tabula/shared/position.dart';
import 'package:tabula/shared/trips.dart';

Map<String, dynamic> _load(String name) => jsonDecode(File('../spec/cases/$name').readAsStringSync()) as Map<String, dynamic>;

/// JSON round trip without null fields (the TS side drops null and undefined the same way).
Object? _json(Object? v) {
  Object? strip(Object? x) => switch (x) {
        Map m => {for (final e in m.entries) if (e.value != null) e.key as String: strip(e.value)},
        List l => [for (final i in l) strip(i)],
        _ => x,
      };
  return strip(jsonDecode(jsonEncode(v)));
}

List<T> _list<T>(Map<String, dynamic> d, String key, T Function(Map<String, dynamic>) from) =>
    [for (final j in (d[key] as List?) ?? const []) from((j as Map).cast<String, dynamic>())];

FreeData _free(Map<String, dynamic> d) => FreeData(
      baseCurrency: d['baseCurrency'] as String,
      accounts: _list(d, 'accounts', Account.fromJson),
      entries: _list(d, 'entries', Entry.fromJson),
      shares: _list(d, 'shares', Share.fromJson),
      ious: _list(d, 'ious', Iou.fromJson),
      sources: _list(d, 'sources', Source.fromJson),
      planned: _list(d, 'planned', Planned.fromJson),
      lineup: _list(d, 'lineup', LineupItem.fromJson),
      owed: _list(d, 'owed', Owed.fromJson),
      investments: _list(d, 'investments', Investment.fromJson),
      plans: _list(d, 'plans', MonthPlan.fromJson),
      goals: _list(d, 'goals', Goal.fromJson),
      people: _list(d, 'people', Person.fromJson),
    );

PositionData _position(Map<String, dynamic> d) => PositionData(
      baseCurrency: d['baseCurrency'] as String,
      accounts: _list(d, 'accounts', Account.fromJson),
      entries: _list(d, 'entries', Entry.fromJson),
      shares: _list(d, 'shares', Share.fromJson),
      ious: _list(d, 'ious', Iou.fromJson),
      owed: _list(d, 'owed', Owed.fromJson),
      investments: _list(d, 'investments', Investment.fromJson),
      people: _list(d, 'people', Person.fromJson),
    );

PlanData _plan(Map<String, dynamic> d) => PlanData(
      settings: Settings.fromJson((d['settings'] as Map).cast<String, dynamic>()),
      accounts: _list(d, 'accounts', Account.fromJson),
      entries: _list(d, 'entries', Entry.fromJson),
      shares: _list(d, 'shares', Share.fromJson),
      planned: _list(d, 'planned', Planned.fromJson),
      sources: _list(d, 'sources', Source.fromJson),
      subscriptions: _list(d, 'subscriptions', Subscription.fromJson),
      owed: _list(d, 'owed', Owed.fromJson),
      investments: _list(d, 'investments', Investment.fromJson),
      ious: _list(d, 'ious', Iou.fromJson),
      categories: _list(d, 'categories', Category.fromJson),
      lineup: _list(d, 'lineup', LineupItem.fromJson),
    );

void _cases(String file, void Function(Map<String, dynamic> c) run) {
  group(file, () {
    for (final c in _load(file)['cases'] as List) {
      final m = (c as Map).cast<String, dynamic>();
      test(m['about'] as String, () => run(m));
    }
  });
}

void main() {
  _cases('free.json', (c) {
    expect(_json(freeToSpend(_free(c['data']), c['today'] as String).toJson()), c['expect']);
  });
  _cases('month_report.json', (c) {
    expect(_json(monthReport(_free(c['data']), c['month'] as String, c['today'] as String?).toJson()), c['expect']);
  });
  _cases('position.json', (c) {
    expect(_json(position(_position(c['data']), c['today'] as String).toJson()), c['expect']);
  });
  _cases('friends.json', (c) {
    final d = _free(c['data']);
    final eventId = c['eventId'] as String?;
    final net = groupNet(d.entries, d.shares, eventId);
    expect(
      _json({'balances': balances(d.entries, d.shares, d.ious, eventId), 'net': net, 'payments': [for (final p in simplify(net)) p.toJson()]}),
      c['expect'],
    );
  });
  _cases('trips.json', (c) {
    final d = (c['data'] as Map).cast<String, dynamic>();
    final s = tripSummary(
      Event.fromJson((c['event'] as Map).cast<String, dynamic>()),
      _list(d, 'entries', Entry.fromJson),
      _list(d, 'shares', Share.fromJson),
      _list(d, 'people', Person.fromJson),
      _list(d, 'categories', Category.fromJson),
      leaveOutPersonal: c['leaveOutPersonal'] == true,
    );
    expect(_json(s.toJson()), c['expect']);
  });
  _cases('coming_up.json', (c) {
    expect(_json(comingUp(_plan(c['data']), c['today'] as String, c['days'] as int).toJson()), c['expect']);
  });

  final p = _load('planning.json');
  Iterable<Map<String, dynamic>> each(String k) => (p[k] as List).map((c) => (c as Map).cast<String, dynamic>());
  group('planning.json', () {
    for (final c in each('insights')) {
      test('insights: ${c['about']}', () {
        expect(_json(insights(_plan(c['data']), c['from'], c['to'], c['today']).toJson()), c['expect']);
      });
    }
    for (final c in each('lateSources')) {
      test('lateSources: ${c['about']}', () {
        final d = _plan(c['data']);
        expect(_json([for (final l in lateSources(d.sources, d.entries, c['today'])) l.toJson()]), c['expect']);
      });
    }
    for (final c in each('cardSummary')) {
      test('cardSummary: ${c['about']}', () {
        final d = _plan(c['data']);
        final card = d.accounts.firstWhere((a) => a.id == c['card']);
        expect(_json(cardSummary(card, d.entries, d.owed, c['today']).toJson()), c['expect']);
      });
    }
    for (final c in each('totals')) {
      test('totals: ${c['about']}', () {
        final d = _plan(c['data']);
        expect(_json(totals(d.entries, d.shares, c['from'], c['to']).toJson()), c['expect']);
      });
    }
    for (final c in each('statement')) {
      test('statement: ${c['about']}', () {
        final d = _plan(c['data']);
        final f = (c['filters'] as Map).cast<String, dynamic>();
        final s = statement(d.entries, StatementFilters(
          from: f['from'], to: f['to'], direction: f['direction'] ?? 'both', sourceId: f['sourceId'], categoryId: f['categoryId'],
          tag: f['tag'], accountId: f['accountId'],
        ));
        expect(_json(s.toJson()), c['expect']);
      });
    }
  });
}
