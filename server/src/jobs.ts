// Scheduled work: daily exchange rates (and filling entries saved while a rate was pending),
// auto-charged Lineup items landing on their date, repeat-charge detection, nightly backup.

import { mkdirSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { ENTITY_NAMES } from "@tabula/schema";
import { addDays, convert, detectSubscriptions, localToday, newId, possibleRenewals, renewed } from "@tabula/shared";
import type { Subscription } from "@tabula/schema";
import { client as sql } from "./db.ts";
import { loadAll, loadEntity } from "./records.ts";
import { serverWrite } from "./sync.ts";

/** Swappable for tests. */
export let ratesFetch: typeof fetch = fetch;
export function setRatesFetch(f: typeof fetch) {
  ratesFetch = f;
}

const RATES_URL = process.env.RATES_URL ?? "https://api.frankfurter.app";

/** Stores today's rates for every base currency in use. Source: ECB via Frankfurter (no key). */
export async function fetchRates(today = localToday()): Promise<number> {
  const bases = (await sql`SELECT DISTINCT base_currency AS c FROM settings WHERE deleted = FALSE`) as { c: string }[];
  let stored = 0;
  for (const { c } of bases) {
    const res = await ratesFetch(`${RATES_URL}/latest?from=${c}`);
    if (!res.ok) throw new Error(`rates ${res.status}`);
    const body = (await res.json()) as { rates: Record<string, number> };
    for (const [quote, rate] of Object.entries(body.rates)) {
      // Stored as "1 quote = x base", the direction entries need.
      const inv = (1 / rate).toPrecision(10);
      await sql`
        INSERT INTO fx_rates (date, base, quote, rate) VALUES (${today}, ${c}, ${quote}, ${inv})
        ON CONFLICT (date, base, quote) DO UPDATE SET rate = excluded.rate`;
      stored++;
    }
  }
  return stored;
}

/** Latest known rate on or before `date`: 1 `quote` = rate `base`. */
export async function rateFor(base: string, quote: string, date: string): Promise<string | null> {
  if (base === quote) return "1";
  const [r] = await sql`
    SELECT rate FROM fx_rates WHERE base = ${base} AND quote = ${quote} AND date <= ${date} ORDER BY date DESC LIMIT 1`;
  if (r) return r.rate as string;
  const [any] = await sql`SELECT rate FROM fx_rates WHERE base = ${base} AND quote = ${quote} ORDER BY date ASC LIMIT 1`;
  return (any?.rate as string) ?? null;
}

/** Entries saved offline in a foreign currency carry rate "0"; give them the day's rate. */
export async function fillPendingRates(): Promise<number> {
  const rows = (await sql`
    SELECT e.*, s.base_currency FROM entry e JOIN settings s ON s.user_id = e.user_id AND s.id = 'main'
    WHERE e.deleted = FALSE AND e.rate = '0'`) as (Record<string, unknown> & { user_id: string; base_currency: string })[];
  let fixed = 0;
  for (const row of rows) {
    const rate = await rateFor(row.base_currency, row.currency as string, row.date as string);
    if (!rate) continue;
    const { user_id, seq: _s, base_currency, ...rec } = row;
    await serverWrite(user_id, [{ entity: "entry", record: { ...rec, id: rec.id as string, rate, base_amount: convert(rec.amount as number, rec.currency as string, base_currency, rate) } }]);
    fixed++;
  }
  return fixed;
}

/**
 * Auto-charged Lineup items (Netflix, Remnote) write their own entry on their date, linked to the item, on
 * the account they are charged to, and roll forward. Items without an account are left for the user.
 */
export async function postAutoLineup(today = localToday()): Promise<number> {
  const users = (await sql`SELECT DISTINCT user_id FROM lineup_item WHERE deleted = FALSE AND active = TRUE AND kind = 'auto'`) as { user_id: string }[];
  let posted = 0;
  for (const { user_id } of users) {
    const items = (await loadEntity(user_id, "lineup_item")).filter((l) => l.active && l.kind === "auto" && l.account_id);
    const entries = await loadEntity(user_id, "entry");
    for (let item of items) {
      for (let n = 0; n < 24 && item.ends_on <= today; n++) {
        const id = `auto_${item.id}_${item.ends_on}`;
        const writes: { entity: "entry" | "lineup_item"; record: Record<string, unknown> & { id: string } }[] = [];
        const roll = (r: object) => r as Record<string, unknown> & { id: string };
        if (!entries.some((e) => e.id === id)) {
          writes.push({
            entity: "entry",
            record: {
              id, kind: "expense", amount: item.usual_amount, currency: item.currency, base_amount: item.usual_amount, rate: "1",
              account_id: item.account_id, to_account_id: null, category_id: item.category_id ?? null, note: item.name, merchant: null,
              date: item.ends_on, tags: [], source: "auto", for_kind: "lineup", for_id: item.id,
            },
          });
          posted++;
        }
        item = { ...item, ...renewed(item, item.ends_on, item.usual_days, item.usual_amount) };
        writes.push({ entity: "lineup_item", record: roll(item) });
        await serverWrite(user_id, writes);
      }
    }
  }
  return posted;
}

const PERIOD_DAYS: Record<string, number> = { monthly: 30, quarterly: 91, yearly: 365, none: 30 };

/** One-time move: old subscription records become Lineup items (kind "auto"). Safe to run repeatedly. */
export async function migrateSubscriptionsToLineup(): Promise<number> {
  const rows = (await sql`SELECT DISTINCT user_id FROM subscription WHERE deleted = FALSE`) as { user_id: string }[];
  let moved = 0;
  for (const { user_id } of rows) {
    const subs = await loadEntity(user_id, "subscription");
    const lineup = await loadEntity(user_id, "lineup_item");
    for (const s of subs) {
      const id = `ln_${s.id}`;
      if (!lineup.some((l) => l.id === id) && s.status !== "ignored") {
        const days = PERIOD_DAYS[s.period] ?? 30;
        await serverWrite(user_id, [{
          entity: "lineup_item",
          record: {
            id, name: s.name, kind: "auto", ends_on: s.next_date, started_on: s.last_charged ?? addDays(s.next_date, -days),
            usual_amount: s.amount, usual_days: days, currency: s.currency, options: null, match: s.match, account_id: s.account_id ?? null,
            category_id: s.category_id ?? null, remind_days: 3, set_aside: 0, active: s.status === "active", note: null,
          },
        }]);
        moved++;
      }
      await serverWrite(user_id, [{ entity: "subscription", record: { ...s, deleted: true } }]);
    }
  }
  return moved;
}

/**
 * Repeating charges become Lineup items (kind "auto"). Auto-charged items roll forward when their charge
 * arrives: the window restarts at the charge and the price is updated.
 */
export async function detectAllSubscriptions(): Promise<number> {
  const users = (await sql`SELECT id FROM users`) as { id: string }[];
  let added = 0;
  for (const { id: userId } of users) {
    const [entries, lineup] = await Promise.all([loadEntity(userId, "entry"), loadEntity(userId, "lineup_item")]);
    const known = lineup.map((l) => ({ match: (l.match ?? l.name).toLowerCase(), deleted: false })) as unknown as Subscription[];
    for (const c of detectSubscriptions(entries, known)) {
      const days = PERIOD_DAYS[c.period] ?? 30;
      await serverWrite(userId, [{
        entity: "lineup_item",
        record: {
          id: `ln_${newId()}`, name: c.name, kind: "auto", ends_on: c.next_date, started_on: c.last_charged, usual_amount: c.amount,
          usual_days: days, currency: c.currency, options: null, match: c.match, account_id: c.account_id, category_id: c.category_id,
          remind_days: 3, set_aside: 0, active: true, note: null,
        },
      }]);
      added++;
    }
    for (const l of lineup.filter((l) => l.active && l.kind === "auto")) {
      // A charge counts as the next renewal only once at least half a cycle has passed (an SMS a day after
      // the auto entry is the same charge, not another one).
      const after = addDays(l.started_on, Math.floor(l.usual_days / 2));
      const last = possibleRenewals(l, entries)
        .filter((e) => e.date > after && !e.for_kind)
        .sort((a, b) => (a.date < b.date ? 1 : -1))[0];
      if (!last) continue;
      await serverWrite(userId, [
        { entity: "entry", record: { ...last, for_kind: "lineup", for_id: l.id } },
        { entity: "lineup_item", record: { ...l, ...renewed(l, last.date, l.usual_days, last.amount) } },
      ]);
    }
  }
  return added;
}

/** Nightly JSON backup of every user's records (and accounts metadata, without password hashes). */
export async function backup(dir = process.env.BACKUP_DIR, keep = 14): Promise<string | null> {
  if (!dir) return null;
  mkdirSync(dir, { recursive: true });
  const users = (await sql`SELECT id, email, created_at FROM users`) as { id: string; email: string }[];
  const out: Record<string, unknown> = { made_at: new Date().toISOString(), entities: ENTITY_NAMES, users: [] as unknown[] };
  for (const u of users) (out.users as unknown[]).push({ ...u, records: await loadAll(u.id) });
  const file = join(dir, `tabula-${new Date().toISOString().slice(0, 10)}.json`);
  writeFileSync(file, JSON.stringify(out));
  const old = readdirSync(dir).filter((f) => /^tabula-\d{4}-\d{2}-\d{2}\.json$/.test(f)).sort().reverse().slice(keep);
  for (const f of old) rmSync(join(dir, f));
  return file;
}

/** Runs the daily set once. */
export async function daily(): Promise<void> {
  await fetchRates().catch((e) => console.error("rates", e));
  await fillPendingRates();
  await postAutoLineup();
  await detectAllSubscriptions();
  await backup();
}
