// Dart copy of shared/src/free.ts: Free to spend till month end, where your money sits, and the month
// report. Rules in docs/MONEY-MODEL.md. All amounts in base-currency minor units. Pinned by
// spec/cases/free.json and spec/cases/month_report.json.

import '../schema/entities.g.dart';
import 'dates.dart';
import 'friends.dart' as friends;
import 'js.dart';
import 'ledger.dart';
import 'lineup.dart';
import 'owed.dart';

class FreeData {
  final String baseCurrency;
  final List<Account> accounts;
  final List<Entry> entries;
  final List<Share> shares;
  final List<Iou> ious;
  final List<Source> sources;
  final List<Planned> planned;
  final List<LineupItem> lineup;
  final List<Owed> owed;
  final List<Investment> investments;
  final List<MonthPlan> plans;
  final List<Goal> goals;

  /// Friends, for names in "you owe" lines (optional).
  final List<Person> people;
  const FreeData({
    required this.baseCurrency,
    this.accounts = const [],
    this.entries = const [],
    this.shares = const [],
    this.ious = const [],
    this.sources = const [],
    this.planned = const [],
    this.lineup = const [],
    this.owed = const [],
    this.investments = const [],
    this.plans = const [],
    this.goals = const [],
    this.people = const [],
  });
}

List<T> _live<T>(List<T> l, bool Function(T) deleted) => l.where((x) => !deleted(x)).toList();
const _spendable = {'bank', 'cash', 'upi_wallet'};

/// Entries that build something or pay a debt down are not spending.
bool isTowardsFuture(Entry e) => e.forKind == 'owed' || e.forKind == 'investment' || e.forKind == 'goal';

class FreeLine {
  final String id;
  final String name;
  final int amount;
  final String? date;
  final String? accountId;

  /// What it is: source, planned, lineup, owed, investment, plan, goal, friend.
  final String kind;
  const FreeLine({required this.id, required this.name, required this.amount, this.date, this.accountId, required this.kind});
  Map<String, Object?> toJson() =>
      {'id': id, 'name': name, 'amount': amount, if (date != null) 'date': date, if (accountId != null) 'accountId': accountId, 'kind': kind};
}

class AccountView {
  final String id;
  final String name;
  final String kind;
  final int balance;
  final int min;

  /// Held in this account for things paid from it (Lineup, must-pay, planned).
  final int held;

  /// balance − min − held (bank/cash); for cards, owes now + still to land on it before the bill.
  final int free;
  final bool short;
  const AccountView(this.id, this.name, this.kind, this.balance, this.min, this.held, this.free, this.short);
  Map<String, Object?> toJson() =>
      {'id': id, 'name': name, 'kind': kind, 'balance': balance, 'min': min, 'held': held, 'free': free, 'short': short};
}

class Warning {
  /// late, short, negative, below_min.
  final String kind;

  /// Plain fallback text; clients build their own from the fields below (money formatting).
  final String text;
  final String? ref;
  final int? amount;
  final String? date;
  final List<String>? items;
  const Warning(this.kind, this.text, {this.ref, this.amount, this.date, this.items});
  Map<String, Object?> toJson() => {
        'kind': kind,
        'text': text,
        if (ref != null) 'ref': ref,
        if (amount != null) 'amount': amount,
        if (date != null) 'date': date,
        if (items != null) 'items': items,
      };
}

class Jars {
  final int minimums, lineup, must, planned, goals, free;
  const Jars(this.minimums, this.lineup, this.must, this.planned, this.goals, this.free);
  Map<String, Object?> toJson() =>
      {'minimums': minimums, 'lineup': lineup, 'must': must, 'planned': planned, 'goals': goals, 'free': free};
}

class Free {
  final String today;
  final String monthEnd;
  final int daysLeft;

  /// Bank + cash + wallets, minus what cards owe.
  final int inAccounts;

  /// Money you can actually touch today: in accounts above their minimums (no income still to come).
  final int availableNow;
  final List<FreeLine> coming;
  final int comingTotal;
  final List<FreeLine> late;
  final List<FreeLine> maybe;
  final int minimums;
  final List<FreeLine> lineup;
  final int lineupTotal;
  final List<FreeLine> must;
  final int mustTotal;
  final List<FreeLine> planned;
  final int plannedTotal;
  final int goalsTotal;
  final int free;
  final int perDay;

  /// You'll have = inAccounts + comingTotal, split into jars that add up to it.
  final Jars jars;
  final List<AccountView> accounts;
  final List<Warning> warnings;
  const Free({
    required this.today, required this.monthEnd, required this.daysLeft, required this.inAccounts, required this.availableNow,
    required this.coming, required this.comingTotal, required this.late, required this.maybe, required this.minimums,
    required this.lineup, required this.lineupTotal, required this.must, required this.mustTotal, required this.planned,
    required this.plannedTotal, required this.goalsTotal, required this.free, required this.perDay, required this.jars,
    required this.accounts, required this.warnings,
  });

