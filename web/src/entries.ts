import type { Entry } from "@tabula/schema";
import { localToday, type QuickAddContext, type QuickAddResult } from "@tabula/shared";
import { store } from "./store.ts";

/** Everything quick add needs to know, from the current records. */
export function quickAddContext(): QuickAddContext {
  const settings = store.get("settings", "main");
  const entries = store.all("entry").slice().sort((a, b) => (a.updated_at < b.updated_at ? 1 : -1));
  return {
    today: localToday(),
    baseCurrency: settings?.base_currency ?? "INR",
    accounts: store.all("account").filter((a) => !a.archived).sort((a, b) => a.sort - b.sort),
    // Books are gone; tags (#business) group entries instead.
    categories: store.all("category").filter((c) => !c.archived),
    defaultAccountId: settings?.default_account_id ?? null,
    lastUsedAccountId: entries[0]?.account_id ?? null,
    history: entries.filter((e) => e.category_id && e.note).slice(0, 300).map((e) => ({ note: e.note, category_id: e.category_id! })),
  };
}

/**
 * Turns a parsed line into an entry. Foreign-currency entries get rate "0" (pending) until the
 * daily exchange-rate job exists; base totals skip them until then.
 */
export function entryFromQuickAdd(r: QuickAddResult, base: string): Omit<Entry, "id" | "updated_at" | "deleted"> {
  const same = r.currency === base;
  return {
    kind: r.direction === "income" ? "income" : "expense",
    amount: r.amount!,
    currency: r.currency,
    base_amount: same ? r.amount! : 0,
    rate: same ? "1" : "0",
    account_id: r.account_id!,
    to_account_id: null,
    category_id: r.category_id,
    note: r.note,
    merchant: null,
    date: r.date,
    tags: r.tags,
    source: "web",
  };
}
