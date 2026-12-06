// The website's copy of the user's records. It pulls everything after a cursor and pushes each write
// straight away. (The phone keeps a full offline SQLite copy; the website is an online desk.)

import { useSyncExternalStore } from "react";
import { ENTITY_NAMES, type EntityMap, type EntityName } from "@tabula/schema";
import { Clock, newId } from "@tabula/shared";
import { api } from "./api.ts";

type Rec = EntityMap[EntityName];

function deviceNode(): string {
  try {
    let n = localStorage.getItem("tabula.node");
    if (!n) {
      n = `w${newId().slice(-8)}`;
      localStorage.setItem("tabula.node", n);
    }
    return n;
  } catch {
    return `w${newId().slice(-8)}`;
  }
}

class Store {
  private data = new Map<EntityName, Map<string, Rec>>(ENTITY_NAMES.map((e) => [e, new Map()]));
  private snapshots = new Map<EntityName, Rec[]>();
  private listeners = new Set<() => void>();
  private cursor = 0;
  readonly clock = new Clock(deviceNode());
  ready = false;

  subscribe = (fn: () => void) => {
    this.listeners.add(fn);
    return () => this.listeners.delete(fn);
  };

  private emit(changed: Iterable<EntityName>) {
    for (const e of changed) this.snapshots.delete(e);
    for (const fn of this.listeners) fn();
  }

  all<E extends EntityName>(entity: E): EntityMap[E][] {
    let snap = this.snapshots.get(entity);
    if (!snap) {
      snap = [...this.data.get(entity)!.values()].filter((r) => !r.deleted);
      this.snapshots.set(entity, snap);
    }
    return snap as EntityMap[E][];
  }

  get<E extends EntityName>(entity: E, id: string): EntityMap[E] | undefined {
    const r = this.data.get(entity)!.get(id);
    return r && !r.deleted ? (r as EntityMap[E]) : undefined;
  }

  private apply(entity: EntityName, rec: Rec): boolean {
    const map = this.data.get(entity)!;
    const cur = map.get(rec.id);
    if (cur && cur.updated_at >= rec.updated_at) return false;
    map.set(rec.id, rec);
    this.clock.receive(rec.updated_at);
    return true;
  }

  async pull(): Promise<void> {
    const changed = new Set<EntityName>();
    for (;;) {
      const res = await api<{ changes: { entity: EntityName; record: Rec }[]; cursor: number; more: boolean }>(
        `/sync/pull?cursor=${this.cursor}`,
      );
      for (const c of res.changes) if (this.apply(c.entity, c.record)) changed.add(c.entity);
      this.cursor = res.cursor;
      if (!res.more) break;
    }
    this.ready = true;
    this.emit(changed.size ? changed : ENTITY_NAMES);
  }

  /** Creates or replaces records, then pushes them. */
  async write(changes: { entity: EntityName; record: Partial<Rec> & { id?: string } }[]): Promise<Rec[]> {
    const out = changes.map(({ entity, record }) => {
      const id = record.id ?? newId();
      const prev = this.data.get(entity)!.get(id);
      const rec = { ...(prev ?? {}), deleted: false, ...record, id, updated_at: this.clock.now() } as Rec;
      this.apply(entity, rec);
      return { entity, record: rec };
    });
    this.emit(new Set(changes.map((c) => c.entity)));
    await api("/sync/push", { body: { changes: out } });
    return out.map((o) => o.record);
  }

  /** Every record of an entity, deleted ones included (link sync compares against tombstones). */
  raw<E extends EntityName>(entity: E): EntityMap[E][] {
    return [...this.data.get(entity)!.values()] as EntityMap[E][];
  }

  /** Writes records that carry their own `updated_at` (link sync): newer wins, older are skipped. */
  async merge(changes: { entity: EntityName; record: Rec }[]): Promise<number> {
    const applied = changes.filter((c) => this.apply(c.entity, c.record));
    if (!applied.length) return 0;
    this.emit(new Set(applied.map((c) => c.entity)));
    await api("/sync/push", { body: { changes: applied } });
    return applied.length;
  }

  async remove(entity: EntityName, id: string): Promise<void> {
    await this.write([{ entity, record: { id, deleted: true } as Partial<Rec> }]);
  }

  reset() {
    for (const m of this.data.values()) m.clear();
    this.cursor = 0;
    this.ready = false;
    this.emit(ENTITY_NAMES);
  }
}

export const store = new Store();

export function useAll<E extends EntityName>(entity: E): EntityMap[E][] {
  return useSyncExternalStore(store.subscribe, () => store.all(entity));
}

export function useSettings(): EntityMap["settings"] | undefined {
  const all = useAll("settings");
  return all.find((s) => s.id === "main");
}
