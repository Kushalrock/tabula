// Trips: totals, who paid and owes, the receipt's lines and fine print.

import type { Category, Entry, Event, Person, Share } from "@tabula/schema";
import { daysBetween } from "./dates.ts";
import { groupNet, simplify, type Payment } from "./friends.ts";
import { isSpending, myBaseAmount, sharesByEntry } from "./ledger.ts";

/** Kinds never pulled into a trip automatically. */
export const TRIP_EXCLUDED_KINDS = new Set(["transfer", "card_payment", "emi", "settlement"]);

export interface TripSummary {
  total: number;
  mine: number;
  budget: number | null;
  days: number;
  perPerson: { id: string; name: string; paid: number; owed: number; net: number }[];
  payments: Payment[];
  byDay: { date: string; total: number; count: number }[];
  byCategory: { id: string; total: number }[];
  /** Entries for "Not part of this trip?": recurring-looking or unusually large. */
  review: Entry[];
  finePrint: {
    priciestDay: { date: string; total: number } | null;
    dinners: number;
    cheapestTreat: Entry | null;
    perPersonPerDay: number;
  };
}

export function tripSummary(ev: Event, entries: Entry[], shares: Share[], people: Person[], categories: Category[], opts: { leaveOutPersonal?: boolean } = {}): TripSummary {
  const list = entries.filter((e) => !e.deleted && e.event_id === ev.id && isSpending(e) && !(opts.leaveOutPersonal && e.just_me));
  const sh = sharesByEntry(shares);
  const total = list.reduce((a, e) => a + e.base_amount, 0);
  const mine = list.reduce((a, e) => a + myBaseAmount(e, sh), 0);
  const net = groupNet(entries, shares, ev.id);
  const names = new Map(people.map((p) => [p.id, p.name]));
  const participants = new Set(["me", ...ev.member_ids]);
  const paid = new Map<string, number>();
  const owed = new Map<string, number>();
  for (const e of list) {
    const s = sh.get(e.id);
    const scale = (v: number) => (e.amount === 0 ? 0 : Math.round((v * e.base_amount) / e.amount));
    if (!s?.length) {
      paid.set("me", (paid.get("me") ?? 0) + e.base_amount);
      owed.set("me", (owed.get("me") ?? 0) + e.base_amount);
      continue;
    }
    for (const x of s) {
      const k = x.person_id ?? "me";
      participants.add(k);
      paid.set(k, (paid.get(k) ?? 0) + scale(x.paid));
      owed.set(k, (owed.get(k) ?? 0) + scale(x.owed));
    }
  }
  const perPerson = [...participants].map((id) => ({
    id,
    name: id === "me" ? "You" : (names.get(id) ?? "Someone"),
    paid: paid.get(id) ?? 0,
    owed: owed.get(id) ?? 0,
    net: net.get(id) ?? 0,
  }));
  const dayMap = new Map<string, { total: number; count: number }>();
  for (const e of list) {
    const d = dayMap.get(e.date) ?? { total: 0, count: 0 };
    d.total += e.base_amount;
    d.count++;
    dayMap.set(e.date, d);
  }
  const byDay = [...dayMap].sort(([a], [b]) => (a < b ? -1 : 1)).map(([date, v]) => ({ date, ...v }));
  const catMap = new Map<string, number>();
  for (const e of list) catMap.set(e.category_id ?? "", (catMap.get(e.category_id ?? "") ?? 0) + e.base_amount);
  const byCategory = [...catMap].map(([id, t]) => ({ id, total: t })).sort((a, b) => b.total - a.total);
  const days = Math.max(1, ev.end ? daysBetween(ev.start, ev.end) + 1 : byDay.length);
  const avg = list.length ? total / list.length : 0;
  const review = entries.filter(
    (e) => !e.deleted && e.event_id === ev.id && (TRIP_EXCLUDED_KINDS.has(e.kind) || (list.length > 4 && e.base_amount > avg * 4) || e.date < ev.start || (ev.end && e.date > ev.end)),
  );
  const food = new Set(categories.filter((c) => /food|dining|restaurant|drinks/i.test(c.name)).map((c) => c.id));
  const priciest = byDay.reduce<{ date: string; total: number } | null>((m, d) => (!m || d.total > m.total ? { date: d.date, total: d.total } : m), null);
  const treats = list.filter((e) => e.category_id && food.has(e.category_id));
  return {
    total,
    mine,
    budget: ev.budget ?? null,
    days,
    perPerson,
    payments: simplify(net),
    byDay,
    byCategory,
    review,
    finePrint: {
      priciestDay: priciest,
      dinners: treats.filter((e) => /dinner|restaurant|bar|cafe|café/i.test(`${e.note} ${e.merchant ?? ""}`)).length || treats.length,
      cheapestTreat: treats.reduce<Entry | null>((m, e) => (!m || e.base_amount < m.base_amount ? e : m), null),
      perPersonPerDay: Math.round(total / Math.max(1, participants.size) / days),
    },
  };
}