  Map<String, Object?> toJson() {
    List<Object?> l(List<FreeLine> x) => [for (final i in x) i.toJson()];
    return {
      'today': today, 'monthEnd': monthEnd, 'daysLeft': daysLeft, 'inAccounts': inAccounts, 'availableNow': availableNow,
      'coming': l(coming), 'comingTotal': comingTotal, 'late': l(late), 'maybe': l(maybe), 'minimums': minimums,
      'lineup': l(lineup), 'lineupTotal': lineupTotal, 'must': l(must), 'mustTotal': mustTotal, 'planned': l(planned),
      'plannedTotal': plannedTotal, 'goalsTotal': goalsTotal, 'free': free, 'perDay': perDay, 'jars': jars.toJson(),
      'accounts': [for (final a in accounts) a.toJson()], 'warnings': [for (final w in warnings) w.toJson()],
    };
  }
}

/// When a recurring source is expected in month "YYYY-MM": its usual day, or the date it was moved to for
/// that month. Null when it was marked as not coming that month.
String? sourceDate(Source s, String month) {
  if (s.overrideMonth == month) return s.overrideDate;
  final day = s.day;
  return day != null && day != 0 ? dayInMonth('$month-01', day) : null;
}

int _repeatStep(String repeat) => switch (repeat) { 'monthly' => 1, 'quarterly' => 3, 'yearly' => 12, _ => 0 };

/// Dates a planned item falls on within [from, to]. One-off items that are overdue count on `from`.
List<String> _plannedDates(Planned p, String from, String to) {
  final step = _repeatStep(p.repeat);
  if (step == 0) return p.date.compareTo(to) <= 0 ? [p.date] : [];
  final out = <String>[];
  for (var i = 0, date = p.date; date.compareTo(to) <= 0 && i < 600; i++, date = addMonths(p.date, step * i)) {
    if (date.compareTo(from) >= 0) out.add(date);
  }
  return out;
}

int _sum(List<FreeLine> l) => l.fold(0, (s, x) => s + x.amount);

