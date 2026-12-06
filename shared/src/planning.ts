// Coming up, insights, late clients and the statement (Free to spend lives in free.ts). Pure functions over records;
// all results in base-currency minor units.

import type {
  Account, Category, Entry, Investment, Iou, LineupItem, Owed, Planned, Settings, Share, Source, Subscription,
} from "@tabula/schema";
import { lineupMonth, type LineupMonth } from "./lineup.ts";
import { addDays, addMonths, dayInMonth, daysBetween, monthEnd, monthStart } from "./dates.ts";
import { balanceOf, isMoneyIn, isSpending, myBaseAmount, sharesByEntry } from "./ledger.ts";
import { cardSummary } from "./cards.ts";
import { isTowardsFuture, sourceDate } from "./free.ts";
import { investmentMustLeft, owedMustLeft } from "./owed.ts";

export interface PlanData {
  settings: Settings;
  accounts: Account[];
  entries: Entry[];
  shares: Share[];
  planned: Planned[];
  sources: Source[];
  subscriptions: Subscription[];
  owed: Owed[];
  investments: Investment[];
  ious: Iou[];
  categories: Category[];
  /** Lineup items (renewals, things that run out, yearly bills). Optional for older callers. */
  lineup?: LineupItem[];
}

const live = <T extends { deleted?: boolean }>(l: T[]) => l.filter((x) => !x.deleted);
const LIQUID = new Set(["bank", "cash", "upi_wallet"]);

export interface ComingItem {
  date: string;
  name: string;
  /** Signed: + in, − out. Base currency. */
  amount: number;
  kind: "planned" | "source" | "subscription" | "card_bill" | "owed" | "investment" | "lineup";
  meta: string;
  ref: string | null;
}

export interface ComingUp {
  start: number;
  items: ComingItem[];
  /** Projected balance at the end of each day with movement, in order. */
  points: { date: string; balance: number }[];
  lowest: { date: string; balance: number };
  end: number;
}

function repeatStep(repeat: string): number {
  return repeat === "monthly" ? 1 : repeat === "quarterly" ? 3 : repeat === "yearly" ? 12 : 0;
}

/** Projected balance of everyday accounts (bank, cash, UPI wallets in base currency) for the next `days`. */
export function comingUp(d: PlanData, today: string, days = 30): ComingUp {
  const end = addDays(today, days);
  const base = d.settings.base_currency;
  const entries = live(d.entries);
  const items: ComingItem[] = [];
  const within = (date: string) => date > today && date <= end;

  for (const p of live(d.planned)) {
    if (!p.active || p.currency !== base) continue;
    const step = repeatStep(p.repeat);
    for (let date = p.date, i = 0; date <= end && i < 60; i++, date = step ? addMonths(p.date, step * i) : "9999") {
      if (within(date)) items.push({ date, name: p.name, amount: p.direction === "income" ? p.amount : -p.amount, kind: "planned", meta: p.repeat === "none" ? "Planned" : "Fixed", ref: p.id });
      if (!step) break;
    }
  }
  for (const s of live(d.sources)) {
    if (!s.recurring || !s.expected || !s.day || s.archived) continue;
    for (let m = 0; m <= Math.ceil(days / 28) + 1; m++) {
      const date = sourceDate(s, addMonths(today, m).slice(0, 7));
      if (!date || !within(date)) continue;
      const received = entries.some((e) => e.source_id === s.id && e.date.slice(0, 7) === date.slice(0, 7));
      if (received) continue;
      items.push({ date, name: s.name, amount: s.direction === "income" ? s.expected : -s.expected, kind: "source", meta: "Expected", ref: s.id });
    }
  }
  for (const s of live(d.subscriptions)) {
    if (s.status !== "active" || s.currency !== base) continue;
    // Card-paid subscriptions arrive through the card bill.
    const acc = d.accounts.find((a) => a.id === s.account_id);
    if (acc?.kind === "credit_card") continue;
    const step = repeatStep(s.period) || 1;
    for (let i = 0, date = s.next_date; date <= end && i < 24; i++, date = addMonths(s.next_date, step * i)) {
      if (within(date)) items.push({ date, name: s.name, amount: -s.amount, kind: "subscription", meta: "Subscription", ref: s.id });
    }
  }
  for (const it of live(d.lineup ?? [])) {
    if (!it.active || it.currency !== base) continue;
    const acc = d.accounts.find((a) => a.id === it.account_id);
    if (acc?.kind === "credit_card") continue;
    const step = Math.max(1, it.usual_days);
    for (let date = it.ends_on, n = 0; date <= end && n < 60; n++, date = addDays(date, step)) {
      if (within(date)) {
        items.push({
          date, name: it.name, amount: -it.usual_amount, kind: "lineup",
          meta: it.kind === "auto" ? "Charges itself" : it.kind === "runs_out" ? "Likely runs out" : it.kind === "bill" ? "Bill" : "Likely renewal",
          ref: it.id,
        });
      }
    }
  }
  for (const card of live(d.accounts)) {
    if (card.kind !== "credit_card" || card.archived || card.currency !== base) continue;
    const sum = cardSummary(card, entries, live(d.owed), today);
    const billDue = sum.used - sum.emiOwed;
    if (sum.dueDate && within(sum.dueDate) && billDue > 0) {
      items.push({ date: sum.dueDate, name: `${card.name} bill`, amount: -billDue, kind: "card_bill", meta: `Statement · card ··${card.last4 ?? ""}`, ref: card.id });
    }
  }
  for (const o of live(d.owed)) {
    if (!o.active || o.must_amount <= 0 || !o.due_day || o.left <= 0) continue;
    const acc = d.accounts.find((a) => a.id === o.account_id);
    if (acc?.kind === "credit_card") continue; // arrives through the card bill
    for (let m = 0; m <= Math.ceil(days / 28) + 1; m++) {
      const date = dayInMonth(addMonths(today, m), o.due_day);
      // Already paid that month, or paid ahead: nothing left to come.
      const left = owedMustLeft(o, entries, date.slice(0, 7));
      if (within(date) && left > 0) items.push({ date, name: `${o.name} EMI`, amount: -left, kind: "owed", meta: "Must pay", ref: o.id });
    }
  }
  for (const inv of live(d.investments)) {
    if (!inv.active || inv.mode !== "fixed" || !inv.day) continue;
    for (let m = 0; m <= Math.ceil(days / 28) + 1; m++) {
      const date = dayInMonth(addMonths(today, m), inv.day);
      const left = investmentMustLeft(inv, entries, date.slice(0, 7));
      if (within(date) && left > 0) items.push({ date, name: inv.name, amount: -left, kind: "investment", meta: "Fixed", ref: inv.id });
    }
  }
  items.sort((a, b) => (a.date === b.date ? a.amount - b.amount : a.date < b.date ? -1 : 1));

  const start = live(d.accounts)
    .filter((a) => LIQUID.has(a.kind) && !a.archived && a.currency === base)
    .reduce((s, a) => s + balanceOf(a, entries, live(d.ious)), 0);
  let bal = start;
  const points: { date: string; balance: number }[] = [{ date: today, balance: start }];
  let lowest = { date: today, balance: start };
  for (const it of items) {
    bal += it.amount;
    const last = points[points.length - 1]!;
    if (last.date === it.date) last.balance = bal;
    else points.push({ date: it.date, balance: bal });
    if (bal < lowest.balance) lowest = { date: it.date, balance: bal };
  }
  return { start, items, points, lowest, end: bal };
}

