// Dart copy of shared/src/trips.ts: trip totals, who paid and owes, the receipt's lines and fine print.
// Pinned by spec/cases/trips.json.

import '../schema/entities.g.dart';
import 'dates.dart';
import 'friends.dart';
import 'js.dart';
import 'ledger.dart';

/// Kinds never pulled into a trip automatically.
const tripExcludedKinds = {'transfer', 'card_payment', 'emi', 'settlement'};

class TripPerson {
  final String id, name;
  final int paid, owed, net;
  const TripPerson(this.id, this.name, this.paid, this.owed, this.net);
  Map<String, Object?> toJson() => {'id': id, 'name': name, 'paid': paid, 'owed': owed, 'net': net};
}

class TripSummary {
  final int total, mine;
  final int? budget;
  final int days;
  final List<TripPerson> perPerson;
  final List<Payment> payments;
  final List<({String date, int total, int count})> byDay;
  final List<({String id, int total})> byCategory;
  final List<Entry> review;
  final ({String date, int total})? priciestDay;
  final int dinners;
  final Entry? cheapestTreat;
  final int perPersonPerDay;

  const TripSummary({
    required this.total, required this.mine, required this.budget, required this.days, required this.perPerson,
    required this.payments, required this.byDay, required this.byCategory, required this.review, required this.priciestDay,
    required this.dinners, required this.cheapestTreat, required this.perPersonPerDay,
  });

  Map<String, Object?> toJson() => {
        'total': total,
        'mine': mine,
        'budget': budget,
        'days': days,
        'perPerson': [for (final p in perPerson) p.toJson()],
        'payments': [for (final p in payments) p.toJson()],
        'byDay': [for (final d in byDay) {'date': d.date, 'total': d.total, 'count': d.count}],
        'byCategory': [for (final c in byCategory) {'id': c.id, 'total': c.total}],
        'review': [for (final e in review) e.toJson()],
        'finePrint': {
          'priciestDay': priciestDay == null ? null : {'date': priciestDay!.date, 'total': priciestDay!.total},
          'dinners': dinners,
          'cheapestTreat': cheapestTreat?.toJson(),
          'perPersonPerDay': perPersonPerDay,
        },
      };
}

final _foodName = RegExp('food|dining|restaurant|drinks', caseSensitive: false);
final _dinnerWord = RegExp('dinner|restaurant|bar|cafe|café', caseSensitive: false);

TripSummary tripSummary(Event ev, List<Entry> entries, List<Share> shares, List<Person> people, List<Category> categories,
    {bool leaveOutPersonal = false}) {
  final list = [
    for (final e in entries)
      if (!e.deleted && e.eventId == ev.id && isSpending(e) && !(leaveOutPersonal && e.justMe == true)) e,
  ];
  final sh = sharesByEntry(shares);
  final total = list.fold(0, (a, e) => a + e.baseAmount);
  final mine = list.fold(0, (a, e) => a + myBaseAmount(e, sh));
  final net = groupNet(entries, shares, ev.id);
  final names = {for (final p in people) p.id: p.name};
  final participants = <String>{'me', ...ev.memberIds};
  final paid = <String, int>{};
  final owed = <String, int>{};
  for (final e in list) {
    final s = sh[e.id];
    int scale(int v) => e.amount == 0 ? 0 : jsRound(v * e.baseAmount / e.amount);
    if (s == null || s.isEmpty) {
      paid['me'] = (paid['me'] ?? 0) + e.baseAmount;
      owed['me'] = (owed['me'] ?? 0) + e.baseAmount;
      continue;
    }
    for (final x in s) {
      final k = x.personId ?? 'me';
      participants.add(k);
      paid[k] = (paid[k] ?? 0) + scale(x.paid);
      owed[k] = (owed[k] ?? 0) + scale(x.owed);
    }
  }
  final perPerson = [
    for (final id in participants)
      TripPerson(id, id == 'me' ? 'You' : (names[id] ?? 'Someone'), paid[id] ?? 0, owed[id] ?? 0, net[id] ?? 0),
  ];
  final dayMap = <String, ({int total, int count})>{};
  for (final e in list) {
    final d = dayMap[e.date] ?? (total: 0, count: 0);
    dayMap[e.date] = (total: d.total + e.baseAmount, count: d.count + 1);
  }
  final byDay = sortStable([for (final MapEntry(:key, :value) in dayMap.entries) (date: key, total: value.total, count: value.count)],
      (a, b) => a.date.compareTo(b.date) < 0 ? -1 : 1);
  final catMap = <String, int>{};
  for (final e in list) {
    catMap[e.categoryId ?? ''] = (catMap[e.categoryId ?? ''] ?? 0) + e.baseAmount;
  }
  final byCategory = sortStable([for (final MapEntry(:key, :value) in catMap.entries) (id: key, total: value)], (a, b) => b.total - a.total);
  final rawDays = ev.end != null ? daysBetween(ev.start, ev.end!) + 1 : byDay.length;
  final days = rawDays < 1 ? 1 : rawDays;
  final avg = list.isEmpty ? 0 : total / list.length;
  final review = [
    for (final e in entries)
      if (!e.deleted &&
          e.eventId == ev.id &&
          (tripExcludedKinds.contains(e.kind) ||
              (list.length > 4 && e.baseAmount > avg * 4) ||
              e.date.compareTo(ev.start) < 0 ||
              (ev.end != null && ev.end!.isNotEmpty && e.date.compareTo(ev.end!) > 0)))
        e,
  ];
  final food = {for (final c in categories) if (_foodName.hasMatch(c.name)) c.id};
  ({String date, int total})? priciest;
  for (final d in byDay) {
    if (priciest == null || d.total > priciest.total) priciest = (date: d.date, total: d.total);
  }
  final treats = [for (final e in list) if (e.categoryId != null && food.contains(e.categoryId)) e];
  final dinnerCount = treats.where((e) => _dinnerWord.hasMatch('${e.note} ${e.merchant ?? ''}')).length;
  Entry? cheapest;
  for (final e in treats) {
    if (cheapest == null || e.baseAmount < cheapest.baseAmount) cheapest = e;
  }
  return TripSummary(
    total: total,
    mine: mine,
    budget: ev.budget,
    days: days,
    perPerson: perPerson,
    payments: simplify(net),
    byDay: byDay,
    byCategory: byCategory,
    review: review,
    priciestDay: priciest,
    dinners: dinnerCount == 0 ? treats.length : dinnerCount,
    cheapestTreat: cheapest,
    perPersonPerDay: jsRound(total / (participants.isEmpty ? 1 : participants.length) / days),
  );
}
