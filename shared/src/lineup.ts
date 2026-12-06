// Lineup accrual: an item's next cost is spread evenly over the days from `started_on` to `ends_on`.
// That gives what it really costs each month and what should be put aside by now, even though the
// cash leaves in one go. Dart copy: app/lib/shared/lineup.dart. Pinned by spec/cases/lineup.json.

import type { Entry, LineupItem } from "@tabula/schema";
import { addDays, daysBetween, monthEnd, monthStart } from "./dates.ts";

export type LineupLike = Pick<LineupItem, "started_on" | "ends_on" | "usual_amount" | "usual_days" | "active" | "set_aside">;

/** Days in the current window (at least 1). */
export function windowDays(i: Pick<LineupItem, "started_on" | "ends_on">): number {
  return Math.max(1, daysBetween(i.started_on, i.ends_on));
}

/** What should be set aside by `date` for the renewal at `ends_on` (0 … usual_amount). */
export function accruedBy(i: LineupLike, date: string): number {
  if (!i.active) return 0;
  const total = windowDays(i);
  const d = Math.min(total, Math.max(0, daysBetween(i.started_on, date)));
  return Math.round((i.usual_amount * d) / total);
}

/** Still to put aside now: accrued so far minus what is already set aside. */
export function toSetAside(i: LineupLike, today: string): number {
  return Math.max(0, accruedBy(i, today) - i.set_aside);
}

/** Normalised monthly cost of the usual renewal (₹950 for 90 days → ₹321 a month). */
export function costPerMonth(i: Pick<LineupItem, "usual_amount" | "usual_days">): number {
  return Math.round((i.usual_amount * 30.4375) / Math.max(1, i.usual_days));
}

/**
 * Accrual falling in a calendar month ("YYYY-MM"): the current window's share, then later renewals
 * repeating every `usual_days` at `usual_amount`.
 */
export function monthAccrual(i: LineupLike, month: string): number {
  return accrualBetween(i, monthStart(`${month}-01`), addDays(monthEnd(`${month}-01`), 1));
}

/** Accrual falling in [from, to) (`to` exclusive), current window first, then renewals every `usual_days`. */
export function accrualBetween(i: LineupLike, from: string, to: string): number {
  if (!i.active) return 0;
  let start = i.started_on;
  let end = i.ends_on;
  let total = 0;
  for (let n = 0; n < 400 && start < to; n++) {
    const len = Math.max(1, daysBetween(start, end));
    const a = start > from ? start : from;
    const b = end < to ? end : to;
    const overlap = Math.max(0, daysBetween(a, b));
    total += (i.usual_amount * overlap) / len;
    start = end;
    end = addDays(end, Math.max(1, i.usual_days));
  }
  return Math.round(total);
}

/**
 * Money that must be held for this item by the end of `date`: every charge falling on or before `date` in
 * full, plus the share of the following cycle accrued by then. Includes catching up if behind.
 */
export function neededBy(i: LineupLike, date: string): number {
  if (!i.active) return 0;
  const until = addDays(date, 1); // exclusive
  let start = i.started_on;
  let end = i.ends_on;
  let need = 0;
  for (let n = 0; n < 400; n++) {
    if (end < until) {
      need += i.usual_amount;
      start = end;
      end = addDays(end, Math.max(1, i.usual_days));
      continue;
    }
    const len = Math.max(1, daysBetween(start, end));
    need += (i.usual_amount * Math.max(0, daysBetween(start, until))) / len;
    break;
  }
  return Math.round(need);
}

export function daysLeft(i: Pick<LineupItem, "ends_on">, today: string): number {
  return daysBetween(today, i.ends_on);
}

export function dueSoon<T extends Pick<LineupItem, "ends_on" | "remind_days" | "active">>(items: T[], today: string): T[] {
  return items.filter((i) => i.active && daysBetween(today, i.ends_on) <= i.remind_days).sort((a, b) => (a.ends_on < b.ends_on ? -1 : 1));
}

/**
 * Fields after a renewal paid on `on` for `days` at `amount`. Renewing early stacks on the current end
 * date (nothing is lost); the next renewal is then saved for from today.
 */
export function renewed(i: Pick<LineupItem, "ends_on">, on: string, days: number, amount: number): Pick<LineupItem, "started_on" | "ends_on" | "usual_days" | "usual_amount" | "set_aside"> {
  const from = i.ends_on > on ? i.ends_on : on;
  return { started_on: on, ends_on: addDays(from, days), usual_days: days, usual_amount: amount, set_aside: 0 };
}

/** Stretch (or shorten) the end date without paying: the same cost spread over more days. */
export function extended(i: Pick<LineupItem, "ends_on">, days: number): Pick<LineupItem, "ends_on"> {
  return { ends_on: addDays(i.ends_on, days) };
}

const matches = (i: Pick<LineupItem, "match">, e: Pick<Entry, "note" | "merchant">) => {
  const words = (i.match ?? "").toLowerCase().split(",").map((w) => w.trim()).filter(Boolean);
  const hay = `${e.note} ${e.merchant ?? ""}`.toLowerCase();
  return words.length > 0 && words.some((w) => hay.includes(w));
};

/** Payments since the window started that look like this item's renewal. */
export function possibleRenewals<E extends Pick<Entry, "note" | "merchant" | "date" | "kind" | "deleted">>(i: Pick<LineupItem, "match" | "started_on">, entries: E[]): E[] {
  return entries.filter((e) => !e.deleted && (e.kind === "expense" || e.kind === "emi") && e.date > i.started_on && matches(i, e));
}

/** For things that run out: the usual gap in days between past purchases (median), or null. */
export function learnedInterval(i: Pick<LineupItem, "match">, entries: Pick<Entry, "note" | "merchant" | "date" | "deleted">[]): number | null {
  const dates = entries.filter((e) => !e.deleted && matches(i, e)).map((e) => e.date).sort();
  if (dates.length < 2) return null;
  const gaps = dates.slice(1).map((d, k) => daysBetween(dates[k]!, d)).filter((g) => g > 0).sort((a, b) => a - b);
  if (!gaps.length) return null;
  return gaps[Math.floor(gaps.length / 2)]!;
}

export interface LineupMonth {
  /** Accrual for the month across active items. */
  total: number;
  /** Still to put aside today across items. */
  behind: number;
  items: { id: string; name: string; month: number; perMonth: number; accrued: number; daysLeft: number }[];
}

export function lineupMonth(items: (LineupItem & { name: string })[], today: string): LineupMonth {
  const month = today.slice(0, 7);
  const live = items.filter((i) => !i.deleted && i.active);
  const rows = live
    .map((i) => ({ id: i.id, name: i.name, month: monthAccrual(i, month), perMonth: costPerMonth(i), accrued: accruedBy(i, today), daysLeft: daysLeft(i, today) }))
    .sort((a, b) => a.daysLeft - b.daysLeft);
  return {
    total: rows.reduce((s, r) => s + r.month, 0),
    behind: live.reduce((s, i) => s + toSetAside(i, today), 0),
    items: rows,
  };
}
