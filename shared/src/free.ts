// Free to spend till month end, where your money sits, and the month report. The rules are written out
// in docs/MONEY-MODEL.md; keep the two in step. All amounts in base-currency minor units.

import type { Account, Entry, Goal, Investment, Iou, LineupItem, MonthPlan, Owed, Person, Planned, Share, Source } from "@tabula/schema";
import { balances as friendBalances } from "./friends.ts";
import { addDays, addMonths, dayInMonth, daysBetween, monthEnd, monthStart } from "./dates.ts";
import { balanceOf, isMoneyIn, isQuiet, isSpending, myBaseAmount, sharesByEntry } from "./ledger.ts";
import { accrualBetween, neededBy } from "./lineup.ts";
import { investmentMustLeft, owedMustLeft, paidInMonth, planLeft } from "./owed.ts";

export interface FreeData {
  baseCurrency: string;
  accounts: Account[];
  entries: Entry[];
  shares: Share[];
  ious: Iou[];
  sources: Source[];
  planned: Planned[];
  lineup: LineupItem[];
  owed: Owed[];
  investments: Investment[];
  plans: MonthPlan[];
  goals: Goal[];
  /** Friends, for names in "you owe" lines (optional). */
  people?: Person[];
}

const live = <T extends { deleted?: boolean }>(l: T[]) => l.filter((x) => !x.deleted);
const SPENDABLE = new Set(["bank", "cash", "upi_wallet"]);

/** Entries that build something or pay a debt down are not spending. */
export const isTowardsFuture = (e: Pick<Entry, "for_kind">) => e.for_kind === "owed" || e.for_kind === "investment" || e.for_kind === "goal";

export interface FreeLine {
  id: string;
  name: string;
  amount: number;
  date?: string;
  accountId?: string | null;
  /** What it is: source, planned, lineup, owed, investment, plan, goal. */
  kind: string;
}

export interface AccountView {
  id: string;
  name: string;
  kind: string;
  balance: number;
  min: number;
  /** Held in this account for things paid from it (Lineup, must-pay, planned). */
  held: number;
  /** balance − min − held (bank/cash); for cards, owes now + still to land on it before the bill. */
  free: number;
  short: boolean;
}

export interface Warning {
  kind: "late" | "short" | "negative" | "below_min";
  /** Plain fallback text; clients should build their own from the fields below (money formatting). */
  text: string;
  ref?: string;
  /** short: money still needed in the account; late: expected amount; negative: how far below zero. */
  amount?: number;
  /** short: the earliest date something is due from it; late: when it was due. */
  date?: string;
  /** short: what is paid from it (names). */
  items?: string[];
}

export interface Free {
  today: string;
  monthEnd: string;
  daysLeft: number;
  /** Bank + cash + wallets, minus what cards owe. */
  inAccounts: number;
  /** Money you can actually touch today: in accounts above their minimums (no income still to come). */
  availableNow: number;
  coming: FreeLine[];
  comingTotal: number;
  late: FreeLine[];
  maybe: FreeLine[];
  minimums: number;
  lineup: FreeLine[];
  lineupTotal: number;
  must: FreeLine[];
  mustTotal: number;
  planned: FreeLine[];
  plannedTotal: number;
  goalsTotal: number;
  free: number;
  perDay: number;
  /** You'll have = inAccounts + comingTotal, split into jars that add up to it. */
  jars: { minimums: number; lineup: number; must: number; planned: number; goals: number; free: number };
  accounts: AccountView[];
  warnings: Warning[];
}

/**
 * When a recurring source is expected in month "YYYY-MM": its usual day, or the date it was moved to for that
 * month. Null when it was marked as not coming that month.
 */
export function sourceDate(s: Pick<Source, "day" | "override_month" | "override_date">, month: string): string | null {
  if (s.override_month === month) return s.override_date ?? null;
  return s.day ? dayInMonth(`${month}-01`, s.day) : null;
}

/** Dates a planned item falls on within [from, to]. One-off items that are overdue count on `from`. */
function plannedDates(p: Planned, from: string, to: string): string[] {
  const step = p.repeat === "monthly" ? 1 : p.repeat === "quarterly" ? 3 : p.repeat === "yearly" ? 12 : 0;
  if (!step) return p.date <= to ? [p.date] : [];
  const out: string[] = [];
  for (let i = 0, date = p.date; date <= to && i < 600; i++, date = addMonths(p.date, step * i)) if (date >= from) out.push(date);
  return out;
}

