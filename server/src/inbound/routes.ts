// The phone uploads raw transaction-like SMS and notifications; parsing happens here so a fixed rule
// fixes old messages too.

import { Hono } from "hono";
import type { Env } from "../app.ts";
import { client as sql } from "../db.ts";
import { detect, ingest } from "./process.ts";
import { reloadRules } from "./rules.ts";

const MAX = 500;

export function inboundRoutes() {
  const r = new Hono<Env>();

  r.post("/inbound/messages", async (c) => {
    const body = await c.req.json().catch(() => null);
    const list = (body as { messages?: unknown })?.messages;
    if (!Array.isArray(list) || list.length > MAX) return c.json({ error: `Send up to ${MAX} messages as { messages: [...] }` }, 400);
    const counts = { detected: 0, ignored: 0, known: 0, duplicate: 0 };
    for (const m of list) {
      const source = m?.source === "notification" ? "notification" : m?.source === "sms" ? "sms" : null;
      if (!source || typeof m.body !== "string" || typeof m.external_id !== "string" || !Number.isFinite(m.received_at)) continue;
      const out = await ingest(c.get("user").id, {
        source,
        sourceAccount: String(m.source_account ?? "phone").slice(0, 120),
        externalId: m.external_id.slice(0, 200),
        sender: String(m.sender ?? "").slice(0, 200),
        subject: String(m.title ?? "").slice(0, 300),
        body: m.body.slice(0, 5000),
        receivedAt: new Date(m.received_at),
      });
      if (out === "detected") counts.detected++;
      else if (out === "ignored") counts.ignored++;
      else if (out === "known-payment") counts.known++;
      else counts.duplicate++;
    }
    return c.json(counts);
  });

  /** Re-reads stored messages after rules change. */
  r.post("/inbound/reprocess", async (c) => {
    reloadRules();
    const rows = await sql`SELECT id FROM raw_messages WHERE user_id = ${c.get("user").id} AND status <> 'detected' ORDER BY received_at`;
    let detected = 0;
    for (const row of rows) if ((await detect(c.get("user").id, row.id)) === "detected") detected++;
    return c.json({ checked: rows.length, detected });
  });

  return r;
}
