// Phases 1–5 server features against the dev Postgres, outside services mocked. Skipped without Postgres.

import { afterAll, beforeAll, describe, expect, test } from "bun:test";

process.env.SECRET_KEY ??= Buffer.from(new Uint8Array(32).fill(9)).toString("base64");

const { client, migrate } = await import("./db.ts");
const { createApp } = await import("./app.ts");
const { createUser, removeUser, createSession, changePassword } = await import("./users.ts");
const { setRatesFetch, fetchRates, fillPendingRates, postAutoLineup, detectAllSubscriptions, backup, migrateSubscriptionsToLineup } = await import("./jobs.ts");
const { setOpenRouterFetch } = await import("./assistant.ts");
const { formatHlc, newId } = await import("@tabula/shared");

const up = await client`SELECT 1`.then(() => true, () => false);
const d = up ? describe : describe.skip;
const app = createApp();
const sfx = newId().slice(-6).toLowerCase();
const json = (body: unknown, status = 200) => new Response(JSON.stringify(body), { status, headers: { "content-type": "application/json" } });

let clock = Date.now();
const hlc = () => formatHlc(++clock, 0, "test");

async function makeUser(email: string) {
  const { user } = await createUser(email);
  await changePassword(user.id, "a long test password");
  return { id: user.id, token: (await createSession(user.id, "t", "t")).token };
}

function caller(token: string) {
  return async (path: string, init: { method?: string; body?: unknown; form?: FormData } = {}) => {
    const res = await app.request(`/api${path}`, {
      method: init.method ?? (init.body || init.form ? "POST" : "GET"),
      headers: { authorization: `Bearer ${token}`, ...(init.body ? { "content-type": "application/json" } : {}) },
      body: init.form ?? (init.body ? JSON.stringify(init.body) : undefined),
    });
    const text = await res.text();
    let body: any = text;
    try {
      body = JSON.parse(text);
    } catch {}
    return { status: res.status, body };
  };
}

const rec = (entity: string, record: Record<string, unknown>) => ({ entity, record: { updated_at: hlc(), deleted: false, ...record } });

