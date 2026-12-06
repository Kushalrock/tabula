// Local-first sync. Devices push whole records with a hybrid-logical-clock `updated_at`; the newer
// clock wins per record. Pull returns everything changed after a cursor (the global change sequence).

import { isEntityName, validateRecord, type EntityName } from "@tabula/schema";
import { Clock } from "@tabula/shared";
import { and, asc, getTableColumns, gt, sql } from "drizzle-orm";
import type { PgTable } from "drizzle-orm/pg-core";
import { db } from "./db.ts";
import { entityTables } from "./tables.ts";

export const serverClock = new Clock("server");

export interface Change {
  entity: EntityName;
  record: Record<string, unknown> & { id: string; updated_at: string };
}

export class SyncError extends Error {
  constructor(message: string, readonly status = 400) {
    super(message);
  }
}

const MAX_PUSH = 500;
const PULL_LIMIT = 1000;

export function validateChanges(body: unknown): Change[] {
  const changes = (body as { changes?: unknown })?.changes;
  if (!Array.isArray(changes)) throw new SyncError("Expected { changes: [...] }");
  if (changes.length > MAX_PUSH) throw new SyncError(`Push at most ${MAX_PUSH} changes at a time`);
  return changes.map((c, i) => {
    const entity = String(c?.entity ?? "");
    if (!isEntityName(entity)) throw new SyncError(`Change ${i}: unknown entity "${entity}"`);
    const err = validateRecord(entity, c.record);
    if (err) throw new SyncError(`Change ${i}: ${err}`);
    return { entity, record: c.record };
  });
}

function table(entity: EntityName): PgTable {
  return entityTables[entity] as unknown as PgTable;
}

/** Writes one record for `userId` unless a newer version is already stored. */
async function upsert(tx: typeof db, userId: string, entity: EntityName, record: Record<string, unknown>) {
  const t = table(entity);
  const cols = getTableColumns(t);
  const row: Record<string, unknown> = { user_id: userId };
  const set: Record<string, unknown> = { seq: sql`nextval('change_seq')` };
  for (const key of Object.keys(cols)) {
    if (key === "user_id" || key === "seq") continue;
    row[key] = record[key] ?? null;
    if (key !== "id") set[key] = sql.raw(`excluded."${key}"`);
  }
  await tx
    .insert(t)
    .values(row)
    .onConflictDoUpdate({
      target: [cols.user_id!, cols.id!],
      set,
      setWhere: sql`${cols.updated_at} < excluded.updated_at`,
    });
}

export async function push(userId: string, changes: Change[]): Promise<{ applied: number }> {
  await db.transaction(async (tx) => {
    // One writer per user at a time, so sequence numbers commit in order and pull never skips one.
    await tx.execute(sql`SELECT pg_advisory_xact_lock(hashtext(${userId}))`);
    for (const c of changes) {
      serverClock.receive(c.record.updated_at);
      await upsert(tx as unknown as typeof db, userId, c.entity, c.record);
    }
  });
  return { applied: changes.length };
}

/** Server-side writes (seeding, later the rule runner and dedup engine) go through here. */
export async function serverWrite(userId: string, changes: { entity: EntityName; record: Record<string, unknown> & { id: string } }[]) {
  await push(
    userId,
    changes.map((c) => ({ entity: c.entity, record: { deleted: false, ...c.record, updated_at: serverClock.now() } })),
  );
}

export async function pull(userId: string, cursor: number): Promise<{ changes: Change[]; cursor: number; more: boolean }> {
  const all: { seq: number; change: Change }[] = [];
  for (const entity of Object.keys(entityTables) as EntityName[]) {
    const t = table(entity);
    const cols = getTableColumns(t);
    const rows = (await db
      .select()
      .from(t)
      .where(and(sql`${cols.user_id} = ${userId}`, gt(cols.seq!, cursor)))
      .orderBy(asc(cols.seq!))
      .limit(PULL_LIMIT)) as Record<string, unknown>[];
    for (const r of rows) {
      const { user_id: _u, seq, ...record } = r;
      all.push({ seq: Number(seq), change: { entity, record: record as Change["record"] } });
    }
  }
  all.sort((a, b) => a.seq - b.seq);
  const page = all.slice(0, PULL_LIMIT);
  return {
    changes: page.map((p) => p.change),
    cursor: page.length ? page[page.length - 1]!.seq : cursor,
    more: all.length > PULL_LIMIT,
  };
}
