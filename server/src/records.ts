// Reading a user's synced records on the server, and partial server-side updates.

import { ENTITY_NAMES, type EntityMap, type EntityName } from "@tabula/schema";
import { and, eq, getTableColumns } from "drizzle-orm";
import type { PgTable } from "drizzle-orm/pg-core";
import { db } from "./db.ts";
import { entityTables } from "./tables.ts";
import { serverWrite } from "./sync.ts";

export type AllRecords = { [E in EntityName]: EntityMap[E][] };

function strip(row: Record<string, unknown>) {
  const { user_id: _u, seq: _s, ...rec } = row;
  return rec;
}

export async function loadEntity<E extends EntityName>(userId: string, entity: E): Promise<EntityMap[E][]> {
  const t = entityTables[entity] as unknown as PgTable;
  const cols = getTableColumns(t);
  const rows = (await db.select().from(t).where(and(eq(cols.user_id!, userId), eq(cols.deleted!, false)))) as Record<string, unknown>[];
  return rows.map(strip) as unknown as EntityMap[E][];
}

/** Every live record of a user. */
export async function loadAll(userId: string): Promise<AllRecords> {
  const out = {} as Record<string, unknown[]>;
  await Promise.all(ENTITY_NAMES.map(async (e) => (out[e] = await loadEntity(userId, e))));
  return out as AllRecords;
}

/** Every record of a user, deleted ones included (exports carry deletions so a restore applies them). */
export async function loadEverything(userId: string): Promise<Record<EntityName, Record<string, unknown>[]>> {
  const out = {} as Record<EntityName, Record<string, unknown>[]>;
  await Promise.all(
    ENTITY_NAMES.map(async (e) => {
      const t = entityTables[e] as unknown as PgTable;
      const cols = getTableColumns(t);
      const rows = (await db.select().from(t).where(eq(cols.user_id!, userId))) as Record<string, unknown>[];
      out[e] = rows.map(strip);
    }),
  );
  return out;
}

export async function getRecord<E extends EntityName>(userId: string, entity: E, id: string): Promise<EntityMap[E] | null> {
  const t = entityTables[entity] as unknown as PgTable;
  const cols = getTableColumns(t);
  const [row] = (await db.select().from(t).where(and(eq(cols.user_id!, userId), eq(cols.id!, id)))) as Record<string, unknown>[];
  return row ? (strip(row) as unknown as EntityMap[E]) : null;
}

/** Merges fields into an existing record and writes it with a fresh server clock. */
export async function serverUpdate<E extends EntityName>(userId: string, entity: E, id: string, fields: Partial<EntityMap[E]>): Promise<boolean> {
  const cur = await getRecord(userId, entity, id);
  if (!cur) return false;
  await serverWrite(userId, [{ entity, record: { ...(cur as unknown as Record<string, unknown>), ...fields, id } }]);
  return true;
}
