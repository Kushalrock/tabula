// Dart copy of shared/src/subscriptions.ts: finding repeat charges (same merchant, similar amount, regular
// gaps). Pinned by spec/cases/subscriptions.json. `known` takes the match keys already tracked (the TS
// version takes subscription records and reads their `match`).

import '../schema/entities.g.dart';
import 'dates.dart';
import 'js.dart';

class SubscriptionCandidate {
  final String match;
  final String name;
  final int amount;
  final int? previousAmount;
  final String currency;
  final String period;
  final String nextDate;
  final String lastCharged;
  final String accountId;
  final String? categoryId;
  final int charges;
  const SubscriptionCandidate({
    required this.match,
    required this.name,
    required this.amount,
    required this.previousAmount,
    required this.currency,
    required this.period,
    required this.nextDate,
    required this.lastCharged,
    required this.accountId,
    required this.categoryId,
    required this.charges,
  });
  Map<String, Object?> toJson() => {
        'match': match, 'name': name, 'amount': amount, 'previous_amount': previousAmount, 'currency': currency, 'period': period,
        'next_date': nextDate, 'last_charged': lastCharged, 'account_id': accountId, 'category_id': categoryId, 'charges': charges,
      };
}

/// Lower-cased merchant (or note) with digits and noise removed, used to group charges.
String chargeKey(String? merchant, String? note) => (merchant ?? note ?? '')
    .toLowerCase()
    .replaceAll(RegExp(r'\d+'), '')
    .replaceAll(RegExp(r'[^a-z ]'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

const _periods = [
  (period: 'monthly', min: 25, max: 35, months: 1),
  (period: 'quarterly', min: 84, max: 98, months: 3),
  (period: 'yearly', min: 350, max: 380, months: 12),
];

List<SubscriptionCandidate> detectSubscriptions(List<Entry> entries, Iterable<String> known) {
  final knownKeys = known.toSet();
  final groups = <String, List<Entry>>{};
  for (final e in entries) {
    if (e.deleted || e.kind != 'expense') continue;
    final k = chargeKey(e.merchant, e.note);
    if (k.length < 3) continue;
    (groups[k] ??= []).add(e);
  }
  final out = <SubscriptionCandidate>[];
  for (final MapEntry(key: k, value: list) in groups.entries) {
    if (list.length < 2 || knownKeys.contains(k)) continue;
    sortStable(list, (a, b) => a.date.compareTo(b.date) < 0 ? -1 : 1);
    final recent = list.sublist(list.length > 4 ? list.length - 4 : 0);
    final gaps = [for (var i = 1; i < recent.length; i++) daysBetween(recent[i - 1].date, recent[i].date)];
    final p = _periods.where((p) => gaps.every((g) => g >= p.min && g <= p.max)).firstOrNull;
    if (p == null) continue;
    final last = recent[recent.length - 1];
    final prev = recent[recent.length - 2];
    // Similar amounts (within 25%), allowing one price change.
    final amounts = [for (final e in recent) e.amount];
    final steady = amounts.sublist(0, amounts.length - 1).every((a) => (a - amounts[0]).abs() <= amounts[0] * 0.25);
    if (!steady) continue;
    out.add(SubscriptionCandidate(
      match: k,
      name: last.merchant ?? (last.note.isNotEmpty ? last.note : k),
      amount: last.amount,
      previousAmount: prev.amount != last.amount ? prev.amount : null,
      currency: last.currency,
      period: p.period,
      nextDate: addMonths(last.date, p.months),
      lastCharged: last.date,
      accountId: last.accountId,
      categoryId: last.categoryId,
      charges: list.length,
    ));
  }
  return out;
}

/// Monthly cost of a repeat charge.
int monthlyCost(int amount, String period) =>
    period == 'yearly' ? jsRound(amount / 12) : period == 'quarterly' ? jsRound(amount / 3) : amount;
