// Dart copy of shared/src/planning.ts: Coming up, totals, insights, late income and the statement (Free to
// spend lives in free.dart). All results in base-currency minor units. Pinned by spec/cases/coming_up.json
// and spec/cases/planning.json.

import '../schema/entities.g.dart';
import 'cards.dart';
import 'dates.dart';
import 'free.dart';
import 'js.dart';
import 'ledger.dart';
import 'lineup.dart';
import 'owed.dart';

class PlanData {
  final Settings settings;
  final List<Account> accounts;
  final List<Entry> entries;
  final List<Share> shares;
  final List<Planned> planned;
  final List<Source> sources;
  final List<Subscription> subscriptions;
  final List<Owed> owed;
  final List<Investment> investments;
  final List<Iou> ious;
  final List<Category> categories;

  /// Lineup items (renewals, things that run out, yearly bills).
  final List<LineupItem> lineup;
  const PlanData({
    required this.settings,
    this.accounts = const [],
    this.entries = const [],
    this.shares = const [],
    this.planned = const [],
    this.sources = const [],
    this.subscriptions = const [],
    this.owed = const [],
    this.investments = const [],
    this.ious = const [],
    this.categories = const [],
    this.lineup = const [],
  });
}

const _liquid = {'bank', 'cash', 'upi_wallet'};

class ComingItem {
  final String date;
  final String name;

  /// Signed: + in, − out. Base currency.
  final int amount;

  /// planned, source, subscription, card_bill, owed, investment, lineup.
  final String kind;
  final String meta;
  final String? ref;
  const ComingItem(this.date, this.name, this.amount, this.kind, this.meta, this.ref);
  Map<String, Object?> toJson() => {'date': date, 'name': name, 'amount': amount, 'kind': kind, 'meta': meta, 'ref': ref};
}

class BalancePoint {
  final String date;
  int balance;
  BalancePoint(this.date, this.balance);
  Map<String, Object?> toJson() => {'date': date, 'balance': balance};
}

class ComingUp {
  final int start;
  final List<ComingItem> items;

  /// Projected balance at the end of each day with movement, in order.
  final List<BalancePoint> points;
  final BalancePoint lowest;
  final int end;
  const ComingUp(this.start, this.items, this.points, this.lowest, this.end);
  Map<String, Object?> toJson() => {
        'start': start,
        'items': [for (final i in items) i.toJson()],
        'points': [for (final p in points) p.toJson()],
        'lowest': lowest.toJson(),
        'end': end,
      };
}

int _repeatStep(String repeat) => switch (repeat) { 'monthly' => 1, 'quarterly' => 3, 'yearly' => 12, _ => 0 };

Account? _account(List<Account> l, String? id) => l.where((a) => a.id == id).firstOrNull;