d("phases", () => {
  const emailA = `pa-${sfx}@test.local`;
  const emailB = `pb-${sfx}@test.local`;
  let A: { id: string; token: string };
  let B: { id: string; token: string };
  let callA: ReturnType<typeof caller>;
  let callB: ReturnType<typeof caller>;

  beforeAll(async () => {
    await migrate();
    A = await makeUser(emailA);
    B = await makeUser(emailB);
    callA = caller(A.token);
    callB = caller(B.token);
    const pulled = await callA("/sync/pull?cursor=0");
    const push = await callA("/sync/push", {
      body: {
        changes: [
          rec("settings", { id: "main", base_currency: "INR", grouping: "indian", fy_start_month: 4, default_account_id: null, onboarded: true }),
          rec("account", { id: "hdfc", name: "HDFC", nickname: "hdfc", kind: "bank", currency: "INR", opening_balance: 10000000, last4: "1234", archived: false, sort: 0 }),
          rec("account", { id: "sbi", name: "SBI", nickname: "sbi", kind: "bank", currency: "INR", opening_balance: 0, last4: "5678", archived: false, sort: 1 }),
          rec("account", { id: "card", name: "HDFC card", kind: "credit_card", currency: "INR", opening_balance: 0, last4: "4417", archived: false, sort: 2, credit_limit: 20000000, bill_day: 20, due_day: 8 }),
          rec("planned", { id: "rent", name: "Rent", direction: "expense", amount: 2800000, currency: "INR", date: "2026-12-28", repeat: "monthly", active: true }),
          rec("source", { id: "sal", name: "Salary", direction: "income", expected: 28500000, day: 31, grace_days: 3, recurring: true, keywords: ["salary"], archived: false }),
          rec("merchant_rule", { id: "mr1", pattern: "swiggy", name: "Swiggy", category_id: null }),
        ],
      },
    });
    expect(push.status).toBe(200);
  });

  afterAll(async () => {
    await removeUser(emailA);
    await removeUser(emailB);
  });

  test("home report: free to spend counts salary still coming and rent in full", async () => {
    const r = await callA("/reports/home?today=2026-12-03");
    expect(r.status).toBe(200);
    expect(r.body.free).toMatchObject({ inAccounts: 10000000, comingTotal: 28500000, plannedTotal: 2800000, free: 35700000, daysLeft: 29 });
    expect(r.body.report.in).toBe(0);
    const cu = await callA("/reports/coming-up?today=2026-12-03");
    expect(cu.body.lowest).toEqual({ date: "2026-12-28", balance: 7200000 });
  });

  test("SMS intake: merchant rule applies; both sides of an own-account transfer become one transfer", async () => {
    const t = Date.parse("2026-12-02T10:00:00Z");
    const r = await callA("/inbound/messages", {
      body: {
        messages: [
          { source: "sms", source_account: "phone", external_id: "s1", sender: "VM-HDFCBK", body: "Rs.450.00 debited from a/c **1234 to VPA swiggy@icici SWIGGY LTD on 02-12-26", received_at: t },
          { source: "sms", source_account: "phone", external_id: "s2", sender: "VM-HDFCBK", body: "Rs.25,000.00 debited from a/c **1234 on 02-12-26 NEFT to own a/c", received_at: t },
          { source: "sms", source_account: "phone", external_id: "s3", sender: "SBIINB", body: "Your A/c X5678 credited by Rs.25,000.00 on 02Dec26 transfer from ARJUN Ref No 1", received_at: t + 60000 },
          { source: "sms", source_account: "phone", external_id: "s1", sender: "VM-HDFCBK", body: "dup", received_at: t },
        ],
      },
    });
    expect(r.body).toEqual({ detected: 2, ignored: 0, known: 1, duplicate: 1 });
    const pull = await callA("/sync/pull?cursor=0");
    const dets = pull.body.changes.filter((c: any) => c.entity === "detection").map((c: any) => c.record);
    const swiggy = dets.find((x: any) => x.amount === 45000);
    expect(swiggy.merchant).toBe("Swiggy");
    const transfer = dets.find((x: any) => x.amount === 2500000);
    expect(transfer).toMatchObject({ suggested_kind: "transfer", account_id: "hdfc", to_account_id: "sbi" });
  });

  test("a split with a friend on this server shows up in their Friends as an IOU, and settles both ways", async () => {
    await callA("/sync/push", {
      body: {
        changes: [
          rec("person", { id: "pB", name: "Bee", email: emailB, upi_id: "bee@upi", archived: false }),
          rec("entry", { id: "din", kind: "expense", amount: 240000, currency: "INR", base_amount: 240000, rate: "1", account_id: "hdfc", note: "dinner", date: "2026-12-01", tags: [], source: "web" }),
          rec("share", { id: "sh1", entry_id: "din", person_id: null, owed: 120000, paid: 240000 }),
          rec("share", { id: "sh2", entry_id: "din", person_id: "pB", owed: 120000, paid: 0 }),
        ],
      },
    });
    const friendsA = await callA("/reports/friends");
    expect(friendsA.body.balances).toEqual({ pB: 120000 });
    const friendsB = await callB("/reports/friends");
    const [meInB] = Object.keys(friendsB.body.balances);
    expect(friendsB.body.balances[meInB!]).toBe(-120000);

    // B settles up; A sees it as received.
    await callB("/sync/push", { body: { changes: [rec("iou", { id: "set1", person_id: meInB, kind: "settle_paid", amount: 120000, currency: "INR", date: "2026-12-03", note: "UPI" })] } });
    expect((await callB("/reports/friends")).body.balances).toEqual({});
    const a2 = await callA("/reports/friends");
    expect(a2.body.balances).toEqual({});
  });

  test("daily rates fill entries saved while the rate was pending", async () => {
    setRatesFetch((async () => json({ amount: 1, base: "INR", rates: { USD: 0.012, EUR: 0.011 } })) as unknown as typeof fetch);
    expect(await fetchRates("2026-12-03")).toBeGreaterThan(0);
    await callA("/sync/push", {
      body: { changes: [rec("entry", { id: "usd", kind: "expense", amount: 4000, currency: "USD", base_amount: 0, rate: "0", account_id: "card", note: "dinner", date: "2026-12-03", tags: [], source: "web" })] },
    });
    await fillPendingRates();
    const pull = await callA("/sync/pull?cursor=0");
    const e = pull.body.changes.find((c: any) => c.entity === "entry" && c.record.id === "usd").record;
    expect(e.rate).not.toBe("0");
    expect(e.base_amount).toBe(333333);
  });

  test("auto Lineup items record themselves; repeat charges are detected", async () => {
    await callA("/sync/push", {
      body: {
        changes: [
          rec("lineup_item", { id: "nf", name: "Netflix", kind: "auto", ends_on: "2026-11-22", started_on: "2026-10-22", usual_amount: 19900, usual_days: 30, currency: "INR", options: null, match: "netflix", account_id: "hdfc", category_id: null, remind_days: 3, set_aside: 0, active: true, note: null }),
          ...["2026-09-05", "2026-10-05", "2026-11-05"].map((date, i) =>
            rec("entry", { id: `sp${i}`, kind: "expense", amount: 11900, currency: "INR", base_amount: 11900, rate: "1", account_id: "card", note: "", merchant: "Spotify", date, tags: [], source: "web" })),
        ],
      },
    });
    expect(await postAutoLineup("2026-12-23")).toBe(2);
    expect(await postAutoLineup("2026-12-23")).toBe(0);
    await detectAllSubscriptions();
    const pull = await callA("/sync/pull?cursor=0");
    const autos = pull.body.changes.filter((c: any) => c.entity === "entry" && c.record.source === "auto").map((c: any) => c.record);
    expect(autos.map((e: any) => [e.date, e.for_kind, e.for_id])).toEqual([["2026-11-22", "lineup", "nf"], ["2026-12-22", "lineup", "nf"]]);
    const items = pull.body.changes.filter((c: any) => c.entity === "lineup_item").map((c: any) => c.record);
    const nf = items.filter((i: any) => i.id === "nf").at(-1);
    expect(nf).toMatchObject({ started_on: "2026-12-22", ends_on: "2027-01-21" });
    const spotify = items.find((i: any) => i.match === "spotify");
    expect(spotify).toMatchObject({ kind: "auto", usual_days: 30, ends_on: "2026-12-05", active: true });
  });

  test("old subscriptions move into Lineup once", async () => {
    await callA("/sync/push", { body: { changes: [rec("subscription", { id: "oldsub", name: "Netflix", amount: 19900, currency: "INR", period: "monthly", next_date: "2026-12-22", previous_amount: null, status: "active", match: "netflix", last_charged: "2026-11-22" })] } });
    await migrateSubscriptionsToLineup();
    await migrateSubscriptionsToLineup();
    const pull = await callA("/sync/pull?cursor=0");
    const item = pull.body.changes.find((c: any) => c.entity === "lineup_item" && c.record.id === "ln_oldsub")?.record;
    expect(item).toMatchObject({ name: "Netflix", kind: "auto", ends_on: "2026-12-22", started_on: "2026-11-22", usual_amount: 19900, usual_days: 30, active: true });
    expect(pull.body.changes.find((c: any) => c.entity === "subscription" && c.record.id === "oldsub").record.deleted).toBe(true);
  });

  test("card report", async () => {
    const r = await callA("/reports/card?id=card&today=2026-12-03");
    expect(r.status).toBe(200);
    expect(r.body.emis).toEqual([]);
    expect(r.body.lastStatement).toBeDefined();
  });

  test("assistant: off by default, needs a key, then answers with totals in context", async () => {
    expect((await callA("/assistant/chat", { body: { messages: [{ role: "user", content: "hi" }] } })).status).toBe(400);
    await callA("/sync/push", { body: { changes: [rec("settings", { id: "main", base_currency: "INR", grouping: "indian", fy_start_month: 4, default_account_id: null, onboarded: true, assistant_on: true })] } });
    expect((await callA("/assistant/chat", { body: { messages: [{ role: "user", content: "hi" }] } })).body.error).toContain("key");
    expect((await callA("/assistant/key", { method: "PUT", body: { key: "sk-or-test" } })).body.has_key).toBe(true);
    let sent: any = null;
    setOpenRouterFetch((async (_u: string, init: RequestInit) => {
      sent = { auth: (init.headers as Record<string, string>).authorization, body: JSON.parse(String(init.body)) };
      return json({ choices: [{ message: { content: "You kept a fair bit." } }] });
    }) as unknown as typeof fetch);
    const r = await callA("/assistant/chat", { body: { messages: [{ role: "user", content: "How is my month?" }] } });
    expect(r.body.reply).toBe("You kept a fair bit.");
    expect(sent.auth).toBe("Bearer sk-or-test");
    expect(sent.body.messages[0].content).toContain("Free to spend");
    expect(sent.body.messages[0].content).not.toContain("Spotify"); // totals only by default
  });


  test("export: JSON has everything, CSV is spreadsheet-safe", async () => {
    const j = await callA("/export?format=json");
    expect(j.body.records.entry.length).toBeGreaterThan(3);
    expect(JSON.stringify(j.body)).not.toContain("password");
    await callA("/sync/push", { body: { changes: [rec("entry", { id: "evil", kind: "expense", amount: 100, currency: "INR", base_amount: 100, rate: "1", account_id: "hdfc", note: "=HYPERLINK(1)", date: "2026-12-02", tags: [], source: "web" })] } });
    const c = await callA("/export?format=csv");
    expect(c.body).toContain("'=HYPERLINK(1)");
  });

  test("files: upload, read back, only the owner", async () => {
    const form = new FormData();
    form.set("file", new File([new Uint8Array([0xff, 0xd8, 0xff])], "bill.jpg", { type: "image/jpeg" }));
    const up = await callA("/files", { form });
    expect(up.status).toBe(200);
    expect((await callA(`/files/${up.body.id}`)).status).toBe(200);
    expect((await callB(`/files/${up.body.id}`)).status).toBe(404);
    await callA(`/files/${up.body.id}`, { method: "DELETE" });
  });

  test("backup writes a JSON file without password hashes", async () => {
    const dir = `${process.env.TEMP ?? "/tmp"}/tabula-backup-test-${sfx}`;
    const file = await backup(dir, 2);
    const text = await Bun.file(file!).text();
    expect(text).toContain(emailA);
    expect(text).not.toContain("password_hash");
  });
});
