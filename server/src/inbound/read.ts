// Reading one stored message into a detection, without touching the database. process.ts loads the
// user's records and applies the writes; the phone runs a Dart copy of this (app/lib/shared/inbound/read.dart)
// in private mode. spec/cases/inbound.json pins both copies.

import type { Detection } from "@tabula/schema";
import { parseMessage, type Parsed } from "./rules.ts";
import { dayOf } from "./text.ts";

export interface RawMessage {
  id: string;
  source: "email" | "sms" | "notification";
  source_account: string;
  sender: string;
  subject: string;
  body: string;
  received_at: Date | number | string;
}

export interface ReadContext {
  /** Live (not deleted, not archived) accounts. */
  accounts: { id: string; last4: string | null; kind: string }[];
  /** Live detections. */
  detections: Detection[];
  /** Live learned clean-up rules. */
  merchantRules: { pattern: string; name: string; category_id: string | null }[];
  /** Live (not archived) friends. */
  people: { name: string; upi_id: string | null }[];
  /** Live entries. */
  entries: { id: string; date: string; account_id: string; amount: number; currency: string }[];
  /** Money time zone for the message's calendar day. */
  tz?: string;
}

export interface ReadResult {
  outcome: "ignored" | "known-payment" | "detected";
  /** Rule that read it (null when ignored). */
  rule: string | null;
  writes: { entity: "detection"; record: Record<string, unknown> & { id: string } }[];
}

const DAY = 86_400_000;
const daysApart = (a: string, b: string) => Math.abs(Date.parse(a) - Date.parse(b)) / DAY;
const live = <T>(l: T[]) => l.filter((x) => (x as { deleted?: boolean }).deleted !== true && (x as { archived?: boolean }).archived !== true);

/** Reads one message against the user's records: ignore it, call it a known payment, or detect it. */
export function readMessage(raw: RawMessage, ctx: ReadContext): ReadResult {
  const text = `${raw.subject}\n${raw.body}`;
  const parsed: Parsed | null = parseMessage(raw.source, raw.sender, text);
  if (!parsed) return { outcome: "ignored", rule: null, writes: [] };
  const date = ctx.tz ? dayOf(new Date(raw.received_at), ctx.tz) : dayOf(new Date(raw.received_at));
  const rawId = raw.id;

  const accounts = live(ctx.accounts);
  const accountId = parsed.last4 ? (accounts.find((a) => a.last4 === parsed.last4)?.id ?? null) : null;
  const account = accounts.find((a) => a.id === accountId);

  // The same payment seen from another source (SMS + notification) is one detection, not two.
  const recent = live(ctx.detections).filter((d) => d.amount === parsed.amount && d.currency === parsed.currency && d.source_ref !== rawId);
  const near = recent.filter((d) => daysApart(d.date, date) <= 2);
  const twin = near.find((d) => d.direction === parsed.direction && (!d.last4 || !parsed.last4 || d.last4 === parsed.last4));
  if (twin) return { outcome: "known-payment", rule: parsed.rule, writes: [] };

  // Money leaving one of my accounts and arriving in another is one transfer (or a card bill payment).
  const other = near.find(
    (d) => d.direction !== parsed.direction && d.status === "pending" && d.account_id && accountId && d.account_id !== accountId,
  );
  if (other) {
    const from = parsed.direction === "expense" ? accountId! : other.account_id!;
    const to = parsed.direction === "expense" ? other.account_id! : accountId!;
    const toKind = accounts.find((a) => a.id === to)?.kind;
    return {
      outcome: "known-payment",
      rule: parsed.rule,
      writes: [{
        entity: "detection",
        record: { ...other, account_id: from, to_account_id: to, suggested_kind: toKind === "credit_card" ? "card_payment" : "transfer", pair_id: `d_${rawId}` },
      }],
    };
  }

  // Learned clean-up rules (from corrections) rename the merchant and pick the category.
  const hay = `${parsed.merchant ?? ""} ${text}`.toLowerCase();
  const rule = live(ctx.merchantRules)
    .filter((r) => r.pattern && hay.includes(r.pattern.toLowerCase()))
    .sort((a, b) => b.pattern.length - a.pattern.length)[0];

  let suggested: Detection["suggested_kind"] = null;
  let toAccount: string | null = null;
  const lower = text.toLowerCase();
  if (parsed.direction === "income" && /\brefund|reversal|reversed|cashback\b/.test(lower)) suggested = "refund";
  if (parsed.direction === "income" && account?.kind === "credit_card") {
    suggested = "card_payment";
    toAccount = account.id;
  }
  if (parsed.direction === "expense" && /credit card (?:bill|payment)|card payment|towards your card/.test(lower)) {
    const card = accounts.find((a) => a.kind === "credit_card" && a.last4 && lower.includes(a.last4));
    if (card) {
      suggested = "card_payment";
      toAccount = card.id;
    }
  }
  if (parsed.direction === "income" && !suggested) {
    const from = (parsed.merchant ?? "").toLowerCase();
    if (live(ctx.people).some((p) => (p.upi_id && lower.includes(p.upi_id.toLowerCase())) || (p.name.length > 2 && from.includes(p.name.toLowerCase().split(" ")[0]!)))) {
      suggested = "settlement";
    }
  }

  // An entry already written by hand for this payment is shown alongside, so accepting doesn't double count.
  const match = live(ctx.entries).find(
    (e) => e.amount === parsed.amount && e.currency === parsed.currency && daysApart(e.date, date) <= 2 && (!accountId || e.account_id === accountId),
  );

  const snippet = `${raw.subject ? `${raw.subject} — ` : ""}${raw.body}`.replace(/\s+/g, " ").slice(0, 280);
  return {
    outcome: "detected",
    rule: parsed.rule,
    writes: [{
      entity: "detection",
      record: {
        id: `d_${rawId}`,
        source: raw.source,
        source_ref: rawId,
        source_account: raw.source_account,
        sender: raw.sender,
        snippet,
        rule_id: parsed.rule,
        direction: parsed.direction,
        amount: parsed.amount,
        currency: parsed.currency,
        account_id: suggested === "card_payment" && toAccount === accountId ? null : accountId,
        last4: parsed.last4,
        merchant: rule?.name ?? parsed.merchant,
        date,
        status: "pending",
        entry_id: null,
        match_entry_id: match?.id ?? null,
        suggested_kind: suggested,
        to_account_id: toAccount,
        category_id: rule?.category_id ?? null,
        pair_id: null,
      },
    }],
  };
}
