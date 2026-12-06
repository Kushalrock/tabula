// Every source (SMS and app notifications) lands here: store the raw message once,
// read it with the rules, and put a detection in To confirm unless the same payment is already known.

import { newId } from "@tabula/shared";
import { client as sql } from "../db.ts";
import { serverWrite } from "../sync.ts";
import { readMessage, type ReadContext } from "./read.ts";
import { parseMessage } from "./rules.ts";

export interface IncomingMessage {
  source: "email" | "sms" | "notification";
  sourceAccount: string;
  externalId: string;
  sender: string;
  subject: string;
  body: string;
  receivedAt: Date;
}

/** Stores a message (ignored if already stored) and detects a payment in it. Returns the outcome. */
export async function ingest(userId: string, m: IncomingMessage): Promise<"duplicate-message" | "ignored" | "known-payment" | "detected"> {
  const rows = await sql`
    INSERT INTO raw_messages (id, user_id, source, source_account, external_id, sender, subject, body, received_at)
    VALUES (${newId()}, ${userId}, ${m.source}, ${m.sourceAccount}, ${m.externalId}, ${m.sender}, ${m.subject.slice(0, 500)},
            ${m.body.slice(0, 20000)}, ${m.receivedAt})
    ON CONFLICT (user_id, source, source_account, external_id) DO NOTHING
    RETURNING id`;
  if (!rows.length) return "duplicate-message";
  return detect(userId, rows[0].id as string);
}

/**
 * (Re)reads one stored message. Safe to run again after a rule changes. One detection at a time per
 * user (several inboxes fetch at once), so twin checks always see each other's results.
 */
export async function detect(userId: string, rawId: string): Promise<"ignored" | "known-payment" | "detected"> {
  return sql.begin(async (tx) => {
    await tx`SELECT pg_advisory_xact_lock(hashtext(${`detect:${userId}`}))`;
    return detectLocked(userId, rawId);
  });
}

async function detectLocked(userId: string, rawId: string): Promise<"ignored" | "known-payment" | "detected"> {
  const [raw] = await sql`SELECT * FROM raw_messages WHERE id = ${rawId} AND user_id = ${userId}`;
  // Cheap first read: most messages are not payments, so only load records for the ones that are.
  const parsed = parseMessage(raw.source, raw.sender, `${raw.subject}\n${raw.body}`);
  if (!parsed) {
    await sql`UPDATE raw_messages SET status = 'ignored', rule_id = NULL WHERE id = ${rawId}`;
    return "ignored";
  }
  const [accounts, detections, merchantRules, people, entries] = await Promise.all([
    sql`SELECT id, last4, kind FROM account WHERE user_id = ${userId} AND deleted = FALSE AND archived = FALSE`,
    sql`SELECT * FROM detection WHERE user_id = ${userId} AND deleted = FALSE AND amount = ${parsed.amount} AND currency = ${parsed.currency}
          AND source_ref <> ${rawId}`,
    sql`SELECT pattern, name, category_id FROM merchant_rule WHERE user_id = ${userId} AND deleted = FALSE`,
    sql`SELECT name, upi_id FROM person WHERE user_id = ${userId} AND deleted = FALSE AND archived = FALSE`,
    sql`SELECT id, date, account_id, amount, currency FROM entry WHERE user_id = ${userId} AND deleted = FALSE AND amount = ${parsed.amount}
          AND currency = ${parsed.currency}`,
  ]);
  // bigint columns come back as strings.
  const num = (rows: Record<string, unknown>[]) => rows.map((r) => ({ ...r, amount: Number(r.amount) }));
  const out = readMessage(
    { id: rawId, source: raw.source, source_account: raw.source_account, sender: raw.sender, subject: raw.subject, body: raw.body, received_at: raw.received_at },
    { accounts, detections: num(detections), merchantRules, people, entries: num(entries) } as unknown as ReadContext,
  );
  if (out.outcome === "ignored") {
    await sql`UPDATE raw_messages SET status = 'ignored', rule_id = NULL WHERE id = ${rawId}`;
    return "ignored";
  }
  if (out.writes.length) await serverWrite(userId, out.writes);
  await sql`UPDATE raw_messages SET status = 'detected', rule_id = ${out.rule} WHERE id = ${rawId}`;
  return out.outcome;
}
