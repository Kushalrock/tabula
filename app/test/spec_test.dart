// Runs ../spec/cases against the Dart copies. The website's TypeScript copies run the same files.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/shared/money.dart';
import 'package:tabula/shared/quickadd.dart';

Map<String, dynamic> _load(String name) =>
    jsonDecode(File('../spec/cases/$name').readAsStringSync()) as Map<String, dynamic>;

QuickAddContext _ctx(Map<String, dynamic> j) => QuickAddContext(
      today: j['today'] as String,
      baseCurrency: j['baseCurrency'] as String,
      accounts: [for (final a in j['accounts'] as List) QaAccount(a['id'], a['nickname'], a['name'])],
      categories: [
        for (final c in j['categories'] as List)
          QaCategory(c['id'], c['name'], c['direction'], (c['keywords'] as List).cast<String>()),
      ],
      defaultAccountId: j['defaultAccountId'] as String?,
      lastUsedAccountId: j['lastUsedAccountId'] as String?,
      history: [
        for (final h in (j['history'] as List? ?? const []))
          (note: h['note'] as String, categoryId: h['category_id'] as String),
      ],
    );

Object? _field(QuickAddResult r, String key) => switch (key) {
      'ok' => r.ok,
      'error' => r.error,
      'direction' => r.direction,
      'amount' => r.amount,
      'currency' => r.currency,
      'account_id' => r.accountId,
      'category_id' => r.categoryId,
      'date' => r.date,
      'note' => r.note,
      'tags' => r.tags,
      'split' => r.split == null ? null : {'people': r.split!.people, 'ways': r.split!.ways},
      'parsed' => (r.parsed.toList()..sort()),
      _ => throw ArgumentError('Unknown field $key'),
    };

void _check(QuickAddResult r, Map<String, dynamic> expected) {
  for (final e in expected.entries) {
    final want = e.key == 'parsed' ? ((e.value as List).cast<String>().toList()..sort()) : e.value;
    expect(_field(r, e.key), equals(want), reason: e.key);
  }
}

void main() {
  final money = _load('money.json');
  group('money.format', () {
    for (final c in money['format'] as List) {
      final o = c['opts'] as Map<String, dynamic>;
      test('${c['amount']} ${c['currency']} $o', () {
        final s = formatMoney(
          c['amount'] as int,
          c['currency'] as String,
          grouping: o['grouping'] == 'indian' ? Grouping.indian : Grouping.international,
          minor: MinorMode.values.byName(o['minor'] as String? ?? 'auto'),
          signIn: o['sign'] == 'in',
          bare: o['bare'] == true,
        );
        expect(s, c['expect']);
      });
    }
  });
  group('money.parse', () {
    for (final c in money['parse'] as List) {
      test('${c['text']} ${c['currency']}', () => expect(parseAmount(c['text'], c['currency']), c['expect']));
    }
  });

  final quick = _load('quickadd.json');
  final base = quick['context'] as Map<String, dynamic>;
  group('quickadd', () {
    for (final c in quick['cases'] as List) {
      test(c['input'], () => _check(parseQuickAdd(c['input'], _ctx(base)), c['expect']));
    }
    for (final c in quick['contextOverrides'] as List) {
      test('${c['input']} (${c['about']})', () {
        final ctx = _ctx({...base, ...(c['override'] as Map<String, dynamic>)});
        _check(parseQuickAdd(c['input'], ctx), c['expect']);
      });
    }
  });
}
