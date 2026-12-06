// Runs ../spec/cases/inbound.json and the samples in ../rules/*.json against the Dart copy of the payment
// reader (lib/shared/inbound). server/src/inbound/cases.test.ts runs the same cases against the server's.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/shared/inbound/read.dart';
import 'package:tabula/shared/inbound/rules.dart';
import 'package:tabula/shared/inbound/rules_data.g.dart';

final _cases = jsonDecode(File('../spec/cases/inbound.json').readAsStringSync()) as Map<String, dynamic>;

List<Map<String, dynamic>> _maps(Object? l) => [for (final x in (l as List?) ?? const []) (x as Map).cast<String, dynamic>()];

void main() {
  group('inbound parse', () {
    for (final c in _maps(_cases['parse'])) {
      test(c['about'], () {
        final r = parseMessage(c['source'] as String, c['sender'] as String, c['text'] as String);
        expect(r?.toJson(), c['expect']);
      });
    }
  });

  test('inbound clean_merchant', () {
    for (final pair in _cases['clean_merchant'] as List) {
      expect(cleanMerchant(pair[0] as String), pair[1], reason: pair[0] as String);
    }
  });

  group('inbound detect', () {
    for (final c in _maps(_cases['detect'])) {
      test(c['about'], () {
        final m = (c['message'] as Map).cast<String, dynamic>();
        final x = (c['context'] as Map).cast<String, dynamic>();
        final r = readMessage(
          RawMessage(
            id: m['id'] as String,
            source: m['source'] as String,
            sourceAccount: m['source_account'] as String,
            sender: m['sender'] as String,
            subject: m['subject'] as String,
            body: m['body'] as String,
            receivedAt: DateTime.parse(m['received_at'] as String),
          ),
          ReadContext(
            accounts: _maps(x['accounts']),
            detections: _maps(x['detections']),
            merchantRules: _maps(x['merchantRules']),
            people: _maps(x['people']),
            entries: _maps(x['entries']),
            tz: x['tz'] as String?,
          ),
        );
        expect(jsonDecode(jsonEncode(r.toJson())), c['expect']);
      });
    }
  });

  final files = (Directory('../rules').listSync().whereType<File>().where((f) => f.path.endsWith('.json')).toList()
        ..sort((a, b) => a.path.compareTo(b.path)))
      .map((f) => jsonDecode(f.readAsStringSync()) as Map<String, dynamic>)
      .toList();

  test('the embedded rules match rules/*.json (bun run gen)', () {
    expect(jsonDecode(rulesJson), files);
  });

  group('rules samples', () {
    for (final file in files) {
      final senders = file['email_senders'] as List;
      final sender = senders.isEmpty ? 'unknown@example.com' : senders.first as String;
      for (final s in _maps(file['samples'])) {
        final text = s['text'] as String;
        test('${file['id']}: ${text.length > 60 ? text.substring(0, 60) : text}', () {
          final r = parseMessage('email', sender, text);
          final want = s['expect'] as Map?;
          if (want == null) return expect(r, isNull);
          expect(r, isNotNull);
          final got = r!.toJson();
          for (final e in want.entries) {
            expect(got[e.key], e.key == 'merchant' ? cleanMerchant(e.value as String) : e.value, reason: e.key as String);
          }
        });
      }
    }
  });
}
