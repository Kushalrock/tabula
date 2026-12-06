// Dart copy of shared/src/cards.ts: limit used, statement and due dates, the bill so far, EMIs on the card.

import '../schema/entities.g.dart';
import 'dates.dart';
import 'ledger.dart';

class CardSummary {
  /// Money owed on the card now (positive).
  final int used;
  final int? limit;
  final int? available;
  final String? lastStatement;
  final String? nextStatement;
  final String? dueDate;

  /// Spending since the last statement date.
  final int billSoFar;

  /// Owed items (EMIs) that sit on this card.
  final List<Owed> emis;

  /// Still owed across those EMIs beyond this month's instalment (blocks the limit, not due now).
  final int emiOwed;
  const CardSummary({
    required this.used, required this.limit, required this.available, required this.lastStatement, required this.nextStatement,
    required this.dueDate, required this.billSoFar, required this.emis, required this.emiOwed,
  });

  Map<String, Object?> toJson() => {
        'used': used, 'limit': limit, 'available': available, 'lastStatement': lastStatement, 'nextStatement': nextStatement,
        'dueDate': dueDate, 'billSoFar': billSoFar, 'emis': [for (final o in emis) o.toJson()], 'emiOwed': emiOwed,
      };
}

CardSummary cardSummary(Account card, List<Entry> entries, List<Owed> owed, String today) {
  final b = -balanceOf(card, entries);
  final used = b > 0 ? b : 0;
  String? lastStatement, nextStatement, dueDate;
  final billDay = card.billDay;
  if (billDay != null && billDay != 0) {
    final thisMonth = dayInMonth(today, billDay);
    final last = thisMonth.compareTo(today) <= 0 ? thisMonth : dayInMonth(addMonths(today, -1), billDay);
    lastStatement = last;
    nextStatement = dayInMonth(addMonths(last, 1), billDay);
    final dueDay = card.dueDay;
    if (dueDay != null && dueDay != 0) {
      final due = dayInMonth(last, dueDay);
      dueDate = due.compareTo(last) > 0 ? due : dayInMonth(addMonths(last, 1), dueDay);
    }
  }
  var billSoFar = 0;
  for (final e in entries) {
    if (!e.deleted && e.accountId == card.id && (e.kind == 'expense' || e.kind == 'emi') &&
        (lastStatement == null || e.date.compareTo(lastStatement) > 0)) {
      billSoFar += e.amount;
    }
  }
  final emis = owed.where((o) => !o.deleted && o.active && o.accountId == card.id).toList();
  final emiOwed = emis.fold(0, (a, o) => a + (o.left - o.mustAmount > 0 ? o.left - o.mustAmount : 0));
  final limit = card.creditLimit;
  return CardSummary(
    used: used, limit: limit, available: limit == null ? null : limit - used - emiOwed, lastStatement: lastStatement,
    nextStatement: nextStatement, dueDate: dueDate, billSoFar: billSoFar, emis: emis, emiOwed: emiOwed,
  );
}