Free freeToSpend(FreeData d, String today) {
  final base = d.baseCurrency;
  final month = today.substring(0, 7);
  final from = monthStart(today);
  final end = monthEnd(today);
  final entries = _live(d.entries, (e) => e.deleted);
  final ious = _live(d.ious, (i) => i.deleted);
  final accounts = d.accounts.where((a) => !a.deleted && !a.archived && a.currency == base).toList();

  // Money now.
  var inAccounts = 0;
  var minimums = 0;
  final balances = <String, int>{};
  for (final a in accounts) {
    if (!_spendable.contains(a.kind) && a.kind != 'credit_card') continue;
    final b = balanceOf(a, entries, ious);
    balances[a.id] = b;
    inAccounts += b; // cards are negative when they owe
    if (_spendable.contains(a.kind)) minimums += a.minBalance ?? 0;
  }

  // Income still coming, late, maybe.
  final coming = <FreeLine>[];
  final late = <FreeLine>[];
  final maybe = <FreeLine>[];
  for (final s in _live(d.sources, (s) => s.deleted)) {
    final expected = s.expected;
    if (!s.recurring || expected == null || expected == 0 || s.day == null || s.day == 0 || s.archived || s.direction != 'income') continue;
    final date = sourceDate(s, month);
    final received = entries.any((e) => e.sourceId == s.id && e.date.substring(0, 7) == month && isMoneyIn(e));
    if (received || date == null) continue;
    final line = FreeLine(id: s.id, name: s.name, amount: expected, date: date, kind: 'source');
    (date.compareTo(today) >= 0 ? coming : late).add(line);
  }
  final plannedOut = <FreeLine>[];
  for (final p in _live(d.planned, (p) => p.deleted)) {
    if (!p.active || p.currency != base) continue;
    for (final date in _plannedDates(p, from, end)) {
      final paid = p.repeat == 'none'
          ? entries.any((e) => e.forKind == 'planned' && e.forId == p.id)
          : paidInMonth(entries, 'planned', p.id, date.substring(0, 7)) > 0;
      if (paid) continue;
      final line = FreeLine(id: p.id, name: p.name, amount: p.amount, date: date, accountId: p.accountId, kind: 'planned');
      if (p.direction == 'expense') {
        plannedOut.add(line); // counted in full: no overspending on hope
      } else if (p.sure == false) {
        maybe.add(line);
      } else if (date.compareTo(today) >= 0) {
        coming.add(line);
      } else {
        late.add(line);
      }
    }
  }

  // Lineup needed by month end.
  final lineup = <FreeLine>[];
  for (final i in _live(d.lineup, (i) => i.deleted)) {
    if (!i.active || i.currency != base) continue;
    final need = LineupMath.of(i).neededBy(end);
    if (need > 0) lineup.add(FreeLine(id: i.id, name: i.name, amount: need, date: i.endsOn, accountId: i.accountId, kind: 'lineup'));
  }

  // Must-pay: EMIs and fixed investments still due this month.
  final must = <FreeLine>[];
  final owed = _live(d.owed, (o) => o.deleted);
  final investments = _live(d.investments, (i) => i.deleted);
  for (final o in owed) {
    final left = owedMustLeft(o, entries, month);
    final due = o.dueDay;
    if (left > 0) {
      must.add(FreeLine(
          id: o.id, name: o.name, amount: left, date: due != null && due != 0 ? dayInMonth(today, due) : null, accountId: o.accountId, kind: 'owed'));
    }
  }
  for (final inv in investments) {
    final left = investmentMustLeft(inv, entries, month);
    final day = inv.day;
    if (left > 0) {
      must.add(FreeLine(
          id: inv.id, name: inv.name, amount: left, date: day != null && day != 0 ? dayInMonth(today, day) : null, accountId: inv.accountId,
          kind: 'investment'));
    }
  }

  // Money you owe friends (a friend paid a bill, you borrowed) is promised: held back like must-pay.
  final owedToFriends = friends.balances(entries, _live(d.shares, (s) => s.deleted), ious).entries.where((e) => e.value < 0);
  for (final MapEntry(key: personId, value: v) in owedToFriends) {
    final name = d.people.where((p) => p.id == personId).firstOrNull?.name ?? 'A friend';
    must.add(FreeLine(id: personId, name: 'You owe $name', amount: -v, kind: 'friend'));
  }

  // Planned: planned expenses + this month's plans.
  final planned = [...plannedOut];
  for (final p in _live(d.plans, (p) => p.deleted)) {
    if (p.month != month) continue;
    final left = planLeft(p, entries, owed, investments);
    if (left <= 0) continue;
    final ({String name, String? accountId})? target = p.targetKind == 'owed'
        ? owed.where((o) => o.id == p.targetId).map((o) => (name: o.name, accountId: o.accountId)).firstOrNull
        : investments.where((i) => i.id == p.targetId).map((i) => (name: i.name, accountId: i.accountId)).firstOrNull;
    planned.add(FreeLine(id: p.id, name: target != null ? '${target.name} (plan)' : 'Plan', amount: left, accountId: target?.accountId, kind: 'plan'));
  }

  final goalsTotal = d.goals
      .where((g) => !g.deleted && !g.archived && g.kind == 'envelope' && g.currency == base)
      .fold(0, (s, g) => s + g.saved);
  final comingTotal = _sum(coming);
  final lineupTotal = _sum(lineup);
  final mustTotal = _sum(must);
  final plannedTotal = _sum(planned);
  final free = inAccounts + comingTotal - minimums - lineupTotal - mustTotal - plannedTotal - goalsTotal;
  final dl = daysBetween(today, end) + 1;
  final daysLeft = dl > 1 ? dl : 1;

  // Per account.
  final heldBy = <String, int>{};
  final holds = [...lineup, ...must, ...planned];
  for (final l in holds) {
    final id = l.accountId;
    if (id != null && id.isNotEmpty) heldBy[id] = (heldBy[id] ?? 0) + l.amount;
  }
  final views = <AccountView>[];
  final warnings = <Warning>[];
  for (final a in accounts) {
    final balance = balances[a.id];
    if (balance == null) continue;
    final held = heldBy[a.id] ?? 0;
    if (a.kind == 'credit_card') {
      views.add(AccountView(a.id, a.name, a.kind, balance, 0, held, -(balance < 0 ? balance : 0) + held, false));
      continue;
    }
    final min = a.minBalance ?? 0;
    final f = balance - min - held;
    views.add(AccountView(a.id, a.name, a.kind, balance, min, held, f, f < 0 && held > 0));
    if (balance < min && held == 0) {
      // Below its minimum (or below zero) with nothing due from it: usually a transfer in that isn't recorded.
      warnings.add(Warning('below_min', '${a.name} is ${min - balance} below its minimum', ref: a.id, amount: min - balance));
    }
    if (f < 0 && held > 0) {
      final fromIt = sortStable(holds.where((l) => l.accountId == a.id).toList(), (x, y) => (x.date ?? '9999').compareTo(y.date ?? '9999'));
      final date = fromIt.where((l) => l.date != null).firstOrNull?.date;
      final names = [for (final l in fromIt) l.name];
      warnings.add(Warning('short', '${a.name} needs ${-f} more${date != null ? ' by $date' : ''} for ${names.join(', ')}',
          ref: a.id, amount: -f, date: date, items: names));
    }
  }
  for (final l in late) {
    warnings.add(Warning('late', '${l.name} was due ${l.date} and has not arrived', ref: l.id, amount: l.amount, date: l.date));
  }
  if (free < 0) warnings.add(Warning('negative', 'Short this month', amount: -free));

  return Free(
    today: today, monthEnd: end, daysLeft: daysLeft, inAccounts: inAccounts, availableNow: inAccounts - minimums, coming: coming,
    comingTotal: comingTotal, late: late, maybe: maybe, minimums: minimums, lineup: lineup, lineupTotal: lineupTotal, must: must,
    mustTotal: mustTotal, planned: planned, plannedTotal: plannedTotal, goalsTotal: goalsTotal, free: free,
    perDay: jsRound(free / daysLeft), jars: Jars(minimums, lineupTotal, mustTotal, plannedTotal, goalsTotal, free),
    accounts: views, warnings: warnings,
  );
}

