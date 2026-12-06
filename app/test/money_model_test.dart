// Dart copies of shared/src/owed.ts and lineup neededBy, pinned by the same numbers as shared/src/free.test.ts.
import 'package:flutter_test/flutter_test.dart';
import 'package:tabula/schema/entities.g.dart';
import 'package:tabula/shared/lineup.dart';
import 'package:tabula/shared/owed.dart';
import 'package:tabula/ui/link.dart' show coverStart, coverEnd;

Owed _owed(String kind, int left, int must, int? months) => Owed(
      id: 'o', updatedAt: '0', name: 'Loan', kind: kind, left: left, mustAmount: must, monthsLeft: months, currency: 'INR',
      remindDays: 3, active: true,
    );

void main() {
  const item = LineupMath(startedOn: '2026-12-01', endsOn: '2026-12-31', usualAmount: 30000, usualDays: 30, active: true, setAside: 0);
  test('lineup needed by a date', () {
    expect(item.neededBy('2026-12-15'), 15000);
    expect(item.neededBy('2026-12-31'), 31000);
    const off = LineupMath(startedOn: '2026-12-01', endsOn: '2026-12-31', usualAmount: 30000, usualDays: 30, active: false, setAside: 0);
    expect(off.neededBy('2026-12-31'), 0);
  });
  test('emi: monthly × months, paying counts one instalment', () {
    expect(emiLeft(250000, 8), 2000000);
    final a = afterPayment(_owed('emi', 2000000, 250000, 8), 250000);
    expect([a.left, a.monthsLeft, a.interest], [1750000, 7, 0]);
  });
  test('open: what you say is left, the difference is interest', () {
    final a = afterPayment(_owed('open', 40000000, 0, null), 5000000, 35200000);
    expect([a.left, a.monthsLeft, a.interest], [35200000, null, 200000]);
  });
  test('month helpers', () {
    expect(addMonthsTo('2026-01-31', 1), '2026-02-28');
    expect(dayInMonthOf('2026-02-10', 31), '2026-02-28');
    expect(monthEndOf('2026-12-05'), '2026-12-31');
  });
  test('paying ahead: which months a payment covers', () {
    expect(coverStart(null, '2026-12-06', false), '2026-12');
    expect(coverStart(null, '2026-12-06', true), '2027-01');
    expect(coverStart('2027-03-31', '2026-12-06', true), '2027-04');
    expect(coverEnd('2026-12', 12), '2027-11-30');
    expect(coverEnd('2027-03', 1), '2027-03-31');
    expect(coverEnd('2027-03', -1), '2027-01-31');
  });
  test('paid ahead: nothing forced until after paid_until', () {
    final o = Owed(id: 'o', updatedAt: '0', name: 'L', kind: 'emi', left: 100, mustAmount: 10, monthsLeft: 10, currency: 'INR', remindDays: 3, active: true, paidUntil: '2027-01-31');
    expect(owedMustLeft(o, const [], '2026-12'), 0);
    expect(owedMustLeft(o, const [], '2027-02'), 10);
  });
}
