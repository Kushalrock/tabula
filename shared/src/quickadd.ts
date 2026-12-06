// The one-line quick-add grammar: "5600 shoes cash" is a complete entry.
// Words can come in any order; only the amount is required. Pinned by spec/cases/quickadd.json;
// the Dart copy in app/lib/shared/quickadd.dart must pass the same cases.

import { addDays, daysInMonth, monthFromWord, ymd } from "./dates.ts";
import { KNOWN_CURRENCIES, parseAmount } from "./money.ts";

export interface QuickAddContext {
  /** YYYY-MM-DD on the device. */
  today: string;
  baseCurrency: string;
  accounts: { id: string; nickname?: string | null; name: string }[];
  categories: { id: string; name: string; direction: "expense" | "income"; keywords: string[] }[];
  /** Default account; null means "last used". */
  defaultAccountId?: string | null;
  lastUsedAccountId?: string | null;
  /** Past notes and their category, newest first, for guessing. */
  history?: { note: string; category_id: string }[];
}

export type QuickAddField = "amount" | "currency" | "account" | "category" | "date" | "split";

export interface QuickAddResult {
  ok: boolean;
  error?: "no_amount";
  direction: "expense" | "income";
  amount: number | null;
  currency: string;
  account_id: string | null;
  category_id: string | null;
  date: string;
  note: string;
  tags: string[];
  split: { people: string[]; ways: number | null } | null;
  /** Fields that came from the line itself (solid chips). Anything else set was a default (dashed chips). */
  parsed: QuickAddField[];
}

const AMOUNT = /^\+?\d[\d,]*(\.\d+)?[kl]?$/i;
const CURRENCY_SET = new Set<string>(KNOWN_CURRENCIES);

function isCurrencyWord(w: string): boolean {
  return CURRENCY_SET.has(w.toUpperCase());
}

/** Resolves "12 dec" / "dec 12" to the most recent such day not after today. */
function dayMonth(day: number, month: number, today: string): string | null {
  const [ty] = today.split("-").map(Number) as [number];
  for (const y of [ty, ty - 1]) {
    if (day < 1 || day > daysInMonth(y, month)) continue;
    const d = ymd(y, month, day);
    if (d <= today) return d;
  }
  return null;
}

export function guessCategory(note: string, ctx: QuickAddContext, direction: "expense" | "income"): string | null {
  const words = note.toLowerCase().split(/\s+/).filter(Boolean);
  if (!words.length) return null;
  const cats = ctx.categories.filter((c) => c.direction === direction);
  const lower = note.toLowerCase();
  const past = ctx.history?.find((h) => h.note.toLowerCase() === lower && cats.some((c) => c.id === h.category_id));
  if (past) return past.category_id;
  for (const w of words) {
    const byName = cats.find((c) => c.name.toLowerCase() === w);
    if (byName) return byName.id;
    const byKeyword = cats.find((c) => c.keywords.some((k) => k.toLowerCase() === w));
    if (byKeyword) return byKeyword.id;
  }
  const pastWord = ctx.history?.find((h) => {
    const hw = h.note.toLowerCase().split(/\s+/);
    return words.some((w) => w.length > 2 && hw.includes(w)) && cats.some((c) => c.id === h.category_id);
  });
  return pastWord?.category_id ?? null;
}

export function parseQuickAdd(line: string, ctx: QuickAddContext): QuickAddResult {
  const raw = line.trim().split(/\s+/).filter(Boolean);
  const lower = raw.map((w) => w.toLowerCase());
  const used = new Array<boolean>(raw.length).fill(false);
  const parsed = new Set<QuickAddField>();

  // 1. Dates first, so "12 dec" is not read as an amount.
  let date: string | null = null;
  for (let i = 0; i < raw.length && !date; i++) {
    const w = lower[i]!;
    if (w === "today") date = ctx.today;
    else if (w === "yday" || w === "yesterday") date = addDays(ctx.today, -1);
    else if (/^\d{4}-\d{2}-\d{2}$/.test(w)) date = w;
    else {
      const n = /^\d{1,2}$/.test(w) ? Number(w) : null;
      const nextMonth = i + 1 < raw.length ? monthFromWord(lower[i + 1]!) : null;
      const prevMonth = monthFromWord(w);
      const nextDay = i + 1 < raw.length && /^\d{1,2}$/.test(lower[i + 1]!) ? Number(lower[i + 1]) : null;
      if (n !== null && nextMonth) {
        date = dayMonth(n, nextMonth, ctx.today);
        if (date) used[i + 1] = true;
      } else if (prevMonth && nextDay !== null) {
        date = dayMonth(nextDay, prevMonth, ctx.today);
        if (date) used[i + 1] = true;
      }
      if (!date) continue;
    }
    used[i] = true;
    parsed.add("date");
  }

  // 2. Amount: the first number left. A leading + means money in.
  let amountIdx = -1;
  for (let i = 0; i < raw.length; i++) {
    if (!used[i] && AMOUNT.test(raw[i]!)) {
      amountIdx = i;
      used[i] = true;
      break;
    }
  }
  const direction: "expense" | "income" = amountIdx >= 0 && raw[amountIdx]!.startsWith("+") ? "income" : "expense";

  // 3. Currency word right before or after the amount ("usd 40", "40 usd").
  let currency = ctx.baseCurrency;
  if (amountIdx >= 0) {
    for (const j of [amountIdx - 1, amountIdx + 1]) {
      if (j >= 0 && j < raw.length && !used[j] && isCurrencyWord(raw[j]!)) {
        currency = raw[j]!.toUpperCase();
        used[j] = true;
        parsed.add("currency");
        break;
      }
    }
  }
  const amount = amountIdx >= 0 ? parseAmount(raw[amountIdx]!.replace(/^\+/, ""), currency) : null;
  if (amount !== null) parsed.add("amount");

  // 4. Tags (#word), split (@person, /N), account nickname.
  let accountId: string | null = null;
  const tags: string[] = [];
  const people: string[] = [];
  let ways: number | null = null;
  for (let i = 0; i < raw.length; i++) {
    if (used[i]) continue;
    const w = lower[i]!;
    if (w.startsWith("#") && w.length > 1) {
      tags.push(raw[i]!.slice(1));
      used[i] = true;
    } else if (w.startsWith("@") && w.length > 1) {
      people.push(raw[i]!.slice(1));
      used[i] = true;
    } else if (/^\/\d+$/.test(w) && Number(w.slice(1)) >= 2) {
      ways = Number(w.slice(1));
      used[i] = true;
    } else if (!accountId) {
      const acc = ctx.accounts.find((a) => a.nickname?.toLowerCase() === w);
      if (acc) {
        accountId = acc.id;
        used[i] = true;
        parsed.add("account");
      }
    }
  }
  const split = people.length || ways ? { people, ways } : null;
  if (split) parsed.add("split");

  // 5. Whatever is left is the note.
  const note = raw.filter((_, i) => !used[i]).join(" ");
  const categoryId = guessCategory(note, ctx, direction);
  if (categoryId) parsed.add("category");

  return {
    ok: amount !== null,
    ...(amount === null ? { error: "no_amount" as const } : {}),
    direction,
    amount,
    currency,
    account_id: accountId ?? ctx.defaultAccountId ?? ctx.lastUsedAccountId ?? ctx.accounts[0]?.id ?? null,
    category_id: categoryId,
    date: date ?? ctx.today,
    note,
    tags,
    split,
    parsed: [...parsed],
  };
}
