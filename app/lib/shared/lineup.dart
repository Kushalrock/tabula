// Dart copy of shared/src/lineup.ts (accrual for the Lineup). Pinned by spec/cases/lineup.json.

import '../schema/entities.g.dart';
import 'dates.dart';
import 'js.dart';

int _daysBetween(String a, String b) => daysBetween(a, b);

String _monthEnd(String date) => monthEnd(date);

class LineupMath {
  final String startedOn;
  final String endsOn;
  final int usualAmount;
  final int usualDays;
  final bool active;
  final int setAside;
  const LineupMath({
    required this.startedOn,
    required this.endsOn,
    required this.usualAmount,
    required this.usualDays,
    required this.active,
    required this.setAside,
  });

  factory LineupMath.of(LineupItem i) => LineupMath(
        startedOn: i.startedOn, endsOn: i.endsOn, usualAmount: i.usualAmount, usualDays: i.usualDays, active: i.active, setAside: i.setAside);

  int get windowDays => _max(1, _daysBetween(startedOn, endsOn));

  /// What should be set aside by `date` for the renewal at `endsOn`.
  int accruedBy(String date) {
    if (!active) return 0;
    final d = _daysBetween(startedOn, date).clamp(0, windowDays);
    return jsRound(usualAmount * d / windowDays);
  }

  int toSetAside(String today) => _max(0, accruedBy(today) - setAside);

  /// Normalised monthly cost of the usual renewal.
  int get costPerMonth => jsRound(usualAmount * 30.4375 / _max(1, usualDays));

  int daysLeft(String today) => _daysBetween(today, endsOn);

  /// Accrual falling in month "YYYY-MM": the current window's share, then renewals every `usualDays`.
  int monthAccrual(String month) => accrualBetween('$month-01', addDays(_monthEnd('$month-01'), 1));

  /// Accrual falling in [from, to) (`to` exclusive), current window first, then renewals every `usualDays`.
  int accrualBetween(String from, String to) {
    if (!active) return 0;
    var start = startedOn, end = endsOn;
    double total = 0;
    for (var n = 0; n < 400 && start.compareTo(to) < 0; n++) {
      final len = _max(1, _daysBetween(start, end));
      final a = start.compareTo(from) > 0 ? start : from;
      final b = end.compareTo(to) < 0 ? end : to;
      final overlap = _max(0, _daysBetween(a, b));
      total += usualAmount * overlap / len;
      start = end;
      end = addDays(end, _max(1, usualDays));
    }
    return jsRound(total);
  }

  /// Money that must be held for this item by the end of `date`: every charge on or before `date` in
  /// full, plus the share of the following cycle accrued by then (includes catching up if behind).
  int neededBy(String date) {
    if (!active) return 0;
    final until = addDays(date, 1);
    var start = startedOn, end = endsOn;
    double need = 0;
    for (var n = 0; n < 400; n++) {
      if (end.compareTo(until) < 0) {
        need += usualAmount;
        start = end;
        end = addDays(end, _max(1, usualDays));
        continue;
      }
      final len = _max(1, _daysBetween(start, end));
      need += usualAmount * _max(0, _daysBetween(start, until)) / len;
      break;
    }
    return jsRound(need);
  }
}

/// Last day of the month containing `date`.
String monthEndOf(String date) => _monthEnd(date);

/// "YYYY-MM-DD" `months` later (day clamped to the month's length).
String addMonthsTo(String date, int months) {
  final y = int.parse(date.substring(0, 4)), m = int.parse(date.substring(5, 7)), d = int.parse(date.substring(8, 10));
  final idx = y * 12 + m - 1 + months;
  final ny = idx ~/ 12, nm = idx % 12 + 1;
  final dim = daysInMonth(ny, nm);
  return ymd(ny, nm, d > dim ? dim : d);
}

/// Day `day` of the month containing `date`, clamped.
String dayInMonthOf(String date, int day) {
  final y = int.parse(date.substring(0, 4)), m = int.parse(date.substring(5, 7));
  final dim = daysInMonth(y, m);
  return ymd(y, m, day > dim ? dim : (day < 1 ? 1 : day));
}

/// Fields after a renewal paid on `on` for `days` at `amount`; renewing early stacks on the end date.
Map<String, Object> renewedFields(String endsOn, String on, int days, int amount) {
  final from = endsOn.compareTo(on) > 0 ? endsOn : on;
  return {'started_on': on, 'ends_on': addDays(from, days), 'usual_days': days, 'usual_amount': amount, 'set_aside': 0};
}

int _max(int a, int b) => a > b ? a : b;

class LineupMonthRow {
  final String id;
  final String name;
  final int month;
  final int perMonth;
  final int accrued;
  final int daysLeft;
  const LineupMonthRow(this.id, this.name, this.month, this.perMonth, this.accrued, this.daysLeft);
  Map<String, Object?> toJson() => {'id': id, 'name': name, 'month': month, 'perMonth': perMonth, 'accrued': accrued, 'daysLeft': daysLeft};
}

class LineupMonth {
  /// Accrual for the month across active items.
  final int total;

  /// Still to put aside today across items.
  final int behind;
  final List<LineupMonthRow> items;
  const LineupMonth(this.total, this.behind, this.items);
  Map<String, Object?> toJson() => {'total': total, 'behind': behind, 'items': [for (final r in items) r.toJson()]};
}

/// Mirrors shared/src/lineup.ts lineupMonth.
LineupMonth lineupMonth(List<LineupItem> items, String today) {
  final month = today.substring(0, 7);
  final live = items.where((i) => !i.deleted && i.active).toList();
  final rows = sortStable([
    for (final i in live)
      () {
        final m = LineupMath.of(i);
        return LineupMonthRow(i.id, i.name, m.monthAccrual(month), m.costPerMonth, m.accruedBy(today), m.daysLeft(today));
      }(),
  ], (a, b) => a.daysLeft - b.daysLeft);
  return LineupMonth(
    rows.fold(0, (s, r) => s + r.month),
    live.fold(0, (s, i) => s + LineupMath.of(i).toSetAside(today)),
    rows,
  );
}

bool _matchesItem(String? match, Entry e) {
  final words = (match ?? '').toLowerCase().split(',').map((w) => w.trim()).where((w) => w.isNotEmpty).toList();
  final hay = '${e.note} ${e.merchant ?? ''}'.toLowerCase();
  return words.isNotEmpty && words.any(hay.contains);
}

/// Mirrors shared/src/lineup.ts possibleRenewals: expenses after the window started whose note or merchant
/// contains one of the item's match words.
List<Entry> possibleRenewals(LineupItem i, List<Entry> entries) => entries
    .where((e) => !e.deleted && (e.kind == 'expense' || e.kind == 'emi') && e.date.compareTo(i.startedOn) > 0 && _matchesItem(i.match, e))
    .toList();