export interface MonthTotals {
  spent: number;
  earned: number;
  byCategory: Map<string, number>;
}

/** My spending and income in [from, to], split entries counted at my share. Loan and investment payments are not spending. */
export function totals(d: Pick<PlanData, "entries" | "shares">, from: string, to: string): MonthTotals {
  const shares = sharesByEntry(d.shares);
  const byCategory = new Map<string, number>();
  let spent = 0;
  let earned = 0;
  for (const e of d.entries) {
    if (e.deleted || e.date < from || e.date > to) continue;
    if (isSpending(e) && !isTowardsFuture(e)) {
      const v = myBaseAmount(e, shares);
      spent += v;
      byCategory.set(e.category_id ?? "", (byCategory.get(e.category_id ?? "") ?? 0) + v);
    } else if ((e.kind === "income" || e.kind === "refund") && !isTowardsFuture(e)) {
      earned += e.base_amount;
    }
  }
  return { spent, earned, byCategory };
}

export interface CategoryLine {
  id: string;
  total: number;
  usual: number;
}

export interface Insights {
  from: string;
  to: string;
  spent: number;
  earned: number;
  kept: number;
  categories: CategoryLine[];
  aboveUsual: CategoryLine[];
  byTag: Map<string, number>;
  /** Month totals across the year containing `to`, for "cheaper months". */
  months: { month: string; spent: number; earned: number }[];
  /** Accrual view of the lineup for the month ending `to`, as of `today`. */
  lineup: LineupMonth;
}