/// Projected balance of everyday accounts (bank, cash, UPI wallets in base currency) for the next `days`.
ComingUp comingUp(PlanData d, String today, [int days = 30]) {
  final end = addDays(today, days);
  final base = d.settings.baseCurrency;
  final entries = d.entries.where((e) => !e.deleted).toList();
  final items = <ComingItem>[];
  bool within(String date) => date.compareTo(today) > 0 && date.compareTo(end) <= 0;
  final months = (days / 28).ceil() + 1;

  for (final p in d.planned) {
    if (p.deleted || !p.active || p.currency != base) continue;
    final step = _repeatStep(p.repeat);
    for (var date = p.date, i = 0; date.compareTo(end) <= 0 && i < 60; i++, date = step != 0 ? addMonths(p.date, step * i) : '9999') {
      if (within(date)) {
        items.add(ComingItem(date, p.name, p.direction == 'income' ? p.amount : -p.amount, 'planned', p.repeat == 'none' ? 'Planned' : 'Fixed', p.id));
      }
      if (step == 0) break;
    }
  }
  for (final s in d.sources) {
    final expected = s.expected;
    if (s.deleted || !s.recurring || expected == null || expected == 0 || s.day == null || s.day == 0 || s.archived) continue;
    for (var m = 0; m <= months; m++) {
      final date = sourceDate(s, addMonths(today, m).substring(0, 7));
      if (date == null || !within(date)) continue;
      final received = entries.any((e) => e.sourceId == s.id && e.date.substring(0, 7) == date.substring(0, 7));
      if (received) continue;
      items.add(ComingItem(date, s.name, s.direction == 'income' ? expected : -expected, 'source', 'Expected', s.id));
    }
  }
  for (final s in d.subscriptions) {
    if (s.deleted || s.status != 'active' || s.currency != base) continue;
    // Card-paid subscriptions arrive through the card bill.
    if (_account(d.accounts, s.accountId)?.kind == 'credit_card') continue;
    final st = _repeatStep(s.period);
    final step = st == 0 ? 1 : st;
    for (var i = 0, date = s.nextDate; date.compareTo(end) <= 0 && i < 24; i++, date = addMonths(s.nextDate, step * i)) {
      if (within(date)) items.add(ComingItem(date, s.name, -s.amount, 'subscription', 'Subscription', s.id));
    }
  }
  for (final it in d.lineup) {
    if (it.deleted || !it.active || it.currency != base) continue;
    if (_account(d.accounts, it.accountId)?.kind == 'credit_card') continue;
    final step = it.usualDays > 1 ? it.usualDays : 1;
    for (var date = it.endsOn, n = 0; date.compareTo(end) <= 0 && n < 60; n++, date = addDays(date, step)) {
      if (within(date)) {
        final meta = switch (it.kind) { 'auto' => 'Charges itself', 'runs_out' => 'Likely runs out', 'bill' => 'Bill', _ => 'Likely renewal' };
        items.add(ComingItem(date, it.name, -it.usualAmount, 'lineup', meta, it.id));
      }
    }
  }
  final liveOwed = d.owed.where((o) => !o.deleted).toList();
  for (final card in d.accounts) {
    if (card.deleted || card.kind != 'credit_card' || card.archived || card.currency != base) continue;
    final sum = cardSummary(card, entries, liveOwed, today);
    final billDue = sum.used - sum.emiOwed;
    final due = sum.dueDate;
    if (due != null && within(due) && billDue > 0) {
      items.add(ComingItem(due, '${card.name} bill', -billDue, 'card_bill', 'Statement · card ··${card.last4 ?? ''}', card.id));
    }
  }
  for (final o in liveOwed) {
    final dueDay = o.dueDay;
    if (!o.active || o.mustAmount <= 0 || dueDay == null || dueDay == 0 || o.left <= 0) continue;
    if (_account(d.accounts, o.accountId)?.kind == 'credit_card') continue; // arrives through the card bill
    for (var m = 0; m <= months; m++) {
      final date = dayInMonth(addMonths(today, m), dueDay);
      // Already paid that month, or paid ahead: nothing left to come.
      final left = owedMustLeft(o, entries, date.substring(0, 7));
      if (within(date) && left > 0) items.add(ComingItem(date, '${o.name} EMI', -left, 'owed', 'Must pay', o.id));
    }
  }
  for (final inv in d.investments) {
    final day = inv.day;
    if (inv.deleted || !inv.active || inv.mode != 'fixed' || day == null || day == 0) continue;
    for (var m = 0; m <= months; m++) {
      final date = dayInMonth(addMonths(today, m), day);
      final left = investmentMustLeft(inv, entries, date.substring(0, 7));
      if (within(date) && left > 0) items.add(ComingItem(date, inv.name, -left, 'investment', 'Fixed', inv.id));
    }
  }
  sortStable(items, (a, b) => a.date == b.date ? a.amount - b.amount : a.date.compareTo(b.date));

  final ious = d.ious.where((i) => !i.deleted).toList();
  final start = d.accounts
      .where((a) => !a.deleted && _liquid.contains(a.kind) && !a.archived && a.currency == base)
      .fold(0, (s, a) => s + balanceOf(a, entries, ious));
  var bal = start;
  final points = [BalancePoint(today, start)];
  var lowest = BalancePoint(today, start);
  for (final it in items) {
    bal += it.amount;
    final last = points.last;
    if (last.date == it.date) {
      last.balance = bal;
    } else {
      points.add(BalancePoint(it.date, bal));
    }
    if (bal < lowest.balance) lowest = BalancePoint(it.date, bal);
  }
  return ComingUp(start, items, points, lowest, bal);
}

class MonthTotals {
  final int spent;
  final int earned;
  final Map<String, int> byCategory;
  const MonthTotals(this.spent, this.earned, this.byCategory);
  Map<String, Object?> toJson() => {'spent': spent, 'earned': earned, 'byCategory': plainMap(byCategory)};
}

