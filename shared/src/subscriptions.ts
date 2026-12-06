// Finding subscriptions from repeating charges: same merchant, similar amount, regular gaps.

import type { Entry, Subscription } from "@tabula/schema";
import { addMonths, daysBetween } from "./dates.ts";

export interface SubscriptionCandidate {
  match: string;
  name: string;
  amount: number;
  previous_amount: number | null;
  currency: string;
  period: "monthly" | "quarterly" | "yearly";
  next_date: string;
  last_charged: string;
  account_id: string;
  category_id: string | null;
  charges: number;
}

/** Lower-cased merchant (or note) with digits and noise removed, used to group charges. */
export function chargeKey(e: Pick<Entry, "merchant" | "note">): string {
  return (e.merchant ?? e.note ?? "")
    .toLowerCase()
    .replace(/\d+/g, "")
    .replace(/[^a-z ]/g, " ")
    .replace(/\s+/g, " ")
    .trim();
}

const PERIODS = [
  { period: "monthly" as const, min: 25, max: 35, months: 1 },
  { period: "quarterly" as const, min: 84, max: 98, months: 3 },
  { period: "yearly" as const, min: 350, max: 380, months: 12 },
];

export function detectSubscriptions(entries: Entry[], known: Subscription[]): SubscriptionCandidate[] {
  const knownKeys = new Set(known.filter((s) => !s.deleted).map((s) => s.match));
  const groups = new Map<string, Entry[]>();
  for (const e of entries) {
    if (e.deleted || e.kind !== "expense") continue;
    const k = chargeKey(e);
    if (k.length < 3) continue;
    groups.set(k, [...(groups.get(k) ?? []), e]);
  }
  const out: SubscriptionCandidate[] = [];
  for (const [k, list] of groups) {
    if (list.length < 2 || knownKeys.has(k)) continue;
    list.sort((a, b) => (a.date < b.date ? -1 : 1));
    const recent = list.slice(-4);
    const gaps = recent.slice(1).map((e, i) => daysBetween(recent[i]!.date, e.date));
    const p = PERIODS.find((p) => gaps.every((g) => g >= p.min && g <= p.max));
    if (!p) continue;
    const last = recent[recent.length - 1]!;
    const prev = recent[recent.length - 2]!;
    // Similar amounts (within 25%), allowing one price change.
    const amounts = recent.map((e) => e.amount);
    const steady = amounts.slice(0, -1).every((a) => Math.abs(a - amounts[0]!) <= amounts[0]! * 0.25);
    if (!steady) continue;
    out.push({
      match: k,
      name: last.merchant ?? (last.note || k),
      amount: last.amount,
      previous_amount: prev.amount !== last.amount ? prev.amount : null,
      currency: last.currency,
      period: p.period,
      next_date: addMonths(last.date, p.months),
      last_charged: last.date,
      account_id: last.account_id,
      category_id: last.category_id ?? null,
      charges: list.length,
    });
  }
  return out;
}

export function monthlyCost(s: Pick<Subscription, "amount" | "period">): number {
  return s.period === "yearly" ? Math.round(s.amount / 12) : s.period === "quarterly" ? Math.round(s.amount / 3) : s.amount;
}

/** Flags: doubled (two subscriptions with similar names) and unused (no related entries — not knowable; skipped). */
export function doubledSubscriptions(subs: Subscription[]): string[][] {
  const active = subs.filter((s) => !s.deleted && s.status === "active");
  const byWord = new Map<string, string[]>();
  for (const s of active) {
    const w = s.match.split(" ")[0] ?? "";
    if (w.length < 3) continue;
    byWord.set(w, [...(byWord.get(w) ?? []), s.id]);
  }
  return [...byWord.values()].filter((ids) => ids.length > 1);
}
