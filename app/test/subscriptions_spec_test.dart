// Runs ../spec/cases/subscriptions.json against lib/shared/subscriptions.dart. shared/src/subscriptions.test.ts
// runs the same file against the TypeScript copy.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/schema/entities.g.dart';
import 'package:tabula/shared/subscriptions.dart';

void main() {
  final cases = jsonDecode(File('../spec/cases/subscriptions.json').readAsStringSync()) as Map<String, dynamic>;
  group('subscriptions', () {
    for (final c in (cases['cases'] as List).cast<Map<String, dynamic>>()) {
      test(c['about'], () {
        final entries = [for (final e in c['entries'] as List) Entry.fromJson((e as Map).cast<String, dynamic>())];
        final got = detectSubscriptions(entries, (c['known'] as List).cast<String>());
        expect(jsonDecode(jsonEncode([for (final x in got) x.toJson()])), c['expect']);
      });
    }
    test('chargeKey and monthlyCost', () {
      for (final p in cases['charge_key'] as List) {
        expect(chargeKey(p[0] as String, ''), p[1]);
      }
      for (final p in cases['monthly_cost'] as List) {
        expect(monthlyCost(p[0] as int, p[1] as String), p[2]);
      }
    });
  });
}