/// My spending and income in [from, to], split entries counted at my share. Loan and investment payments are not spending.
MonthTotals totals(List<Entry> entries, List<Share> shareList, String from, String to) {
  final shares = sharesByEntry(shareList);
  final byCategory = <String, int>{};
  var spent = 0, earned = 0;
  for (final e in entries) {
    if (e.deleted || e.date.compareTo(from) < 0 || e.date.compareTo(to) > 0) continue;
    if (isSpending(e) && !isTowardsFuture(e)) {
      final v = myBaseAmount(e, shares);
      spent += v;
      final c = e.categoryId ?? '';
      byCategory[c] = (byCategory[c] ?? 0) + v;
    } else if ((e.kind == 'income' || e.kind == 'refund') && !isTowardsFuture(e)) {
      earned += e.baseAmount;
    }
  }
  return MonthTotals(spent, earned, byCategory);
}

class CategoryLine {
  final String id;
  final int total;
  final int usual;
  const CategoryLine(this.id, this.total, this.usual);
  Map<String, Object?> toJson() => {'id': id, 'total': total, 'usual': usual};
}

class Insights {
  final String from;
  final String to;
  final int spent;
  final int earned;
  final int kept;
  final List<CategoryLine> categories;
  final List<CategoryLine> aboveUsual;
  final Map<String, int> byTag;

  /// Month totals across the year containing `to`, for "cheaper months".
  final List<({String month, int spent, int earned})> months;

  /// Accrual view of the lineup for the month ending `to`, as of `today`.
  final LineupMonth lineup;
  const Insights(this.from, this.to, this.spent, this.earned, this.kept, this.categories, this.aboveUsual, this.byTag, this.months, this.lineup);
  Map<String, Object?> toJson() => {
        'from': from, 'to': to, 'spent': spent, 'earned': earned, 'kept': kept,
        'categories': [for (final c in categories) c.toJson()],
        'aboveUsual': [for (final c in aboveUsual) c.toJson()],
        'byTag': plainMap(byTag),
        'months': [for (final m in months) {'month': m.month, 'spent': m.spent, 'earned': m.earned}],
        'lineup': lineup.toJson(),
      };
}

Insights insights(PlanData d, String from, String to, [String? today]) {
  final asOf = today ?? to;
  final shares = sharesByEntry(d.shares);
  final t = totals(d.entries, d.shares, from, to);
  final sp = jsRound(daysBetween(from, to) / 30);
  final span = sp > 1 ? sp : 1;
  // Usual per category: the same span repeated over the three spans before.
  final usualByCat = <String, double>{};
  for (var i = 1; i <= 3; i++) {
    final pf = addMonths(from, -span * i);
    final pt = addDays(addMonths(from, -span * (i - 1)), -1);
    for (final MapEntry(key: c, value: v) in totals(d.entries, d.shares, pf, pt).byCategory.entries) {
      usualByCat[c] = (usualByCat[c] ?? 0) + v / 3;
    }
  }
  final categories = sortStable([
    for (final MapEntry(key: id, value: total) in t.byCategory.entries) CategoryLine(id, total, jsRound(usualByCat[id] ?? 0)),
  ], (a, b) => b.total - a.total);
  final aboveUsual = categories.where((c) => c.usual > 0 && c.total > c.usual * 1.2 && c.total - c.usual > 50000).toList();
  final byTag = <String, int>{};
  for (final e in d.entries) {
    if (e.deleted || e.date.compareTo(from) < 0 || e.date.compareTo(to) > 0 || !isSpending(e) || isTowardsFuture(e)) continue;
    final v = myBaseAmount(e, shares);
    for (final tag in e.tags) {
      byTag[tag] = (byTag[tag] ?? 0) + v;
    }
  }
  final year = to.substring(0, 4);
  final months = [
    for (var i = 0; i < 12; i++)
      () {
        final m = '$year-${'${i + 1}'.padLeft(2, '0')}-01';
        final mt = totals(d.entries, d.shares, m, monthEnd(m));
        return (month: m.substring(0, 7), spent: mt.spent, earned: mt.earned);
      }(),
  ];
  return Insights(from, to, t.spent, t.earned, t.earned - t.spent, categories, aboveUsual, byTag, months,
      lineupMonth(d.lineup.where((i) => !i.deleted).toList(), asOf.compareTo(to) < 0 ? asOf : to));
}

class LateSource {
  final Source source;
  final String due;
  final int daysLate;
  const LateSource(this.source, this.due, this.daysLate);
  Map<String, Object?> toJson() => {'source': source.toJson(), 'due': due, 'daysLate': daysLate};
}

