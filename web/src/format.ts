import { formatMoney, type FormatOptions } from "@tabula/shared";
import type { Account, Entry } from "@tabula/schema";
import { useSettings } from "./store.ts";

/** Formats money with the user's grouping. */
export function useMoney() {
  const s = useSettings();
  const grouping = s?.grouping ?? "international";
  return (amount: number, currency: string, opts: FormatOptions = {}) => formatMoney(amount, currency, { grouping, ...opts });
}

const MONTH_NAMES = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];

export function monthName(m: number): string {
  return MONTH_NAMES[m - 1]!;
}

/** "2 Dec"; adds the year when it isn't this year ("1 Jun 2035"). */
export function shortDate(date: string): string {
  const [y, m, d] = date.split("-").map(Number) as [number, number, number];
  const s = `${d} ${MONTH_NAMES[m - 1]!.slice(0, 3)}`;
  return y === new Date().getFullYear() ? s : `${s} ${y}`;
}

export function longDate(date: string): string {
  const [y, m, d] = date.split("-").map(Number) as [number, number, number];
  const wd = new Date(Date.UTC(y, m - 1, d)).toLocaleDateString("en-GB", { weekday: "long", timeZone: "UTC" });
  return `${wd}, ${d} ${MONTH_NAMES[m - 1]}`;
}

/** Spending counts expenses and EMIs; transfers, card payments and settlements are not spending. */
export function isSpending(e: Entry): boolean {
  return e.kind === "expense" || e.kind === "emi";
}

export function isMoneyIn(e: Entry): boolean {
  return e.kind === "income" || e.kind === "refund" || e.kind === "settlement";
}

export function isQuiet(e: Entry): boolean {
  return e.kind === "transfer" || e.kind === "card_payment";
}

/** Balance in the account's currency: opening + in − out; transfers move between accounts. Same as app/lib/data/ledger.dart. */
export function balanceOf(a: Account, entries: Entry[]): number {
  let b = a.opening_balance;
  for (const e of entries) {
    if (e.account_id === a.id) b += isMoneyIn(e) ? e.amount : -e.amount;
    else if (e.to_account_id === a.id && isQuiet(e)) b += e.amount;
  }
  return b;
}