export function freeToSpend(d: FreeData, today: string): Free {
  const base = d.baseCurrency;
  const month = today.slice(0, 7);
  const from = monthStart(today);
  const end = monthEnd(today);
  const entries = live(d.entries);
  const ious = live(d.ious);
  const accounts = live(d.accounts).filter((a) => !a.archived && a.currency === base);
  const accountOf = (id: string | null | undefined) => accounts.find((a) => a.id === id);

  // Money now.
  let inAccounts = 0;
  let minimums = 0;
  const balances = new Map<string, number>();
  for (const a of accounts) {
    if (!SPENDABLE.has(a.kind) && a.kind !== "credit_card") continue;
    const b = balanceOf(a, entries, ious);
    balances.set(a.id, b);
    inAccounts += b; // cards are negative when they owe
    if (SPENDABLE.has(a.kind)) minimums += a.min_balance ?? 0;
  }

  // Income still coming, late, maybe.
  const coming: FreeLine[] = [];
  const late: FreeLine[] = [];
  const maybe: FreeLine[] = [];
  for (const s of live(d.sources)) {
    if (!s.recurring || !s.expected || !s.day || s.archived || s.direction !== "income") continue;
    const date = sourceDate(s, month);
    const received = entries.some((e) => e.source_id === s.id && e.date.slice(0, 7) === month && isMoneyIn(e));
    if (received || date === null) continue;
    const line = { id: s.id, name: s.name, amount: s.expected, date, kind: "source" };
    (date >= today ? coming : late).push(line);
  }
  const plannedOut: FreeLine[] = [];
  for (const p of live(d.planned)) {
    if (!p.active || p.currency !== base) continue;
    for (const date of plannedDates(p, from, end)) {
      const paid = p.repeat === "none"
        ? entries.some((e) => e.for_kind === "planned" && e.for_id === p.id)
        : paidInMonth(entries, "planned", p.id, date.slice(0, 7)) > 0;
      if (paid) continue;
      const line = { id: p.id, name: p.name, amount: p.amount, date, accountId: p.account_id, kind: "planned" };
      if (p.direction === "expense") plannedOut.push(line); // counted in full: no overspending on hope
      else if (p.sure === false) maybe.push(line);
      else if (date >= today) coming.push(line);
      else late.push(line);
    }
  }

  // Lineup needed by month end.
  const lineup: FreeLine[] = [];
  for (const i of live(d.lineup)) {
    if (!i.active || i.currency !== base) continue;
    const need = neededBy(i, end);
    if (need > 0) lineup.push({ id: i.id, name: i.name, amount: need, date: i.ends_on, accountId: i.account_id, kind: "lineup" });
  }

  // Must-pay: EMIs and fixed investments still due this month.
  const must: FreeLine[] = [];
  for (const o of live(d.owed)) {
    const left = owedMustLeft(o, entries, month);
    if (left > 0) must.push({ id: o.id, name: o.name, amount: left, date: o.due_day ? dayInMonth(today, o.due_day) : undefined, accountId: o.account_id, kind: "owed" });
  }
  for (const inv of live(d.investments)) {
    const left = investmentMustLeft(inv, entries, month);
    if (left > 0) must.push({ id: inv.id, name: inv.name, amount: left, date: inv.day ? dayInMonth(today, inv.day) : undefined, accountId: inv.account_id, kind: "investment" });
  }

  // Money you owe friends (a friend paid a bill, you borrowed) is promised: held back like must-pay.
  const owedToFriends = [...friendBalances(entries, live(d.shares), ious)].filter(([, v]) => v < 0);
  for (const [personId, v] of owedToFriends) {
    const name = (d.people ?? []).find((p) => p.id === personId)?.name ?? "A friend";
    must.push({ id: personId, name: `You owe ${name}`, amount: -v, kind: "friend" });
  }

  // Planned: planned expenses + this month's plans.
  const planned = [...plannedOut];
  const owed = live(d.owed);
  const investments = live(d.investments);
  for (const p of live(d.plans)) {
    if (p.month !== month) continue;
    const left = planLeft(p, entries, owed, investments);
    if (left <= 0) continue;
    const target = p.target_kind === "owed" ? owed.find((o) => o.id === p.target_id) : investments.find((i) => i.id === p.target_id);
    planned.push({ id: p.id, name: target ? `${target.name} (plan)` : "Plan", amount: left, accountId: target?.account_id ?? null, kind: "plan" });
  }

  const goalsTotal = live(d.goals).filter((g) => !g.archived && g.kind === "envelope" && g.currency === base).reduce((s, g) => s + g.saved, 0);
  const sum = (l: FreeLine[]) => l.reduce((s, x) => s + x.amount, 0);
  const comingTotal = sum(coming);
  const lineupTotal = sum(lineup);
  const mustTotal = sum(must);
  const plannedTotal = sum(planned);
  const free = inAccounts + comingTotal - minimums - lineupTotal - mustTotal - plannedTotal - goalsTotal;
  const daysLeft = Math.max(1, daysBetween(today, end) + 1);

  // Per account.
  const heldBy = new Map<string, number>();
  for (const l of [...lineup, ...must, ...planned]) if (l.accountId) heldBy.set(l.accountId, (heldBy.get(l.accountId) ?? 0) + l.amount);
  const views: AccountView[] = [];
  const warnings: Warning[] = [];
  for (const a of accounts) {
    const balance = balances.get(a.id);
    if (balance === undefined) continue;
    const held = heldBy.get(a.id) ?? 0;
    if (a.kind === "credit_card") {
      views.push({ id: a.id, name: a.name, kind: a.kind, balance, min: 0, held, free: -Math.min(0, balance) + held, short: false });
      continue;
    }
    const min = a.min_balance ?? 0;
    const f = balance - min - held;
    views.push({ id: a.id, name: a.name, kind: a.kind, balance, min, held, free: f, short: f < 0 && held > 0 });
    if (balance < min && held === 0) {
      // Below its minimum (or below zero) with nothing due from it: usually a transfer in that isn't recorded.
      warnings.push({ kind: "below_min", ref: a.id, amount: min - balance, text: `${a.name} is ${min - balance} below its minimum` });
    }
    if (f < 0 && held > 0) {
      const from = [...lineup, ...must, ...planned].filter((l) => l.accountId === a.id).sort((x, y) => (x.date ?? "9999").localeCompare(y.date ?? "9999")); // ties keep their order (stable, like the Dart copy)
      const date = from.find((l) => l.date)?.date;
      warnings.push({
        kind: "short", ref: a.id, amount: -f, date, items: from.map((l) => l.name),
        text: `${a.name} needs ${-f} more${date ? ` by ${date}` : ""} for ${from.map((l) => l.name).join(", ")}`,
      });
    }
  }
  for (const l of late) warnings.push({ kind: "late", text: `${l.name} was due ${l.date} and has not arrived`, ref: l.id, amount: l.amount, date: l.date });
  if (free < 0) warnings.push({ kind: "negative", text: "Short this month", amount: -free });

  return {
    today, monthEnd: end, daysLeft, inAccounts, availableNow: inAccounts - minimums, coming, comingTotal, late, maybe, minimums, lineup, lineupTotal, must, mustTotal,
    planned, plannedTotal, goalsTotal, free, perDay: Math.round(free / daysLeft),
    jars: { minimums, lineup: lineupTotal, must: mustTotal, planned: plannedTotal, goals: goalsTotal, free },
    accounts: views, warnings,
  };
}

