// Core ledger maths shared by the website and the server (the phone has a Dart copy of the basics in
// app/lib/data/ledger.dart and asks the server for the rest).

import type { Account, Entry, Iou, Share } from "@tabula/schema";

export const isSpending = (e: Pick<Entry, "kind">) => e.kind === "expense" || e.kind === "emi";
export const isMoneyIn = (e: Pick<Entry, "kind">) => e.kind === "income" || e.kind === "refund" || e.kind === "settlement";
export const isQuiet = (e: Pick<Entry, "kind">) => e.kind === "transfer" || e.kind === "card_payment";

/**
 * Balance in the account's currency: opening + in − out; transfers move between accounts. IOUs paid
 * from or into an account (lent ₹2,000 from HDFC) move it too.
 */
export function balanceOf(a: Account, entries: Entry[], ious: Iou[] = []): number {
  let b = a.opening_balance;
  for (const e of entries) {
    if (e.deleted || e.paid_by) continue; // a friend paid: none of my accounts moved
    if (e.account_id === a.id) b += isMoneyIn(e) ? e.amount : -e.amount;
    else if (e.to_account_id === a.id && isQuiet(e)) b += e.to_amount ?? e.amount;
  }
  for (const i of ious) {
    if (i.deleted || i.account_id !== a.id || i.kind === "forgave" || i.kind === "forgiven") continue;
    b += i.kind === "borrowed" || i.kind === "settle_received" ? i.amount : -i.amount;
  }
  return b;
}

export function sharesByEntry(shares: Share[]): Map<string, Share[]> {
  const m = new Map<string, Share[]>();
  for (const s of shares) {
    if (s.deleted) continue;
    const list = m.get(s.entry_id);
    if (list) list.push(s);
    else m.set(s.entry_id, [s]);
  }
  return m;
}

/**
 * What an entry cost *me*, in base currency. A split entry counts only my owed share; entries I
 * paid entirely for others still count only my share.
 */
export function myBaseAmount(e: Entry, shares: Map<string, Share[]>): number {
  const list = shares.get(e.id);
  if (!list?.length) return e.base_amount;
  const mine = list.find((s) => !s.person_id);
  const owed = mine?.owed ?? 0;
  if (e.amount === 0) return 0;
  return Math.round((owed * e.base_amount) / e.amount);
}

/** Entries in [from, to] (inclusive dates). */
export function inRange<T extends { date: string; deleted?: boolean }>(list: T[], from: string, to: string): T[] {
  return list.filter((x) => !x.deleted && x.date >= from && x.date <= to);
}

export function sumBy<T>(list: T[], key: (x: T) => string | null | undefined, value: (x: T) => number): Map<string, number> {
  const m = new Map<string, number>();
  for (const x of list) {
    const k = key(x) ?? "";
    m.set(k, (m.get(k) ?? 0) + value(x));
  }
  return m;
}
