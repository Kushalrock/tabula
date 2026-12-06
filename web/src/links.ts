// Paying towards something: a Lineup item, an owed item, an investment, a goal or a planned item.
// The entry carries `for_kind` + `for_id`; the item moves on (renewed, left goes down, put in goes up).
// Editing, re-linking or deleting a linked entry adjusts or undoes that move.
// Rules: docs/MONEY-MODEL.md ("Lineup behaviour", "Owed behaviour").

import type { Entry, Investment, LineupItem, Owed } from "@tabula/schema";
import { addDays, addMonths, afterPayment, daysBetween, localToday, monthEnd, newId, renewed } from "@tabula/shared";
import { store } from "./store.ts";

export type ForKind = NonNullable<Entry["for_kind"]>;
export type Changes = Parameters<typeof store.write>[0];

export const FOR_NAMES: Record<ForKind, string> = { lineup: "Lineup", owed: "I owe", investment: "Investing", goal: "Goal", planned: "Planned" };

export interface LinkChoice {
  /** Lineup: this amount and length become the usual plan (otherwise just this once). */
  newPrice?: boolean;
  /** Lineup: length of this renewal in days (default: the usual length). */
  days?: number;
  /** Lineup: valid till this date instead of a number of days. */
  till?: string;
  /** Owed, no fixed end: what the lender says is left after this payment. */
  leftNow?: number | null;
  /** Owed or fixed investment: how many monthly instalments this payment covers (12 EMIs at once). */
  covers?: number;
  /** Investment: money taken out (an income entry): put in and worth go down instead of up. */
  takeOut?: boolean;
}

interface Plan { label: string; days: number; amount: number }
const plansOf = (i: LineupItem): Plan[] => {
  try {
    return i.options ? (JSON.parse(i.options) as Plan[]) : [];
  } catch {
    return [];
  }
};

/** Lineup fields after a renewal paid on `on`. The old usual plan is kept as a choice when a new one takes over. */
export function lineupRenewal(item: LineupItem, on: string, amount: number, choice: LinkChoice = {}): Partial<LineupItem> {
  const days = Math.max(1, choice.till ? daysBetween(on, choice.till) : (choice.days ?? item.usual_days));
  const next: Partial<LineupItem> = { ...renewed(item, on, days, amount), active: true };
  if (choice.till) next.ends_on = choice.till;
  if (choice.newPrice && amount > 0 && (amount !== item.usual_amount || days !== item.usual_days)) {
    const plans = plansOf(item).filter((p) => !(p.days === days && p.amount === amount) && !(p.days === item.usual_days && p.amount === item.usual_amount));
    plans.unshift({ label: "Before", days: item.usual_days, amount: item.usual_amount });
    next.options = JSON.stringify(plans.slice(0, 6));
  } else {
    next.usual_amount = item.usual_amount;
    next.usual_days = item.usual_days;
  }
  return next;
}

const counts = (o: Pick<Owed, "must_amount">, paid: number) => o.must_amount > 0 && paid >= o.must_amount;

/**
 * Changes to the linked item after paying `amount` (in the item's currency) on `date`, and the interest to
 * store on the payment entry (owed items without a fixed end).
 */
export function linkEffects(kind: ForKind, id: string, amount: number, date: string, choice: LinkChoice = {}): { changes: Changes; interest: number | null } {
  if (kind === "lineup") {
    const item = store.get("lineup_item", id);
    if (!item) return { changes: [], interest: null };
    return { changes: [{ entity: "lineup_item", record: { id, ...lineupRenewal(item, date, amount, choice) } }], interest: null };
  }
  const n = Math.max(1, Math.floor(choice.covers ?? 1));
  if (kind === "owed") {
    const o = store.get("owed", id);
    if (!o) return { changes: [], interest: null };
    const leftNow = o.kind === "open" && choice.leftNow != null ? choice.leftNow : undefined;
    if (n === 1) {
      const r = afterPayment(o, amount, leftNow);
      return { changes: [{ entity: "owed", record: { id, left: r.left, months_left: r.months_left } }], interest: r.interest > 0 ? r.interest : null };
    }
    const plain = Math.max(0, o.left - amount);
    const left = leftNow ?? plain;
    return {
      changes: [{ entity: "owed", record: { id, left, months_left: o.kind === "emi" && o.months_left != null ? Math.max(0, o.months_left - n) : (o.months_left ?? null), paid_until: coveredUntil(o.paid_until, n, date) } }],
      interest: leftNow !== undefined && leftNow > plain ? leftNow - plain : null,
    };
  }
  if (kind === "investment") {
    const inv = store.get("investment", id);
    if (!inv) return { changes: [], interest: null };
    if (choice.takeOut) return { changes: [investmentDelta(inv, -amount)], interest: null };
    return { changes: [{ entity: "investment", record: { id, put_in: inv.put_in + amount, ...(n > 1 ? { paid_until: coveredUntil(inv.paid_until, n, date) } : {}) } }], interest: null };
  }
  return { changes: [], interest: null };
}

