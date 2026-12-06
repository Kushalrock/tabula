// Accepting or dismissing detections from To confirm. Same behaviour as app/lib/data/detections.dart.

import type { Detection, Entry } from "@tabula/schema";
import { guessCategory, newId } from "@tabula/shared";
import { store } from "./store.ts";
import { coversOf, linkEffects, type ForKind, type LinkChoice } from "./links.ts";
import { quickAddContext } from "./entries.ts";

export interface AcceptEdits {
  /** Corrected merchant name; a clean-up rule is learned from it. */
  name?: string;
  categoryId?: string | null;
  /** What it pays towards, with the same effects as paying from Lineup ("Education loan, covers 2 EMIs"). */
  link?: { kind: ForKind; id: string; choice?: LinkChoice };
}

const SOURCE: Record<Detection["source"], Entry["source"]> = { email: "email", sms: "sms", notification: "notification", statement: "statement" };

/** Creates the entry for a detected payment and marks the detection (and its pair) accepted. */
export async function acceptDetection(d: Detection, edits: AcceptEdits = {}): Promise<void> {
  const ctx = quickAddContext();
  const settings = store.get("settings", "main")!;
  const base = settings.base_currency;
  const same = d.currency === base;
  const kind: Entry["kind"] = d.suggested_kind ?? (d.direction === "income" ? "income" : "expense");
  const moving = kind === "transfer" || kind === "card_payment";
  const name = edits.name?.trim() || d.merchant || "";
  const categoryId = moving ? null : edits.categoryId !== undefined ? edits.categoryId : (d.category_id ?? guessCategory(name, ctx, d.direction));
  const entry: Partial<Entry> = {
    kind,
    amount: d.amount,
    currency: d.currency,
    base_amount: same ? d.amount : 0,
    rate: same ? "1" : "0",
    account_id: d.account_id ?? ctx.defaultAccountId ?? ctx.lastUsedAccountId ?? ctx.accounts[0]!.id,
    to_account_id: moving ? (d.to_account_id ?? null) : null,
    category_id: categoryId,
    note: name,
    merchant: name || null,
    date: d.date,
    tags: [],
    source: SOURCE[d.source],
    event_id: settings.active_event_id && !moving ? settings.active_event_id : null,
  };
  const effects = edits.link && !moving ? linkEffects(edits.link.kind, edits.link.id, d.amount, d.date, edits.link.choice) : null;
  if (effects && edits.link) Object.assign(entry, {
    for_kind: edits.link.kind, for_id: edits.link.id, interest: effects.interest,
    covers: (edits.link.kind === "owed" || edits.link.kind === "investment") && coversOf(edits.link.choice) > 1 ? coversOf(edits.link.choice) : null,
  });
  const [rec] = await store.write([{ entity: "entry", record: entry }, ...(effects?.changes ?? [])]);
  const changes: Parameters<typeof store.write>[0] = [{ entity: "detection", record: { id: d.id, status: "accepted", entry_id: rec!.id } }];
  if (d.pair_id) changes.push({ entity: "detection", record: { id: d.pair_id, status: "accepted", entry_id: rec!.id } });
  // Learn: a renamed merchant or a changed category becomes a clean-up rule.
  const raw = d.merchant?.trim().toLowerCase();
  if (raw && ((edits.name && edits.name.trim() !== d.merchant) || (edits.categoryId && edits.categoryId !== d.category_id))) {
    changes.push({ entity: "merchant_rule", record: { id: newId(), pattern: raw, name: name, category_id: categoryId } });
  }
  await store.write(changes);
}

/** The payment is already written down: link it instead of adding another entry. */
export async function linkDetection(d: Detection, entryId: string): Promise<void> {
  await store.write([{ entity: "detection", record: { id: d.id, status: "accepted", entry_id: entryId } }]);
}

export async function dismissDetection(d: Detection): Promise<void> {
  await store.write([{ entity: "detection", record: { id: d.id, status: "dismissed" } }]);
}

/** The payment is already in the ledger (an auto Lineup charge, an entry written by hand): drop it quietly. */
export async function alreadyRecorded(d: Detection): Promise<void> {
  const changes: Parameters<typeof store.write>[0] = [{ entity: "detection", record: { id: d.id, status: "dismissed" } }];
  if (d.pair_id) changes.push({ entity: "detection", record: { id: d.pair_id, status: "dismissed" } });
  await store.write(changes);
}