class MonthReport {
  final String month;
  final int inSum;
  final int oneOff;

  /// Everyday spending (my share), Lineup's accrued share, loan interest and money written off.
  final int gone;

  /// Lent money you forgave this month (part of gone).
  final int writtenOff;
  final int goneDaily;
  final int goneLineup;
  final int interest;
  final int debtDown;
  final int built;
  final int lent;
  final int transfers;
  const MonthReport({
    required this.month, required this.inSum, required this.oneOff, required this.gone, required this.writtenOff,
    required this.goneDaily, required this.goneLineup, required this.interest, required this.debtDown, required this.built,
    required this.lent, required this.transfers,
  });
  Map<String, Object?> toJson() => {
        'month': month, 'in': inSum, 'oneOff': oneOff, 'gone': gone, 'goneDaily': goneDaily, 'goneLineup': goneLineup,
        'interest': interest, 'writtenOff': writtenOff, 'debtDown': debtDown, 'built': built, 'lent': lent, 'transfers': transfers,
      };
}

/// The month so far (or a whole past month). Lineup's share counts up to `today` when the month is the
/// current one, so day 5 shows five days of renewals, not the whole month.
MonthReport monthReport(FreeData d, String month, [String? today]) {
  final from = '$month-01';
  final to = monthEnd(from);
  final shares = sharesByEntry(d.shares);
  var inSum = 0, oneOff = 0, goneDaily = 0, interest = 0, owedPaid = 0, built = 0, transfers = 0;
  for (final e in d.entries) {
    if (e.deleted || e.date.compareTo(from) < 0 || e.date.compareTo(to) > 0) continue;
    final moneyIn = e.kind == 'income' || e.kind == 'refund';
    if (moneyIn && (e.forKind == 'investment' || e.forKind == 'goal')) {
      // Money taken out of an investment: not income, it un-builds.
      built -= e.baseAmount;
    } else if (moneyIn) {
      inSum += e.baseAmount;
      if (e.oneOff == true) oneOff += e.baseAmount;
    } else if (isQuiet(e)) {
      transfers += e.baseAmount;
    } else if (isSpending(e)) {
      if (e.forKind == 'owed') {
        owedPaid += e.baseAmount;
        interest += e.interest ?? 0;
      } else if (e.forKind == 'investment' || e.forKind == 'goal') {
        built += e.baseAmount;
      } else if (e.forKind != 'lineup') {
        goneDaily += myBaseAmount(e, shares);
      }
    }
  }
  final until = today != null && today.substring(0, 7) == month ? addDays(today, 1) : addDays(to, 1);
  final goneLineup = d.lineup
      .where((i) => !i.deleted && i.currency == d.baseCurrency)
      .fold(0, (s, i) => s + LineupMath.of(i).accrualBetween(from, until));
  var lent = 0;
  var writtenOff = 0;
  for (final i in d.ious) {
    if (i.deleted || i.date.compareTo(from) < 0 || i.date.compareTo(to) > 0) continue;
    if (i.kind == 'lent') lent += i.amount;
    if (i.kind == 'settle_received') lent -= i.amount;
    if (i.kind == 'forgave') {
      lent -= i.amount;
      writtenOff += i.amount;
    }
  }
  final debt = owedPaid - interest;
  return MonthReport(
    month: month, inSum: inSum, oneOff: oneOff, gone: goneDaily + goneLineup + interest + writtenOff, goneDaily: goneDaily,
    goneLineup: goneLineup, interest: interest, writtenOff: writtenOff, debtDown: debt > 0 ? debt : 0, built: built, lent: lent,
    transfers: transfers,
  );
}