export interface MonthReport {
  month: string;
  in: number;
  oneOff: number;
  /** Everyday spending (my share), Lineup's accrued share, loan interest and money written off. */
  gone: number;
  /** Lent money you forgave this month (part of gone). */
  writtenOff: number;
  goneDaily: number;
  goneLineup: number;
  interest: number;
  debtDown: number;
  built: number;
  lent: number;
  transfers: number;
}

/**
 * The month so far (or a whole past month). Lineup's share counts up to `today` when the month is the
 * current one, so day 5 shows five days of renewals, not the whole month.
 */
export function monthReport(d: FreeData, month: string, today?: string): MonthReport {
  const from = `${month}-01`;
  const to = monthEnd(from);
  const shares = sharesByEntry(d.shares);
  let inSum = 0, oneOff = 0, goneDaily = 0, interest = 0, owedPaid = 0, built = 0, transfers = 0;
  for (const e of d.entries) {
    if (e.deleted || e.date < from || e.date > to) continue;
    if ((e.kind === "income" || e.kind === "refund") && (e.for_kind === "investment" || e.for_kind === "goal")) {
      // Money taken out of an investment: not income, it un-builds.
      built -= e.base_amount;
    } else if (e.kind === "income" || e.kind === "refund") {
      inSum += e.base_amount;
      if (e.one_off) oneOff += e.base_amount;
    } else if (isQuiet(e)) {
      transfers += e.base_amount;
    } else if (isSpending(e)) {
      if (e.for_kind === "owed") {
        owedPaid += e.base_amount;
        interest += e.interest ?? 0;
      } else if (e.for_kind === "investment" || e.for_kind === "goal") built += e.base_amount;
      else if (e.for_kind !== "lineup") goneDaily += myBaseAmount(e, shares);
    }
  }
  const until = today && today.slice(0, 7) === month ? addDays(today, 1) : addDays(to, 1);
  const goneLineup = live(d.lineup).filter((i) => i.currency === d.baseCurrency).reduce((s, i) => s + accrualBetween(i, from, until), 0);
  let lent = 0;
  let writtenOff = 0;
  for (const i of live(d.ious)) {
    if (i.date < from || i.date > to) continue;
    if (i.kind === "lent") lent += i.amount;
    if (i.kind === "settle_received") lent -= i.amount;
    if (i.kind === "forgave") {
      lent -= i.amount;
      writtenOff += i.amount;
    }
  }
  return {
    month, in: inSum, oneOff, gone: goneDaily + goneLineup + interest + writtenOff, goneDaily, goneLineup, interest, writtenOff,
    debtDown: Math.max(0, owedPaid - interest), built, lent, transfers,
  };
}