type Linked = Pick<Entry, "for_kind" | "for_id" | "amount" | "date"> & { interest?: number | null; covers?: number | null; kind?: Entry["kind"] };

/** Put in (and worth, when known) moved by `delta`: negative when money comes out. */
function investmentDelta(inv: Investment, delta: number): Changes[number] {
  const worth = inv.worth != null ? Math.max(0, inv.worth + delta) : null;
  return { entity: "investment", record: { id: inv.id, put_in: Math.max(0, inv.put_in + delta), ...(worth !== null ? { worth, worth_on: localToday() } : {}) } };
}

/** Instalments a payment covers: stored on the entry when more than one, else 1. */
export const coversOf = (choice: LinkChoice = {}) => Math.max(1, Math.floor(choice.covers ?? 1));

/** paid_until moved back by the extra months a payment covered; cleared if it lands before the payment's month. */
function paidUntilBack(paidUntil: string | null | undefined, n: number, date: string): string | null | undefined {
  if (n <= 1 || !paidUntil) return undefined;
  const back = monthEnd(addMonths(`${paidUntil.slice(0, 7)}-01`, -(n - 1)));
  return back.slice(0, 7) < date.slice(0, 7) ? null : back;
}

/** Takes a linked payment back out of its item (unlinked, re-linked elsewhere or deleted). */
export function undoEffects(e: Linked): Changes {
  if (!e.for_kind || !e.for_id) return [];
  if (e.for_kind === "owed") {
    const o = store.get("owed", e.for_id);
    if (!o) return [];
    const n = e.covers ?? 1;
    const months = o.kind === "emi" && o.months_left != null ? o.months_left + (n > 1 ? n : counts(o, e.amount) ? 1 : 0) : o.months_left;
    const until = paidUntilBack(o.paid_until, n, e.date);
    return [{ entity: "owed", record: { id: o.id, left: o.left + e.amount - (e.interest ?? 0), months_left: months ?? null, ...(until !== undefined ? { paid_until: until } : {}) } }];
  }
  if (e.for_kind === "investment") {
    const inv = store.get("investment", e.for_id);
    if (!inv) return [];
    // Undoing money taken out puts it back.
    if (e.kind === "income") return [investmentDelta(inv, e.amount)];
    const until = paidUntilBack(inv.paid_until, e.covers ?? 1, e.date);
    return [{ entity: "investment", record: { id: inv.id, put_in: Math.max(0, inv.put_in - e.amount), ...(until !== undefined ? { paid_until: until } : {}) } }];
  }
  if (e.for_kind === "lineup") {
    const item = store.get("lineup_item", e.for_id);
    // Roll back one cycle only when this payment started the current one.
    if (!item || item.started_on !== e.date) return [];
    return [{ entity: "lineup_item", record: { id: item.id, ends_on: item.started_on, started_on: addDays(item.started_on, -Math.max(1, item.usual_days)) } }];
  }
  return [];
}

/**
 * Item changes when a linked entry goes from `before` (null = new) to `after` (null = unlinked or deleted),
 * and the interest to keep on the entry.
 */
export function relinkEffects(before: Linked | null, after: { kind: ForKind; id: string; amount: number; date: string } | null, choice: LinkChoice = {}): { changes: Changes; interest: number | null } {
  const had = before?.for_kind && before.for_id ? before : null;
  const same = had && after && had.for_kind === after.kind && had.for_id === after.id;
  if (same) {
    const oldInterest = had.interest ?? null;
    if (after.kind === "owed") {
      const o = store.get("owed", after.id);
      if (!o || (after.amount === had.amount && choice.leftNow == null)) return { changes: [], interest: oldInterest };
      // Back to the state before this payment, then pay the new amount.
      const left0 = o.left + had.amount - (oldInterest ?? 0);
      const months0 = o.kind === "emi" && o.months_left != null ? o.months_left + (counts(o, had.amount) ? 1 : 0) : o.months_left;
      // Several instalments at once, or an open loan with no new "left now": only the difference moves.
      if ((had.covers ?? 1) > 1 || (o.kind === "open" && choice.leftNow == null)) {
        return { changes: [{ entity: "owed", record: { id: o.id, left: Math.max(0, left0 - after.amount + (oldInterest ?? 0)) } }], interest: oldInterest };
      }
      const r = afterPayment({ ...o, left: left0, months_left: months0 ?? null }, after.amount, o.kind === "open" ? (choice.leftNow ?? undefined) : undefined);
      return { changes: [{ entity: "owed", record: { id: o.id, left: r.left, months_left: r.months_left } }], interest: r.interest > 0 ? r.interest : null };
    }
    if (after.kind === "investment") {
      const inv = store.get("investment", after.id);
      if (!inv || after.amount === had.amount) return { changes: [], interest: null };
      if (had.kind === "income") return { changes: [investmentDelta(inv, had.amount - after.amount)], interest: null };
      return { changes: [{ entity: "investment", record: { id: inv.id, put_in: Math.max(0, inv.put_in + after.amount - had.amount) } }], interest: null };
    }
    if (after.kind === "lineup") {
      const item = store.get("lineup_item", after.id);
      const fields: Partial<LineupItem> = {};
      if (choice.newPrice && after.amount !== had.amount) fields.usual_amount = after.amount;
      // Only the date changed: the cycle this payment started now starts on the new date (end stays).
      if (item && after.date !== had.date && item.started_on === had.date) fields.started_on = after.date;
      return { changes: Object.keys(fields).length ? [{ entity: "lineup_item", record: { id: after.id, ...fields } }] : [], interest: null };
    }
    return { changes: [], interest: null };
  }
  const undo = had ? undoEffects(had) : [];
  const apply = after ? linkEffects(after.kind, after.id, after.amount, after.date, choice) : { changes: [], interest: null };
  return { changes: [...undo, ...apply.changes], interest: apply.interest };
}

