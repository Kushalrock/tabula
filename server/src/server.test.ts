// Integration tests against the dev Postgres (bun run db:up). Skipped when it is not running.

import { afterAll, beforeAll, describe, expect, test } from "bun:test";
import { formatHlc, newId } from "@tabula/shared";
import { client, migrate } from "./db.ts";
import { createApp } from "./app.ts";
import { createUser, removeUser } from "./users.ts";

const up = await client`SELECT 1`.then(() => true, () => false);
const d = up ? describe : describe.skip;

const app = createApp();
const suffix = newId().slice(-6).toLowerCase();
const names = [`t-a-${suffix}@test.local`, `t-b-${suffix}@test.local`];

async function call(path: string, init: { method?: string; body?: unknown; token?: string } = {}) {
  const res = await app.request(`/api${path}`, {
    method: init.method ?? (init.body ? "POST" : "GET"),
    headers: { "content-type": "application/json", ...(init.token ? { authorization: `Bearer ${init.token}` } : {}) },
    body: init.body ? JSON.stringify(init.body) : undefined,
  });
  return { status: res.status, body: (await res.json()) as any };
}

async function signedIn(name: string, starting: string): Promise<string> {
  const s = await call("/auth/sign-in", { body: { email: name, password: starting } });
  expect(s.status).toBe(200);
  const pw = await call("/auth/password", { token: s.body.token, body: { current_password: starting, new_password: "a long new password" } });
  expect(pw.status).toBe(200);
  return s.body.token;
}

const hlc = (ms: number) => formatHlc(ms, 0, "test");

function entry(id: string, note: string, ms: number, accountId: string, _bookId?: string) {
  return {
    entity: "entry",
    record: {
      id, updated_at: hlc(ms), deleted: false, kind: "expense", amount: 560000, currency: "INR", base_amount: 560000,
      rate: "1", account_id: accountId, to_account_id: null, category_id: null, note, merchant: null,
      date: "2026-12-03", tags: [], source: "web",
    },
  };
}

