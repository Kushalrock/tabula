// Splits, IOUs and settling up. Positive balance = they owe me.

import type { Entry, Iou, Person, Share } from "@tabula/schema";

export type SplitMode = "equal" | "amount" | "shares" | "percent";

export interface SplitInput {
  /** null = me */
  personId: string | null;
  /** For amount: minor units; shares: weight; percent: percentage (may have decimals). */
  value?: number;
  /** How much this person paid. */
  paid: number;
}

/**
 * Divides `total` minor units among people. Rounding leftovers go one minor unit at a time to the
 * first people, so the parts always add up to the total.
 */
export function splitAmounts(total: number, mode: SplitMode, people: SplitInput[]): number[] {
  const n = people.length;
  if (n === 0) return [];
  if (mode === "amount") return people.map((p) => Math.round(p.value ?? 0));
  const weights =
    mode === "equal" ? people.map(() => 1) : mode === "shares" ? people.map((p) => Math.max(0, p.value ?? 0)) : people.map((p) => Math.max(0, p.value ?? 0));
  const sum = weights.reduce((a, b) => a + b, 0);
  if (sum === 0) return people.map(() => 0);
  const raw = weights.map((w) => (total * w) / sum);
  const parts = raw.map(Math.floor);
  let left = total - parts.reduce((a, b) => a + b, 0);
  const order = raw.map((r, i) => [r - Math.floor(r), i] as const).sort((a, b) => b[0] - a[0] || a[1] - b[1]);
  for (let k = 0; left > 0; k = (k + 1) % n, left--) parts[order[k]![1]]! += 1;
  return parts;
}

/** Share records for a split entry. */
export function buildShares(entryId: string, total: number, mode: SplitMode, people: SplitInput[]) {
  const owed = splitAmounts(total, mode, people);
  return people.map((p, i) => ({ entry_id: entryId, person_id: p.personId, owed: owed[i]!, paid: p.paid }));
}

/** Per person, in base currency: what they owe me (positive) or I owe them (negative). */
export function balances(entries: Entry[], shares: Share[], ious: Iou[], eventId?: string): Map<string, number> {
  const out = new Map<string, number>();
  const add = (p: string, v: number) => out.set(p, (out.get(p) ?? 0) + v);
  const byId = new Map(entries.filter((e) => !e.deleted).map((e) => [e.id, e]));
  // For each split entry: what I paid beyond my share is lent out in proportion to others' net.
  const byEntry = new Map<string, Share[]>();
  for (const s of shares) {
    if (s.deleted) continue;
    const e = byId.get(s.entry_id);
    if (!e || (eventId && e.event_id !== eventId)) continue;
    byEntry.set(s.entry_id, [...(byEntry.get(s.entry_id) ?? []), s]);
  }
  for (const [entryId, list] of byEntry) {
    const e = byId.get(entryId)!;
    const scale = (v: number) => (e.amount === 0 ? 0 : Math.round((v * e.base_amount) / e.amount));
    // Net per participant: paid − owed. Positive = they are owed money.
    const me = list.find((s) => !s.person_id);
    const myNet = me ? me.paid - me.owed : 0;
    const others = list.filter((s) => s.person_id);
    const debtors = others.map((s) => ({ p: s.person_id!, net: s.paid - s.owed }));
    if (myNet > 0) {
      // I am owed: debtors (net < 0) owe me in proportion.
      const totalDebt = debtors.filter((d) => d.net < 0).reduce((a, d) => a - d.net, 0);
      for (const d of debtors) if (d.net < 0 && totalDebt > 0) add(d.p, scale(Math.round((-d.net * myNet) / totalDebt)));
    } else if (myNet < 0) {
      // I owe: creditors (net > 0) are owed by me in proportion.
      const totalCredit = debtors.filter((d) => d.net > 0).reduce((a, d) => a + d.net, 0);
      for (const d of debtors) if (d.net > 0 && totalCredit > 0) add(d.p, -scale(Math.round((d.net * -myNet) / totalCredit)));
    }
  }
  for (const i of ious) {
    if (i.deleted || (eventId && i.event_id !== eventId)) continue;
    // lent / settle_paid / forgiven: they owe me more (or I owe less); borrowed / settle_received / forgave: the other way.
    const sign = i.kind === "lent" || i.kind === "settle_paid" || i.kind === "forgiven" ? 1 : -1;
    add(i.person_id, sign * i.amount);
  }
  for (const [k, v] of out) if (v === 0) out.delete(k);
  return out;
}

export interface Payment {
  from: string;
  to: string;
  amount: number;
}

/**
 * Fewest payments to settle a group. `net`: participant → amount they should receive (positive) or
 * pay (negative). Greedy largest-first; exact for the common cases.
 */
export function simplify(net: Map<string, number>): Payment[] {
  const cred = [...net].filter(([, v]) => v > 0).map(([k, v]) => ({ k, v }));
  const debt = [...net].filter(([, v]) => v < 0).map(([k, v]) => ({ k, v: -v }));
  const out: Payment[] = [];
  for (;;) {
    cred.sort((a, b) => b.v - a.v);
    debt.sort((a, b) => b.v - a.v);
    const c = cred[0];
    const d = debt[0];
    if (!c || !d || c.v === 0 || d.v === 0) break;
    const amt = Math.min(c.v, d.v);
    out.push({ from: d.k, to: c.k, amount: amt });
    c.v -= amt;
    d.v -= amt;
    if (c.v === 0) cred.shift();
    if (d.v === 0) debt.shift();
  }
  return out;
}

/** Net position of every participant (including "me") across a set of split entries. */
export function groupNet(entries: Entry[], shares: Share[], eventId?: string): Map<string, number> {
  const ids = new Set(entries.filter((e) => !e.deleted && (!eventId || e.event_id === eventId)).map((e) => e.id));
  const byId = new Map(entries.map((e) => [e.id, e]));
  const net = new Map<string, number>();
  for (const s of shares) {
    if (s.deleted || !ids.has(s.entry_id)) continue;
    const e = byId.get(s.entry_id)!;
    const v = e.amount === 0 ? 0 : Math.round(((s.paid - s.owed) * e.base_amount) / e.amount);
    const k = s.person_id ?? "me";
    net.set(k, (net.get(k) ?? 0) + v);
  }
  return net;
}

/** upi://pay link that opens the payee's UPI app with the amount filled in. */
export function upiLink(p: Pick<Person, "name" | "upi_id">, amountMinor: number, note: string): string | null {
  if (!p.upi_id) return null;
  const params = new URLSearchParams({ pa: p.upi_id, pn: p.name, am: (amountMinor / 100).toFixed(2), cu: "INR", tn: note.slice(0, 50) });
  return `upi://pay?${params.toString()}`;
}