export interface Payment {
  kind: ForKind;
  /** Money in (taken out of an investment) instead of a payment. */
  incoming?: boolean;
  id: string;
  amount: number;
  currency: string;
  accountId: string;
  date?: string;
  note: string;
  categoryId?: string | null;
  choice?: LinkChoice;
}

function paymentEntry(p: Payment, date: string, interest: number | null): Partial<Entry> {
  const n = coversOf(p.choice);
  const settings = store.get("settings", "main")!;
  const same = p.currency === settings.base_currency;
  return {
    id: newId(), kind: p.incoming ? "income" : "expense", amount: p.amount, currency: p.currency, base_amount: same ? p.amount : 0, rate: same ? "1" : "0",
    account_id: p.accountId, to_account_id: null, category_id: p.categoryId ?? null, note: p.note, merchant: null, date, tags: [],
    source: "web", for_kind: p.kind, for_id: p.id, interest, covers: (p.kind === "owed" || p.kind === "investment") && n > 1 ? n : null,
  };
}

/** Writes the payment entry and moves the item on, in one push. */
export async function payTowards(p: Payment): Promise<void> {
  const date = p.date ?? localToday();
  const { changes, interest } = linkEffects(p.kind, p.id, p.amount, date, p.incoming ? { ...p.choice, takeOut: true } : p.choice);
  await store.write([{ entity: "entry", record: paymentEntry(p, date, interest) }, ...changes]);
}

/**
 * End of the last month covered when paying `months` instalments at once: from this month, or from the month
 * after `paid_until` when already ahead. Nothing is forced again until after it.
 */
export function coveredUntil(paidUntil: string | null | undefined, months: number, today: string): string {
  const first = paidUntil && paidUntil >= today ? addMonths(`${paidUntil.slice(0, 7)}-01`, 1) : `${today.slice(0, 7)}-01`;
  return monthEnd(addMonths(first, months - 1));
}

/** Things an entry can be linked to, by kind, for pickers. */
export function linkTargets(direction: "expense" | "income"): { kind: ForKind; id: string; name: string; amount: number; accountId: string | null }[] {
  const out: { kind: ForKind; id: string; name: string; amount: number; accountId: string | null }[] = [];
  if (direction === "expense") {
    for (const i of store.all("lineup_item")) out.push({ kind: "lineup", id: i.id, name: i.name, amount: i.usual_amount, accountId: i.account_id ?? null });
    for (const o of store.all("owed").filter((x) => x.active)) out.push({ kind: "owed", id: o.id, name: o.name, amount: o.must_amount || o.usual_amount || 0, accountId: o.account_id ?? null });
    for (const v of store.all("investment").filter((x) => x.active)) out.push({ kind: "investment", id: v.id, name: v.name, amount: v.amount, accountId: v.account_id ?? null });
  }
  // Money in can come out of an investment.
  if (direction === "income") for (const v of store.all("investment").filter((x) => x.active)) out.push({ kind: "investment", id: v.id, name: v.name, amount: 0, accountId: v.account_id ?? null });
  for (const g of store.all("goal").filter((x) => !x.archived)) out.push({ kind: "goal", id: g.id, name: g.name, amount: 0, accountId: g.account_id ?? null });
  for (const p of store.all("planned").filter((x) => x.active && x.direction === direction)) out.push({ kind: "planned", id: p.id, name: p.name, amount: p.amount, accountId: p.account_id ?? null });
  return out;
}