export function insights(d: PlanData, from: string, to: string, today: string = to): Insights {
  const shares = sharesByEntry(d.shares);
  const t = totals(d, from, to);
  const span = Math.max(1, Math.round(daysBetween(from, to) / 30));
  // Usual per category: the same span repeated over the three spans before.
  const usualByCat = new Map<string, number>();
  for (let i = 1; i <= 3; i++) {
    const pf = addMonths(from, -span * i);
    const pt = addDays(addMonths(from, -span * (i - 1)), -1);
    for (const [c, v] of totals(d, pf, pt).byCategory) usualByCat.set(c, (usualByCat.get(c) ?? 0) + v / 3);
  }
  const categories = [...t.byCategory].map(([id, total]) => ({ id, total, usual: Math.round(usualByCat.get(id) ?? 0) })).sort((a, b) => b.total - a.total);
  const aboveUsual = categories.filter((c) => c.usual > 0 && c.total > c.usual * 1.2 && c.total - c.usual > 50000);
  const byTag = new Map<string, number>();
  for (const e of d.entries) {
    if (e.deleted || e.date < from || e.date > to || !isSpending(e) || isTowardsFuture(e)) continue;
    const v = myBaseAmount(e, shares);
    for (const tag of e.tags) byTag.set(tag, (byTag.get(tag) ?? 0) + v);
  }
  const year = to.slice(0, 4);
  const months = Array.from({ length: 12 }, (_, i) => {
    const m = `${year}-${String(i + 1).padStart(2, "0")}-01`;
    const mt = totals(d, m, monthEnd(m));
    return { month: m.slice(0, 7), spent: mt.spent, earned: mt.earned };
  });
  return { from, to, spent: t.spent, earned: t.earned, kept: t.earned - t.spent, categories, aboveUsual, byTag, months, lineup: lineupMonth(live(d.lineup ?? []), today < to ? today : to) };
}

export interface LateSource {
  source: Source;
  due: string;
  daysLate: number;
}

/** Recurring income that has not arrived within its grace days this month. */
export function lateSources(d: Pick<PlanData, "sources" | "entries">, today: string): LateSource[] {
  const out: LateSource[] = [];
  for (const s of live(d.sources)) {
    if (!s.recurring || !s.day || s.direction !== "income" || s.archived) continue;
    const due = sourceDate(s, today.slice(0, 7));
    if (!due) continue;
    const late = daysBetween(due, today) - s.grace_days;
    if (late <= 0) continue;
    const words = s.keywords.map((k) => k.toLowerCase());
    const arrived = d.entries.some(
      (e) =>
        !e.deleted && isMoneyIn(e) && e.date >= monthStart(today) &&
        (e.source_id === s.id || words.some((w) => `${e.note} ${e.merchant ?? ""}`.toLowerCase().includes(w))),
    );
    if (!arrived) out.push({ source: s, due, daysLate: daysBetween(due, today) });
  }
  return out;
}

export interface StatementFilters {
  from: string;
  to: string;
  direction?: "both" | "income" | "expense";
  sourceId?: string;
  categoryId?: string;
  tag?: string;
  accountId?: string;
}

export interface Statement {
  rows: Entry[];
  in: number;
  out: number;
  kept: number;
  /** Kept per ₹100 that came in. */
  keptPer100: number;
  byMonth: { month: string; in: number; out: number; kept: number }[];
  inBySource: Map<string, number>;
  outByCategory: Map<string, number>;
  tagTotals: Map<string, number>;
}

export function statement(d: Pick<PlanData, "entries">, f: StatementFilters): Statement {
  const rows = d.entries
    .filter((e) => {
      if (e.deleted || e.date < f.from || e.date > f.to) return false;
      const isIn = e.kind === "income" || e.kind === "refund";
      const isOut = isSpending(e) && !isTowardsFuture(e);
      if (!isIn && !isOut) return false;
      if (f.direction === "income" && !isIn) return false;
      if (f.direction === "expense" && !isOut) return false;
      if (f.sourceId && e.source_id !== f.sourceId) return false;
      if (f.categoryId && e.category_id !== f.categoryId) return false;
      if (f.tag && !e.tags.includes(f.tag)) return false;
      if (f.accountId && e.account_id !== f.accountId) return false;
      return true;
    })
    .sort((a, b) => b.date.localeCompare(a.date)); // same date keeps its order (stable, like the Dart copy)
  let tin = 0;
  let tout = 0;
  const months = new Map<string, { in: number; out: number }>();
  const inBySource = new Map<string, number>();
  const outByCategory = new Map<string, number>();
  const tagTotals = new Map<string, number>();
  for (const e of rows) {
    const m = e.date.slice(0, 7);
    const mm = months.get(m) ?? { in: 0, out: 0 };
    if (isSpending(e)) {
      tout += e.base_amount;
      mm.out += e.base_amount;
      outByCategory.set(e.category_id ?? "", (outByCategory.get(e.category_id ?? "") ?? 0) + e.base_amount);
    } else {
      tin += e.base_amount;
      mm.in += e.base_amount;
      inBySource.set(e.source_id ?? "", (inBySource.get(e.source_id ?? "") ?? 0) + e.base_amount);
    }
    for (const t of e.tags) tagTotals.set(t, (tagTotals.get(t) ?? 0) + e.base_amount);
    months.set(m, mm);
  }
  const byMonth = [...months].sort(([a], [b]) => (a < b ? -1 : 1)).map(([month, v]) => ({ month, in: v.in, out: v.out, kept: v.in - v.out }));
  return {
    rows, in: tin, out: tout, kept: tin - tout, keptPer100: tin > 0 ? Math.round(((tin - tout) * 100) / tin) : 0,
    byMonth, inBySource, outByCategory, tagTotals,
  };
}