/// Recurring income that has not arrived within its grace days this month.
List<LateSource> lateSources(List<Source> sources, List<Entry> entries, String today) {
  final out = <LateSource>[];
  for (final s in sources) {
    if (s.deleted || !s.recurring || s.day == null || s.day == 0 || s.direction != 'income' || s.archived) continue;
    final due = sourceDate(s, today.substring(0, 7));
    if (due == null) continue;
    final late = daysBetween(due, today) - s.graceDays;
    if (late <= 0) continue;
    final words = [for (final k in s.keywords) k.toLowerCase()];
    final from = monthStart(today);
    final arrived = entries.any((e) =>
        !e.deleted &&
        isMoneyIn(e) &&
        e.date.compareTo(from) >= 0 &&
        (e.sourceId == s.id || words.any((w) => '${e.note} ${e.merchant ?? ''}'.toLowerCase().contains(w))));
    if (!arrived) out.add(LateSource(s, due, daysBetween(due, today)));
  }
  return out;
}

class StatementFilters {
  final String from;
  final String to;

  /// both, income, expense.
  final String direction;
  final String? sourceId;
  final String? categoryId;
  final String? tag;
  final String? accountId;
  const StatementFilters({required this.from, required this.to, this.direction = 'both', this.sourceId, this.categoryId, this.tag, this.accountId});
}

class Statement {
  final List<Entry> rows;
  final int inSum;
  final int out;
  final int kept;

  /// Kept per ₹100 that came in.
  final int keptPer100;
  final List<({String month, int inSum, int out, int kept})> byMonth;
  final Map<String, int> inBySource;
  final Map<String, int> outByCategory;
  final Map<String, int> tagTotals;
  const Statement(this.rows, this.inSum, this.out, this.kept, this.keptPer100, this.byMonth, this.inBySource, this.outByCategory, this.tagTotals);
  Map<String, Object?> toJson() => {
        'rows': [for (final e in rows) e.toJson()],
        'in': inSum, 'out': out, 'kept': kept, 'keptPer100': keptPer100,
        'byMonth': [for (final m in byMonth) {'month': m.month, 'in': m.inSum, 'out': m.out, 'kept': m.kept}],
        'inBySource': plainMap(inBySource), 'outByCategory': plainMap(outByCategory), 'tagTotals': plainMap(tagTotals),
      };
}

Statement statement(List<Entry> entries, StatementFilters f) {
  final rows = sortStable(
    entries.where((e) {
      if (e.deleted || e.date.compareTo(f.from) < 0 || e.date.compareTo(f.to) > 0) return false;
      final isIn = e.kind == 'income' || e.kind == 'refund';
      final isOut = isSpending(e) && !isTowardsFuture(e);
      if (!isIn && !isOut) return false;
      if (f.direction == 'income' && !isIn) return false;
      if (f.direction == 'expense' && !isOut) return false;
      if (f.sourceId != null && e.sourceId != f.sourceId) return false;
      if (f.categoryId != null && e.categoryId != f.categoryId) return false;
      if (f.tag != null && !e.tags.contains(f.tag)) return false;
      if (f.accountId != null && e.accountId != f.accountId) return false;
      return true;
    }).toList(),
    (a, b) => b.date.compareTo(a.date),
  );
  var tin = 0, tout = 0;
  final months = <String, ({int inSum, int out})>{};
  final inBySource = <String, int>{};
  final outByCategory = <String, int>{};
  final tagTotals = <String, int>{};
  for (final e in rows) {
    final m = e.date.substring(0, 7);
    var mm = months[m] ?? (inSum: 0, out: 0);
    if (isSpending(e)) {
      tout += e.baseAmount;
      mm = (inSum: mm.inSum, out: mm.out + e.baseAmount);
      final c = e.categoryId ?? '';
      outByCategory[c] = (outByCategory[c] ?? 0) + e.baseAmount;
    } else {
      tin += e.baseAmount;
      mm = (inSum: mm.inSum + e.baseAmount, out: mm.out);
      final s = e.sourceId ?? '';
      inBySource[s] = (inBySource[s] ?? 0) + e.baseAmount;
    }
    for (final t in e.tags) {
      tagTotals[t] = (tagTotals[t] ?? 0) + e.baseAmount;
    }
    months[m] = mm;
  }
  final byMonth = [
    for (final k in (months.keys.toList()..sort())) (month: k, inSum: months[k]!.inSum, out: months[k]!.out, kept: months[k]!.inSum - months[k]!.out),
  ];
  return Statement(rows, tin, tout, tin - tout, tin > 0 ? jsRound((tin - tout) * 100 / tin) : 0, byMonth, inBySource, outByCategory, tagTotals);
}
