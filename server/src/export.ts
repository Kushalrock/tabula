// Export everything (JSON) or entries (CSV, for an accountant). Never includes passwords or tokens.
// GET /export/json and POST /import use the phone's backup format (app/lib/data/backup.dart):
//   { app: "tabula", v: 1, exported_at, entities: { <entity>: [records with id and updated_at] } }
// Import writes through the sync push path (validated, newer updated_at wins), so importing twice never
// duplicates and an older copy never overwrites a newer one.

import { Hono } from "hono";
import { ENTITY_NAMES, isEntityName } from "@tabula/schema";
import { formatMoney } from "@tabula/shared";
import type { Env } from "./app.ts";
import { loadAll, loadEntity, loadEverything } from "./records.ts";
import { mirrorChanges } from "./mirror.ts";
import { push, validateChanges, SyncError, type Change } from "./sync.ts";

export const EXPORT_APP = "tabula";
export const EXPORT_VERSION = 1;
const IMPORT_BATCH = 500;

/** Checks an import file and returns its records as sync changes. Throws SyncError (nothing written). */
const categoryKey = (name: unknown, direction: unknown) => `${String(direction)}|${String(name ?? "").trim().toLowerCase()}`;

/**
 * An account already has categories (seeded or its own). An imported category with the same name and
 * direction as a live existing one (but another id) is dropped, and every `category_id` in the imported
 * records points at the existing id instead, so importing never duplicates "Food". Others import as they are.
 */
export function remapCategories(changes: Change[], existing: { id: string; name: string; direction: string }[]): Change[] {
  const byKey = new Map(existing.map((c) => [categoryKey(c.name, c.direction), c.id]));
  const ids = new Set(existing.map((c) => c.id));
  const remap = new Map<string, string>();
  for (const c of changes) {
    if (c.entity !== "category" || c.record.deleted || ids.has(c.record.id)) continue;
    const target = byKey.get(categoryKey(c.record.name, c.record.direction));
    if (target) remap.set(c.record.id, target);
  }
  if (!remap.size) return changes;
  return changes
    .filter((c) => !(c.entity === "category" && remap.has(c.record.id)))
    .map((c) => {
      const to = typeof c.record.category_id === "string" ? remap.get(c.record.category_id) : undefined;
      return to ? { ...c, record: { ...c.record, category_id: to } } : c;
    });
}

export function importChanges(body: unknown): { changes: Change[]; skipped: number } {
  const file = body as { app?: unknown; v?: unknown; entities?: unknown; encrypted?: unknown } | null;
  if (!file || file.app !== EXPORT_APP) throw new SyncError("Not a Tabula export");
  if (typeof file.v !== "number" || file.v > EXPORT_VERSION) throw new SyncError("This export is from a newer Tabula");
  if (file.encrypted) throw new SyncError("This backup is locked; open it on the phone first");
  if (!file.entities || typeof file.entities !== "object") throw new SyncError("Expected { entities: { name: [records] } }");
  const raw: { entity: string; record: unknown }[] = [];
  let skipped = 0;
  for (const [entity, list] of Object.entries(file.entities as Record<string, unknown>)) {
    if (!isEntityName(entity) || !Array.isArray(list)) {
      skipped += Array.isArray(list) ? list.length : 0;
      continue;
    }
    for (const record of list) raw.push({ entity, record });
  }
  const changes: Change[] = [];
  for (let i = 0; i < raw.length; i += IMPORT_BATCH) changes.push(...validateChanges({ changes: raw.slice(i, i + IMPORT_BATCH) }));
  return { changes, skipped };
}

const csvCell = (v: unknown) => {
  const s = v === null || v === undefined ? "" : String(v);
  // Leading = + - @ would run as formulas in spreadsheets.
  const safe = /^[=+\-@]/.test(s) ? `'${s}` : s;
  return /[",\n]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
};

export function exportRoutes() {
  const r = new Hono<Env>();

  r.get("/export", async (c) => {
    const user = c.get("user");
    const all = await loadAll(user.id);
    const format = c.req.query("format") ?? "json";
    const stamp = new Date().toISOString().slice(0, 10);
    if (format === "json") {
      return new Response(JSON.stringify({ exported_at: new Date().toISOString(), email: user.email, entities: ENTITY_NAMES, records: all }, null, 1), {
        headers: { "content-type": "application/json", "content-disposition": `attachment; filename="tabula-${stamp}.json"` },
      });
    }
    // CSV of entries, filtered like the Statement page (optional from/to/tag).
    const from = c.req.query("from") ?? "0000-01-01";
    const to = c.req.query("to") ?? "9999-12-31";
    const tag = c.req.query("tag");
    const settings = all.settings.find((s) => s.id === "main");
    const base = settings?.base_currency ?? "INR";
    const name = <T extends { id: string; name: string }>(list: T[], id?: string | null) => list.find((x) => x.id === id)?.name ?? "";
    const origin = new URL(c.req.url).origin;
    const header = ["date", "kind", "amount", "currency", `amount_${base}`, "account", "category", "note", "merchant", "tags", "source", "receipt"];
    const rows = all.entry
      .filter((e) => e.date >= from && e.date <= to && (!tag || e.tags.includes(tag)))
      .sort((a, b) => (a.date < b.date ? -1 : 1))
      .map((e) => [
        e.date, e.kind, formatMoney(e.amount, e.currency, { bare: true, minor: "always" }).replace(/,/g, ""), e.currency,
        formatMoney(e.base_amount, base, { bare: true, minor: "always" }).replace(/,/g, ""), name(all.account, e.account_id),
        name(all.category, e.category_id), e.note, e.merchant ?? "", e.tags.join("; "),
        name(all.source, e.source_id), e.receipt_id ? `${origin}/api/files/${e.receipt_id}` : "",
      ]);
    const csv = [header, ...rows].map((r) => r.map(csvCell).join(",")).join("\r\n");
    return new Response(`﻿${csv}`, {
      headers: { "content-type": "text/csv; charset=utf-8", "content-disposition": `attachment; filename="tabula-entries-${stamp}.csv"` },
    });
  });

  r.get("/export/json", async (c) => {
    const all = await loadEverything(c.get("user").id);
    const stamp = new Date().toISOString().slice(0, 10);
    const body = { app: EXPORT_APP, v: EXPORT_VERSION, exported_at: new Date().toISOString(), entities: all };
    return new Response(JSON.stringify(body), {
      headers: { "content-type": "application/json", "content-disposition": `attachment; filename="tabula-export-${stamp}.json"` },
    });
  });

  r.post("/import", async (c) => {
    const userId = c.get("user").id;
    try {
      const parsed = importChanges(await c.req.json().catch(() => null));
      const changes = remapCategories(parsed.changes, await loadEntity(userId, "category"));
      const skipped = parsed.skipped + parsed.changes.length - changes.length;
      for (let i = 0; i < changes.length; i += IMPORT_BATCH) {
        const batch = changes.slice(i, i + IMPORT_BATCH);
        await push(userId, batch);
        await mirrorChanges(userId, batch).catch((e) => console.error("mirror", e));
      }
      return c.json({ received: changes.length, skipped });
    } catch (e) {
      if (e instanceof SyncError) return c.json({ error: e.message }, e.status as 400);
      throw e;
    }
  });

  return r;
}