d("server", () => {
  const tokens: string[] = [];
  let starting = "";

  beforeAll(async () => {
    await migrate();
    const a = await createUser(names[0]!);
    const b = await createUser(names[1]!);
    starting = a.password;
    tokens.push("", "");
    tokens[0] = await (async () => {
      const s = await call("/auth/sign-in", { body: { email: names[0], password: a.password } });
      return s.body.token as string;
    })();
    tokens[1] = await signedIn(names[1]!, b.password);
  });

  afterAll(async () => {
    for (const n of names) await removeUser(n);
  });

  test("starting password blocks sync until changed", async () => {
    const blocked = await call("/sync/pull", { token: tokens[0] });
    expect(blocked.status).toBe(403);
    expect(blocked.body.must_change_password).toBe(true);
    const short = await call("/auth/password", { token: tokens[0], body: { current_password: starting, new_password: "short" } });
    expect(short.status).toBe(400);
    const ok = await call("/auth/password", { token: tokens[0], body: { current_password: starting, new_password: "a long new password" } });
    expect(ok.status).toBe(200);
  });

  test("wrong password is refused", async () => {
    const r = await call("/auth/sign-in", { body: { email: names[0], password: "nope nope nope" } });
    expect(r.status).toBe(401);
  });

  test("new user is seeded with starter categories and no books", async () => {
    const r = await call("/sync/pull?cursor=0", { token: tokens[0] });
    expect(r.status).toBe(200);
    const books = r.body.changes.filter((c: any) => c.entity === "book");
    const cats = r.body.changes.filter((c: any) => c.entity === "category");
    expect(books).toHaveLength(0);
    expect(cats.length).toBeGreaterThan(10);
    expect(r.body.changes[0].record.user_id).toBeUndefined();
  });

  test("push, pull, newer clock wins, older is ignored, users are isolated", async () => {
    const start = (await call("/sync/pull?cursor=0", { token: tokens[0] })).body;
    const id = newId();
    const t0 = Date.now();
    expect((await call("/sync/push", { token: tokens[0], body: { changes: [entry(id, "shoes", t0, "acc", "bk")] } })).status).toBe(200);

    const after = await call(`/sync/pull?cursor=${start.cursor}`, { token: tokens[0] });
    expect(after.body.changes).toHaveLength(1);
    expect(after.body.changes[0].record.note).toBe("shoes");
    expect(after.body.changes[0].record.amount).toBe(560000);
    // Every field comes back exactly as pushed.
    expect(after.body.changes[0].record).toMatchObject(entry(id, "shoes", t0, "acc", "bk").record);

    await call("/sync/push", { token: tokens[0], body: { changes: [entry(id, "older edit", t0 - 1000, "acc", "bk")] } });
    await call("/sync/push", { token: tokens[0], body: { changes: [entry(id, "newer edit", t0 + 1000, "acc", "bk")] } });
    const latest = await call(`/sync/pull?cursor=${after.body.cursor}`, { token: tokens[0] });
    expect(latest.body.changes.map((c: any) => c.record.note)).toEqual(["newer edit"]);

    // Same id from another user is a separate record.
    await call("/sync/push", { token: tokens[1], body: { changes: [entry(id, "b's entry", t0, "acc", "bk")] } });
    const b = await call("/sync/pull?cursor=0", { token: tokens[1] });
    const bEntries = b.body.changes.filter((c: any) => c.entity === "entry");
    expect(bEntries.map((c: any) => c.record.note)).toEqual(["b's entry"]);
    const a = await call("/sync/pull?cursor=0", { token: tokens[0] });
    expect(a.body.changes.filter((c: any) => c.entity === "entry").map((c: any) => c.record.note)).toEqual(["newer edit"]);
  });

  test("a bill received by link/tap (m_<id>) is updated in place by the friend mirror, never duplicated as an IOU", async () => {
    const t0 = Date.now() + 5000;
    const friend = newId(), bill = newId(), sMe = newId(), sB = newId();
    const rec = (entity: string, record: Record<string, unknown>, ms: number) => ({ entity, record: { deleted: false, ...record, updated_at: hlc(ms) } });
    const person = rec("person", { id: friend, name: "B", email: names[1], upi_id: null, archived: false }, t0);
    const shares = (owed: number, ms: number) => [
      rec("share", { id: sMe, entry_id: bill, person_id: null, owed, paid: owed * 2 }, ms),
      rec("share", { id: sB, entry_id: bill, person_id: friend, owed, paid: 0 }, ms),
    ];
    await call("/sync/push", { token: tokens[0], body: { changes: [person, { ...entry(bill, "Goa dinner", t0, "acc"), }, ...shares(280000, t0)] } });
    const pullB = async () => (await call("/sync/pull?cursor=0", { token: tokens[1] })).body.changes as any[];
    expect((await pullB()).find((c) => c.entity === "iou" && c.record.id === `m_${sB}`)?.record.deleted).toBe(false);

    // B's phone receives the same bill by tap: entry m_<bill>, shares m_<share>, the mirror IOU retired.
    const b0 = t0 + 10;
    await call("/sync/push", { token: tokens[1], body: { changes: [
      { entity: "entry", record: { ...entry(`m_${bill}`, "Goa dinner", b0, "cash").record, paid_by: null } },
      rec("share", { id: `m_${sMe}`, entry_id: `m_${bill}`, person_id: "u_a", owed: 280000, paid: 560000 }, b0),
      rec("share", { id: `m_${sB}`, entry_id: `m_${bill}`, person_id: null, owed: 280000, paid: 0 }, b0),
      rec("iou", { id: `m_${sB}`, person_id: "u_a", kind: "borrowed", amount: 280000, currency: "INR", date: "2026-12-03", note: "", account_id: null, event_id: null, deleted: true }, b0),
    ] } });

    // A edits the bill: B's copy changes in place; the IOU stays retired.
    const edited = { ...entry(bill, "Goa dinner", t0 + 20, "acc"), record: { ...entry(bill, "Goa dinner", t0 + 20, "acc").record, amount: 600000, base_amount: 600000 } };
    await call("/sync/push", { token: tokens[0], body: { changes: [edited, ...shares(300000, t0 + 20)] } });
    const after = await pullB();
    const theirBill = after.filter((c) => c.entity === "entry" && c.record.id === `m_${bill}`).at(-1)!.record;
    expect(theirBill.amount).toBe(600000);
    expect(theirBill.account_id).toBe("cash");
    const mine = after.filter((c) => c.entity === "share" && c.record.id === `m_${sB}`).at(-1)!.record;
    expect(mine).toMatchObject({ person_id: null, owed: 300000, paid: 0, deleted: false });
    expect(after.filter((c) => c.entity === "iou" && c.record.id === `m_${sB}`).at(-1)!.record.deleted).toBe(true);
  });

  test("invalid records are refused", async () => {
    const bad = entry(newId(), "x", Date.now(), "acc", "bk");
    (bad.record as any).amount = 12.5;
    const r = await call("/sync/push", { token: tokens[0], body: { changes: [bad] } });
    expect(r.status).toBe(400);
    expect(r.body.error).toContain("amount");
  });

  test("import writes every record in batches, newer wins, importing twice never duplicates; export/json returns them", async () => {
    const t0 = Date.now();
    const ids = Array.from({ length: 520 }, () => newId());
    const file = (records: ReturnType<typeof entry>["record"][]) => ({ app: "tabula", v: 1, exported_at: new Date().toISOString(), entities: { entry: records, nonsense: [{ id: "x" }] } });
    const records = ids.map((id, i) => ({ ...entry(id, `imported ${i}`, t0, "acc").record, deleted: i === 0 }));
    const first = await call("/import", { token: tokens[1], body: file(records) });
    expect(first.status).toBe(200);
    expect(first.body).toEqual({ received: 520, skipped: 1 });
    expect((await call("/import", { token: tokens[1], body: file(records) })).status).toBe(200);

    // An older copy is ignored, a newer one replaces.
    await call("/import", { token: tokens[1], body: file([entry(ids[1]!, "older", t0 - 1000, "acc").record, entry(ids[2]!, "newer", t0 + 1000, "acc").record]) });

    const exp = await call("/export/json", { token: tokens[1] });
    expect(exp.status).toBe(200);
    expect(exp.body.app).toBe("tabula");
    expect(exp.body.v).toBe(1);
    const mine = (exp.body.entities.entry as any[]).filter((r) => ids.includes(r.id));
    expect(mine).toHaveLength(520);
    const byId = new Map(mine.map((r) => [r.id, r]));
    expect(byId.get(ids[0]!).deleted).toBe(true); // deletions travel
    expect(byId.get(ids[1]!).note).toBe("imported 1");
    expect(byId.get(ids[2]!).note).toBe("newer");
    expect(exp.body.entities.category.length).toBeGreaterThan(10);
    expect(exp.body.entities.entry[0].user_id).toBeUndefined();

    // The export imports back cleanly (round trip), and the other user sees none of it.
    expect((await call("/import", { token: tokens[1], body: exp.body })).status).toBe(200);
    const other = await call("/export/json", { token: tokens[0] });
    expect((other.body.entities.entry as any[]).some((r) => ids.includes(r.id))).toBe(false);
  }, 30000);

  test("import onto a seeded account maps same-name categories to the account's own ids", async () => {
    const before = await call("/export/json", { token: tokens[1] });
    const food = (before.body.entities.category as any[]).find((c) => c.name === "Food" && c.direction === "expense" && !c.deleted);
    expect(food).toBeTruthy();
    const t0 = Date.now();
    const cat = (id: string, name: string, direction: string) => ({ id, updated_at: hlc(t0), deleted: false, name, direction, keywords: [], archived: false, sort: 0 });
    const phoneFood = newId(), phoneSalary = newId(), phonePets = newId(), e1 = newId(), e2 = newId();
    const file = {
      app: "tabula", v: 1,
      entities: {
        category: [cat(phoneFood, "Food", "expense"), cat(phoneSalary, "salary", "income"), cat(phonePets, "Pets", "expense")],
        entry: [{ ...entry(e1, "lunch", t0, "acc").record, category_id: phoneFood }, { ...entry(e2, "kibble", t0, "acc").record, category_id: phonePets }],
      },
    };
    const r = await call("/import", { token: tokens[1], body: file });
    expect(r.status).toBe(200);
    expect(r.body).toEqual({ received: 3, skipped: 2 }); // Food and salary already exist on the server
    const after = await call("/export/json", { token: tokens[1] });
    const live = (after.body.entities.category as any[]).filter((c) => !c.deleted);
    const names = live.map((c) => `${c.direction}|${c.name.toLowerCase()}`);
    expect(new Set(names).size).toBe(names.length);
    expect(live.some((c) => c.id === phonePets)).toBe(true);
    const entries = new Map((after.body.entities.entry as any[]).map((e) => [e.id, e]));
    expect(entries.get(e1).category_id).toBe(food.id);
    expect(entries.get(e2).category_id).toBe(phonePets);
  }, 30000);

  test("import refuses locked, foreign or invalid files and writes nothing", async () => {
    const id = newId();
    const good = entry(id, "never written", Date.now(), "acc").record;
    const bad = { ...entry(newId(), "bad", Date.now(), "acc").record, amount: 1.5 };
    const locked = await call("/import", { token: tokens[1], body: { app: "tabula", v: 1, encrypted: { cipher: "AES-256-GCM" }, data: "xx" } });
    expect(locked.status).toBe(400);
    expect((await call("/import", { token: tokens[1], body: { app: "other", v: 1, entities: {} } })).status).toBe(400);
    expect((await call("/import", { token: tokens[1], body: { app: "tabula", v: 99, entities: {} } })).status).toBe(400);
    const invalid = await call("/import", { token: tokens[1], body: { app: "tabula", v: 1, entities: { entry: [good, bad] } } });
    expect(invalid.status).toBe(400);
    expect(invalid.body.error).toContain("amount");
    const exp = await call("/export/json", { token: tokens[1] });
    expect((exp.body.entities.entry as any[]).some((r) => r.id === id)).toBe(false);
    expect((await call("/import", { body: { app: "tabula", v: 1, entities: {} } })).status).toBe(401);
  }, 30000);
});
