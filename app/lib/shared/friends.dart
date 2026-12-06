// Dart copy of shared/src/friends.ts (balances, groupNet, simplify). Positive balance = they owe me.
// Pinned by spec/cases/friends.json.

import '../schema/entities.g.dart';
import 'js.dart';

/// Per person, in base currency: what they owe me (positive) or I owe them (negative).
Map<String, int> balances(List<Entry> entries, List<Share> shares, List<Iou> ious, [String? eventId]) {
  final out = <String, int>{};
  void add(String p, int v) => out[p] = (out[p] ?? 0) + v;
  final byId = {for (final e in entries) if (!e.deleted) e.id: e};
  // For each split entry: what I paid beyond my share is lent out in proportion to others' net.
  final byEntry = <String, List<Share>>{};
  for (final s in shares) {
    if (s.deleted) continue;
    final e = byId[s.entryId];
    if (e == null || (eventId != null && e.eventId != eventId)) continue;
    (byEntry[s.entryId] ??= []).add(s);
  }
  for (final MapEntry(key: entryId, value: list) in byEntry.entries) {
    final e = byId[entryId]!;
    int scale(int v) => e.amount == 0 ? 0 : jsRound(v * e.baseAmount / e.amount);
    // Net per participant: paid − owed. Positive = they are owed money.
    final me = list.where((s) => s.personId == null).firstOrNull;
    final myNet = me == null ? 0 : me.paid - me.owed;
    final debtors = [for (final s in list) if (s.personId != null) (p: s.personId!, net: s.paid - s.owed)];
    if (myNet > 0) {
      // I am owed: debtors (net < 0) owe me in proportion.
      final totalDebt = debtors.where((d) => d.net < 0).fold(0, (a, d) => a - d.net);
      for (final d in debtors) {
        if (d.net < 0 && totalDebt > 0) add(d.p, scale(jsRound(-d.net * myNet / totalDebt)));
      }
    } else if (myNet < 0) {
      // I owe: creditors (net > 0) are owed by me in proportion.
      final totalCredit = debtors.where((d) => d.net > 0).fold(0, (a, d) => a + d.net);
      for (final d in debtors) {
        if (d.net > 0 && totalCredit > 0) add(d.p, -scale(jsRound(d.net * -myNet / totalCredit)));
      }
    }
  }
  for (final i in ious) {
    if (i.deleted || (eventId != null && i.eventId != eventId)) continue;
    // lent / settle_paid / forgiven: they owe me more (or I owe less); borrowed / settle_received / forgave: the other way.
    final sign = i.kind == 'lent' || i.kind == 'settle_paid' || i.kind == 'forgiven' ? 1 : -1;
    add(i.personId, sign * i.amount);
  }
  out.removeWhere((_, v) => v == 0);
  return out;
}

class Payment {
  final String from;
  final String to;
  final int amount;
  const Payment(this.from, this.to, this.amount);
  Map<String, Object?> toJson() => {'from': from, 'to': to, 'amount': amount};
}

class _Side {
  final String k;
  int v;
  _Side(this.k, this.v);
}

/// Fewest payments to settle a group. `net`: participant → amount they should receive (positive) or
/// pay (negative). Greedy largest-first; exact for the common cases.
List<Payment> simplify(Map<String, int> net) {
  final cred = [for (final e in net.entries) if (e.value > 0) _Side(e.key, e.value)];
  final debt = [for (final e in net.entries) if (e.value < 0) _Side(e.key, -e.value)];
  final out = <Payment>[];
  for (;;) {
    sortStable(cred, (a, b) => b.v - a.v);
    sortStable(debt, (a, b) => b.v - a.v);
    final c = cred.firstOrNull;
    final d = debt.firstOrNull;
    if (c == null || d == null || c.v == 0 || d.v == 0) break;
    final amt = c.v < d.v ? c.v : d.v;
    out.add(Payment(d.k, c.k, amt));
    c.v -= amt;
    d.v -= amt;
    if (c.v == 0) cred.removeAt(0);
    if (d.v == 0) debt.removeAt(0);
  }
  return out;
}

/// Net position of every participant (including "me") across a set of split entries.
Map<String, int> groupNet(List<Entry> entries, List<Share> shares, [String? eventId]) {
  final ids = {for (final e in entries) if (!e.deleted && (eventId == null || e.eventId == eventId)) e.id};
  final byId = {for (final e in entries) e.id: e};
  final net = <String, int>{};
  for (final s in shares) {
    if (s.deleted || !ids.contains(s.entryId)) continue;
    final e = byId[s.entryId]!;
    final v = e.amount == 0 ? 0 : jsRound((s.paid - s.owed) * e.baseAmount / e.amount);
    final k = s.personId ?? 'me';
    net[k] = (net[k] ?? 0) + v;
  }
  return net;
}
