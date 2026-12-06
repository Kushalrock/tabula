// Runs ../spec/cases/lineup.json against the Dart copy.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/shared/lineup.dart';

void main() {
  final cases = jsonDecode(File('../spec/cases/lineup.json').readAsStringSync()) as Map<String, dynamic>;
  for (final c in cases['cases'] as List) {
    test(c['about'], () {
      final i = c['item'] as Map<String, dynamic>;
      final m = LineupMath(
        startedOn: i['started_on'], endsOn: i['ends_on'], usualAmount: i['usual_amount'], usualDays: i['usual_days'],
        active: i['active'], setAside: i['set_aside'],
      );
      final e = c['expect'] as Map<String, dynamic>;
      final today = c['today'] as String;
      if (e.containsKey('windowDays')) expect(m.windowDays, e['windowDays']);
      if (e.containsKey('accruedBy')) expect(m.accruedBy(today), e['accruedBy']);
      if (e.containsKey('toSetAside')) expect(m.toSetAside(today), e['toSetAside']);
      if (e.containsKey('monthlyCost')) expect(m.costPerMonth, e['monthlyCost']);
      for (final entry in ((e['monthAccrual'] as Map?) ?? const {}).entries) {
        expect(m.monthAccrual(entry.key as String), entry.value, reason: entry.key as String);
      }
    });
  }
  for (final r in cases['renewals'] as List) {
    test(r['about'], () {
      expect(renewedFields((r['item'] as Map)['ends_on'] as String, r['on'], r['days'], r['amount']), r['expect']);
    });
  }
}
