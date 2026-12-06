// Dart copy of shared/src/owed.ts: loans and EMIs entered by hand, fixed investments and month plans.
// No interest maths: an EMI item is monthly × months left; an open item is whatever you say is left.

import '../schema/entities.g.dart';

/// Total left on an EMI: monthly × months left.
int emiLeft(int monthly, int monthsLeft) => (monthly < 0 ? 0 : monthly) * (monthsLeft < 0 ? 0 : monthsLeft);

class OwedAfterPayment {
  final int left;
  final int? monthsLeft;

  /// Interest the lender added (open items, when you say what's left). Never negative.
  final int interest;
  const OwedAfterPayment(this.left, this.monthsLeft, this.interest);
}

/// State after paying `paid` towards an owed item. EMI items subtract (and count one instalment when the
/// payment covers it); open items take `leftNow` and the difference from a plain subtraction is interest.
OwedAfterPayment afterPayment(Owed o, int paid, [int? leftNow]) {
  final plain = o.left - paid < 0 ? 0 : o.left - paid;
  if (o.kind == 'open' && leftNow != null) {
    final l = leftNow < 0 ? 0 : leftNow;
    return OwedAfterPayment(l, o.monthsLeft, l - plain > 0 ? l - plain : 0);
  }
  final months = o.monthsLeft;
  final counted = o.mustAmount > 0 && paid >= o.mustAmount ? 1 : 0;
  return OwedAfterPayment(plain, months == null ? null : (months - counted < 0 ? 0 : months - counted), 0);
}

/// Paid towards one target (owed item, investment, Lineup item…) in month "YYYY-MM".
int paidInMonth(List<Entry> entries, String kind, String id, String month) {
  var sum = 0;
  for (final e in entries) {
    // Money taken out (income, refund) is not a payment in.
    if (e.deleted || e.forKind != kind || e.forId != id || !e.date.startsWith(month) || e.kind == 'income' || e.kind == 'refund') continue;
    sum += e.baseAmount;
  }
  return sum;
}

/// Forced part still to pay this month on an owed item.
int owedMustLeft(Owed o, List<Entry> entries, String month) {
  if (!o.active || o.mustAmount <= 0 || o.left <= 0) return 0;
  if (o.paidUntil != null && o.paidUntil!.substring(0, 7).compareTo(month) >= 0) return 0;
  final must = o.mustAmount < o.left ? o.mustAmount : o.left;
  final v = must - paidInMonth(entries, 'owed', o.id, month);
  return v < 0 ? 0 : v;
}

/// Fixed (SIP-like) investment still to put in this month.
int investmentMustLeft(Investment i, List<Entry> entries, String month) {
  if (!i.active || i.mode != 'fixed') return 0;
  if (i.paidUntil != null && i.paidUntil!.substring(0, 7).compareTo(month) >= 0) return 0;
  final v = i.amount - paidInMonth(entries, 'investment', i.id, month);
  return v < 0 ? 0 : v;
}

/// The forced part of a month plan's target (EMI for owed items, the fixed amount for fixed investments).
int planForced(MonthPlan p, List<Owed> owed, List<Investment> investments) {
  if (p.targetKind == 'owed') {
    for (final o in owed) {
      if (o.id == p.targetId) return o.mustAmount;
    }
  }
  if (p.targetKind == 'investment') {
    for (final i in investments) {
      if (i.id == p.targetId) return i.mode == 'fixed' ? i.amount : 0;
    }
  }
  return 0;
}

/// Extra paid this month towards a plan's target: above the forced part. Payments marked as covering N
/// instalments force N of them (one in all when none is marked). Mirrors shared/src/owed.ts planLeft.
int planPaid(MonthPlan p, List<Entry> entries, List<Owed> owed, List<Investment> investments) {
  var paid = 0, covers = 0;
  for (final e in entries) {
    if (e.deleted || e.forKind != p.targetKind || e.forId != p.targetId || !e.date.startsWith(p.month)) continue;
    if (e.kind == 'income' || e.kind == 'refund') continue;
    paid += e.baseAmount;
    covers += e.covers ?? 0;
  }
  final v = paid - planForced(p, owed, investments) * (covers < 1 ? 1 : covers);
  return v < 0 ? 0 : v;
}

/// What an open month plan still holds back.
int planLeft(MonthPlan p, List<Entry> entries, List<Owed> owed, List<Investment> investments) {
  if (p.deleted || p.closed) return 0;
  final v = p.amount - planPaid(p, entries, owed, investments);
  return v < 0 ? 0 : v;
}
