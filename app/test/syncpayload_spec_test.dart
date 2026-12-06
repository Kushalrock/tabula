// spec/cases/syncpayload.json against app/lib/shared/syncpayload.dart (shared/src/syncpayload.test.ts runs the
// same cases against the TypeScript copy).

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/shared/syncpayload.dart';

Object? _clean(Object? v) {
  Object? strip(Object? x) => switch (x) {
        Map m => {for (final e in m.entries) if (e.value != null) e.key as String: strip(e.value)},
        List l => [for (final i in l) strip(i)],
        _ => x,
      };
  return strip(jsonDecode(jsonEncode(v)));
}

List<Map<String, dynamic>> _list(Map b, String key) => [for (final r in (b[key] as List?) ?? const []) (r as Map).cast<String, dynamic>()];

void main() {
  final spec = jsonDecode(File('../spec/cases/syncpayload.json').readAsStringSync()) as Map<String, dynamic>;

  group('syncpayload codec', () {
    for (final c in (spec['codec'] as List).cast<Map>()) {
      test(c['about'], () {
        final payload = (c['payload'] as Map).cast<String, dynamic>();
        expect(decodeSync(c['encoded'] as String), payload);
        expect(decodeSync(c['plain'] as String), payload);
        expect(decodeSync(encodeSync(payload)), payload);
        expect(encodeSyncPlain(payload), c['plain']);
        expect(decodeSync('Dinner https://tabula.agrsam.site/s#${c['encoded']}'), payload);
      });
    }
    test('not a payload', () {
      expect(decodeSync('hello'), isNull);
      expect(decodeSync(''), isNull);
    });
  });

  group('syncpayload links', () {
    for (final c in (spec['links'] as List).cast<Map>()) {
      test(c['text'], () => expect(payloadFromLink(c['text'] as String), c['payload']));
    }
    test('ids flip both ways', () {
      expect(syncId('e1'), 'm_e1');
      expect(syncId('m_e1'), 'e1');
    });
  });

  group('syncpayload build', () {
    for (final c in (spec['build'] as List).cast<Map>()) {
      test(c['about'], () {
        final me = (c['me'] as Map?) ?? const {};
        final got = billItem((c['entry'] as Map).cast<String, dynamic>(), _list(c, 'shares'), _list(c, 'people'),
            myName: me['name'] as String?, myEmail: me['email'] as String?, tripName: c['tripName'] as String?);
        expect(_clean(got), c['expect']);
      });
    }
    for (final c in (spec['iouBuild'] as List).cast<Map>()) {
      test(c['about'], () {
        final got = iouItem((c['iou'] as Map).cast<String, dynamic>(), (c['person'] as Map).cast<String, dynamic>(), tripName: c['tripName'] as String?);
        expect(_clean(got), c['expect']);
      });
    }
  });

  group('syncpayload apply', () {
    for (final c in (spec['apply'] as List).cast<Map>()) {
      test(c['about'], () {
        final b = c['books'] as Map;
        final o = (c['options'] as Map?) ?? const {};
        final me = (o['me'] as Map?) ?? const {};
        var k = 0;
        final got = applySync(
          (c['payload'] as Map).cast<String, dynamic>(),
          SyncBooks(
            people: _list(b, 'people'),
            entries: _list(b, 'entries'),
            shares: _list(b, 'shares'),
            ious: _list(b, 'ious'),
            events: _list(b, 'events'),
            baseCurrency: b['baseCurrency'] as String,
            accountId: b['accountId'] as String?,
          ),
          myName: me['name'] as String?,
          myEmail: me['email'] as String?,
          meName: o['meName'] as String?,
          newId: () => 'new${++k}',
        );
        expect(_clean(got.toJson()), c['expect']);
      });
    }
  });
}
