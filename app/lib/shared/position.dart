// Dart copy of shared/src/position.ts: a quiet, estimated net position. Each part carries the date it was
// last updated; the page's "as of" is the earliest of them. Pinned by spec/cases/position.json.

import '../schema/entities.g.dart';
import 'friends.dart' as friends;
import 'ledger.dart';

class PositionLine {
  final String id;
  final String name;
  final int amount;

  /// YYYY-MM-DD this value was last known to be right.
  final String asOf;

  /// account, card, investment, owed, friend.
  final String kind;
  const PositionLine(this.id, this.name, this.amount, this.asOf, this.kind);
  Map<String, Object?> toJson() => {'id': id, 'name': name, 'amount': amount, 'asOf': asOf, 'kind': kind};
}

class Position {
  final List<PositionLine> have;
  final List<PositionLine> owe;
  final int haveTotal;
  final int oweTotal;
  final int net;

  /// Earliest asOf across all lines: the estimate is only as fresh as its oldest part.
  final String asOf;
  const Position(this.have, this.owe, this.haveTotal, this.oweTotal, this.net, this.asOf);
  Map<String, Object?> toJson() => {
        'have': [for (final l in have) l.toJson()],
        'owe': [for (final l in owe) l.toJson()],
        'haveTotal': haveTotal, 'oweTotal': oweTotal, 'net': net, 'asOf': asOf,
      };
}

class PositionData {
  final String baseCurrency;
  final List<Account> accounts;
  final List<Entry> entries;
  final List<Share> shares;
  final List<Iou> ious;
  final List<Owed> owed;
  final List<Investment> investments;
  final List<Person> people;
  const PositionData({
    required this.baseCurrency,
    this.accounts = const [],
    this.entries = const [],
    this.shares = const [],
    this.ious = const [],
    this.owed = const [],
    this.investments = const [],
    this.people = const [],
  });
}

/// Date part of an HLC `updated_at` (`"<13-digit ms>:<counter>:<node>"`), in UTC.
String hlcDate(String updatedAt, String fallback) {
  final ms = int.tryParse(updatedAt.length > 13 ? updatedAt.substring(0, 13) : updatedAt);
  if (ms == null || ms <= 0) return fallback;
  return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toIso8601String().substring(0, 10);
}

Position position(PositionData d, String today) {
  final base = d.baseCurrency;
  final entries = d.entries.where((e) => !e.deleted).toList();
  final ious = d.ious.where((i) => !i.deleted).toList();
  final have = <PositionLine>[];
  final owe = <PositionLine>[];

  for (final a in d.accounts) {
    if (a.deleted || a.archived || a.currency != base || a.kind == 'loan' || a.kind == 'investment') continue;
    final b = balanceOf(a, entries, ious);
    // Balances are as fresh as what has been recorded; today is the honest date for them.
    if (b >= 0) {
      have.add(PositionLine(a.id, a.name, b, today, 'account'));
    } else {
      owe.add(PositionLine(a.id, a.name, -b, today, a.kind == 'credit_card' ? 'card' : 'account'));
    }
  }
  for (final i in d.investments) {
    if (i.deleted || !i.active || i.currency != base) continue;
    final worth = i.worth;
    final worthOn = i.worthOn;
    have.add(PositionLine(i.id, i.name, worth ?? i.putIn,
        worth != null && worthOn != null && worthOn.isNotEmpty ? worthOn : hlcDate(i.updatedAt, today), 'investment'));
  }
  for (final o in d.owed) {
    if (o.deleted || !o.active || o.left <= 0 || o.currency != base) continue;
    owe.add(PositionLine(o.id, o.name, o.left, hlcDate(o.updatedAt, today), 'owed'));
  }
  final names = {for (final p in d.people) p.id: p.name};
  for (final MapEntry(key: personId, value: v) in friends.balances(entries, d.shares.where((s) => !s.deleted).toList(), ious).entries) {
    final line = PositionLine(personId, names[personId] ?? 'A friend', v.abs(), today, 'friend');
    (v > 0 ? have : owe).add(line);
  }

  final haveTotal = have.fold(0, (s, l) => s + l.amount);
  final oweTotal = owe.fold(0, (s, l) => s + l.amount);
  final asOf = [...have, ...owe].fold(today, (m, l) => l.asOf.compareTo(m) < 0 ? l.asOf : m);
  return Position(have, owe, haveTotal, oweTotal, haveTotal - oweTotal, asOf);
}
