// Credit cards: limit used, statement and due dates, the bill so far, EMIs sitting on the card.

import type { Account, Entry, Owed } from "@tabula/schema";
import { addMonths, dayInMonth } from "./dates.ts";
import { balanceOf } from "./ledger.ts";

export interface CardSummary {
  /** Money owed on the card now (positive). */
  used: number;
  limit: number | null;
  available: number | null;
  lastStatement: string | null;
  nextStatement: string | null;
  dueDate: string | null;
  /** Spending since the last statement date. */
  billSoFar: number;
  /** Owed items (EMIs) that sit on this card. */
  emis: Owed[];
  /** Still owed across those EMIs beyond this month's instalment (blocks the limit, not due now). */
  emiOwed: number;
}

export function cardSummary(card: Account, entries: Entry[], owed: Owed[], today: string): CardSummary {
  const used = Math.max(0, -balanceOf(card, entries));
  let lastStatement: string | null = null;
  let nextStatement: string | null = null;
  let dueDate: string | null = null;
  if (card.bill_day) {
    const thisMonth = dayInMonth(today, card.bill_day);
    lastStatement = thisMonth <= today ? thisMonth : dayInMonth(addMonths(today, -1), card.bill_day);
    nextStatement = dayInMonth(addMonths(lastStatement, 1), card.bill_day);
    if (card.due_day) {
      const due = dayInMonth(lastStatement, card.due_day);
      dueDate = due > lastStatement ? due : dayInMonth(addMonths(lastStatement, 1), card.due_day);
    }
  }
  const billSoFar = entries
    .filter((e) => !e.deleted && e.account_id === card.id && (e.kind === "expense" || e.kind === "emi") && (!lastStatement || e.date > lastStatement))
    .reduce((a, e) => a + e.amount, 0);
  const emis = owed.filter((o) => !o.deleted && o.active && o.account_id === card.id);
  const emiOwed = emis.reduce((a, o) => a + Math.max(0, o.left - o.must_amount), 0);
  const limit = card.credit_limit ?? null;
  return { used, limit, available: limit === null ? null : limit - used - emiOwed, lastStatement, nextStatement, dueDate, billSoFar, emis, emiOwed };
}
