// Loans and EMIs entered by hand (docs/MONEY-MODEL.md). No interest maths: an EMI item is monthly × months
// left; an open item is whatever you say is left after each payment.

import type { Entry, Investment, MonthPlan, Owed } from "@tabula/schema";

/** Total left on an EMI: monthly × months left. */
export function emiLeft(monthly: number, monthsLeft: number): number {
  return Math.max(0, monthly) * Math.max(0, monthsLeft);
}

export interface OwedAfterPayment {
  left: number;
  months_left: number | null;
  /** Interest the lender added (open items, when you say what's left). Never negative. */
  interest: number;
}

/**
 * State after paying `paid` towards an owed item. EMI items just subtract (and count one instalment when
 * the payment covers it); open items take `leftNow`, the new amount you were told is left, and the
 * difference from a plain subtraction is interest.
 */
export function afterPayment(o: Pick<Owed, "kind" | "left" | "must_amount" | "months_left">, paid: number, leftNow?: number): OwedAfterPayment {
  const plain = Math.max(0, o.left - paid);
  if (o.kind === "open" && leftNow !== undefined) {
    return { left: Math.max(0, leftNow), months_left: o.months_left ?? null, interest: Math.max(0, leftNow - plain) };
  }
  const months = o.months_left ?? null;
  const counted = o.must_amount > 0 && paid >= o.must_amount ? 1 : 0;
  return { left: plain, months_left: months === null ? null : Math.max(0, months - counted), interest: 0 };
}

type Linked = Pick<Entry, "deleted" | "for_kind" | "for_id" | "date" | "base_amount"> & { covers?: number | null; kind?: Entry["kind"] };

/** Money taken back out (income linked to the item) is not a payment into it. */
const isPaymentIn = (e: Linked) => e.kind !== "income" && e.kind !== "refund";

/** Paid towards one target (owed item, investment, Lineup item…) in month "YYYY-MM". */
export function paidInMonth(entries: Linked[], kind: Entry["for_kind"], id: string, month: string): number {
  let sum = 0;
  for (const e of entries) {
    if (e.deleted || e.for_kind !== kind || e.for_id !== id || e.date.slice(0, 7) !== month || !isPaymentIn(e)) continue;
    sum += e.base_amount;
  }
  return sum;
}

/** Forced part still to pay this month on an owed item. */
export function owedMustLeft(o: Owed, entries: Linked[], month: string): number {
  if (!o.active || o.must_amount <= 0 || o.left <= 0) return 0;
  if (o.paid_until && o.paid_until.slice(0, 7) >= month) return 0;
  return Math.max(0, Math.min(o.must_amount, o.left) - paidInMonth(entries, "owed", o.id, month));
}

/** Fixed (SIP-like) investment still to put in this month. */
export function investmentMustLeft(i: Investment, entries: Linked[], month: string): number {
  if (!i.active || i.mode !== "fixed") return 0;
  if (i.paid_until && i.paid_until.slice(0, 7) >= month) return 0;
  return Math.max(0, i.amount - paidInMonth(entries, "investment", i.id, month));
}

/**
 * What an open month plan still holds back. The extra part of a payment counts towards the plan: above the
 * EMI for owed items, above the fixed amount for fixed investments, everything for choice investments.
 */
export function planLeft(p: MonthPlan, entries: Linked[], owed: Owed[], investments: Investment[]): number {
  if (p.deleted || p.closed) return 0;
  // Per instalment that is forced: the EMI, or a fixed investment's amount. Payments marked as covering N
  // instalments force N of them (one in all when none is marked); only what is above that is extra.
  let unit = 0;
  if (p.target_kind === "owed") unit = owed.find((o) => o.id === p.target_id)?.must_amount ?? 0;
  if (p.target_kind === "investment") {
    const inv = investments.find((i) => i.id === p.target_id);
    unit = inv?.mode === "fixed" ? inv.amount : 0;
  }
  let paid = 0;
  let covers = 0;
  for (const e of entries) {
    if (e.deleted || e.for_kind !== p.target_kind || e.for_id !== p.target_id || e.date.slice(0, 7) !== p.month || !isPaymentIn(e)) continue;
    paid += e.base_amount;
    covers += e.covers ?? 0;
  }
  return Math.max(0, p.amount - Math.max(0, paid - unit * Math.max(1, covers)));
}
