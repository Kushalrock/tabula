// Where you stand: a quiet, estimated net position (not the app's focus). Each part carries the date it was
// last updated; the page's "as of" is the earliest of them, so a stale loan or fund value is never hidden.

import type { Account, Entry, Investment, Iou, Owed, Person, Share } from "@tabula/schema";
import { balanceOf } from "./ledger.ts";
import { balances as friendBalances } from "./friends.ts";

export interface PositionLine {
  id: string;
  name: string;
  amount: number;
  /** YYYY-MM-DD this value was last known to be right. */
  asOf: string;
  kind: "account" | "card" | "investment" | "owed" | "friend";
}

export interface Position {
  have: PositionLine[];
  owe: PositionLine[];
  haveTotal: number;
  oweTotal: number;
  net: number;
  /** Earliest asOf across all lines: the estimate is only as fresh as its oldest part. */
  asOf: string;
}

export interface PositionData {
  baseCurrency: string;
  accounts: Account[];
  entries: Entry[];
  shares: Share[];
  ious: Iou[];
  owed: Owed[];
  investments: Investment[];
  people?: Person[];
}

const live = <T extends { deleted?: boolean }>(l: T[]) => l.filter((x) => !x.deleted);

/** Date part of an HLC `updated_at` ("<13-digit ms>:<counter>:<node>"). */
export function hlcDate(updatedAt: string, fallback: string): string {
  const ms = Number(updatedAt.slice(0, 13));
  return Number.isFinite(ms) && ms > 0 ? new Date(ms).toISOString().slice(0, 10) : fallback;
}

export function position(d: PositionData, today: string): Position {
  const base = d.baseCurrency;
  const entries = live(d.entries);
  const ious = live(d.ious);
  const have: PositionLine[] = [];
  const owe: PositionLine[] = [];

  for (const a of live(d.accounts)) {
    if (a.archived || a.currency !== base || a.kind === "loan" || a.kind === "investment") continue;
    const b = balanceOf(a, entries, ious);
    // Balances are as fresh as what has been recorded; today is the honest date for them.
    if (b >= 0) have.push({ id: a.id, name: a.name, amount: b, asOf: today, kind: "account" });
    else owe.push({ id: a.id, name: a.name, amount: -b, asOf: today, kind: a.kind === "credit_card" ? "card" : "account" });
  }
  for (const i of live(d.investments)) {
    if (!i.active || i.currency !== base) continue;
    const known = i.worth !== null && i.worth !== undefined;
    have.push({
      id: i.id, name: i.name, amount: known ? i.worth! : i.put_in,
      asOf: known && i.worth_on ? i.worth_on : hlcDate(i.updated_at, today), kind: "investment",
    });
  }
  for (const o of live(d.owed)) {
    if (!o.active || o.left <= 0 || o.currency !== base) continue;
    owe.push({ id: o.id, name: o.name, amount: o.left, asOf: hlcDate(o.updated_at, today), kind: "owed" });
  }
  const names = new Map((d.people ?? []).map((p) => [p.id, p.name]));
  for (const [personId, v] of friendBalances(entries, live(d.shares), ious)) {
    const line = { id: personId, name: names.get(personId) ?? "A friend", amount: Math.abs(v), asOf: today, kind: "friend" as const };
    (v > 0 ? have : owe).push(line);
  }

  const haveTotal = have.reduce((s, l) => s + l.amount, 0);
  const oweTotal = owe.reduce((s, l) => s + l.amount, 0);
  const asOf = [...have, ...owe].reduce((m, l) => (l.asOf < m ? l.asOf : m), today);
  return { have, owe, haveTotal, oweTotal, net: haveTotal - oweTotal, asOf };
}
