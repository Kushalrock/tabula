// Friends on the same server see what you share. When a split entry or IOU involves a person whose
// email belongs to a Tabula user, a mirror IOU is written into that user's books (id "m_<source id>",
// never mirrored back). Their balance with you then matches yours. Personal books are never shared.
// When the friend already holds the bill itself (received by link or tap as entry "m_<entry id>",
// shared/src/syncpayload.ts), the bill is updated in place instead, so it stays one record.

import type { Entry, Event, Iou, Person, Share } from "@tabula/schema";
import { applySync, billItem, syncId, syncPayload } from "@tabula/shared";
import { client as sql } from "./db.ts";
import { getRecord, loadEntity } from "./records.ts";
import { serverWrite, type Change } from "./sync.ts";

const INVERT: Record<Iou["kind"], Iou["kind"]> = {
  lent: "borrowed",
  borrowed: "lent",
  settle_received: "settle_paid",
  settle_paid: "settle_received",
  forgave: "forgiven",
  forgiven: "forgave",
};

async function userByEmail(email: string | null | undefined): Promise<{ id: string; email: string } | null> {
  if (!email) return null;
  const [u] = await sql`SELECT id, email FROM users WHERE email = ${email.trim().toLowerCase()}`;
  return u ?? null;
}

/** The person record standing for `me` inside `friendId`'s books (created on first use). */
async function meInTheirBooks(friendId: string, me: { id: string; email: string }): Promise<string> {
  const people = await loadEntity(friendId, "person");
  const found = people.find((p) => p.email?.toLowerCase() === me.email);
  if (found) return found.id;
  const id = `u_${me.id}`;
  await serverWrite(friendId, [{ entity: "person", record: { id, name: me.email.split("@")[0]!, email: me.email, upi_id: null, archived: false } }]);
  return id;
}

/** Called after a push: mirror changed shares, entries and IOUs to friends who use this server. */
export async function mirrorChanges(userId: string, changes: Change[]): Promise<void> {
  const touched = new Set<string>();
  const ious: Iou[] = [];
  for (const c of changes) {
    if (c.record.id.startsWith("m_") || c.record.id.startsWith("u_")) continue;
    if (c.entity === "entry") touched.add(c.record.id);
    if (c.entity === "share") touched.add((c.record as unknown as Share).entry_id);
    if (c.entity === "iou") ious.push(c.record as unknown as Iou);
  }
  if (!touched.size && !ious.length) return;
  const [me] = await sql`SELECT id, email FROM users WHERE id = ${userId}`;
  if (!me) return;
  const people = new Map((await loadEntity(userId, "person")).map((p) => [p.id, p]));

  for (const entryId of touched) {
    const entry = await getRecord(userId, "entry", entryId);
    const shares = (await sql`SELECT * FROM share WHERE user_id = ${userId} AND entry_id = ${entryId}`) as Share[];
    await mirrorEntry(me, entry, shares, people);
  }
  for (const iou of ious) {
    const person = people.get(iou.person_id);
    const friend = await userByEmail(person?.email);
    if (!friend || friend.id === userId) continue;
    const meId = await meInTheirBooks(friend.id, me);
    await serverWrite(friend.id, [{
      entity: "iou",
      record: {
        id: `m_${iou.id}`, person_id: meId, kind: INVERT[iou.kind], amount: iou.amount, currency: iou.currency, date: iou.date,
        note: iou.note, account_id: null, event_id: null, deleted: Boolean(iou.deleted),
      },
    }]);
  }
}

async function mirrorEntry(me: { id: string; email: string }, entry: Entry | null, shares: Share[], people: Map<string, Person>) {
  const mine = shares.find((s) => !s.person_id && !s.deleted);
  for (const s of shares) {
    if (!s.person_id) continue;
    const friend = await userByEmail(people.get(s.person_id)?.email);
    if (!friend || friend.id === me.id) continue;
    if (entry) {
      const theirs = await getRecord(friend.id, "entry", syncId(entry.id));
      if (theirs && !theirs.deleted) {
        await mirrorAsBill(friend.id, me, entry, shares, people, theirs);
        continue;
      }
    }
    const meId = await meInTheirBooks(friend.id, me);
    // Their position on this entry: paid − owed. Negative → they owe me (a "borrowed" for them).
    const net = s.paid - s.owed;
    const gone = !entry || Boolean(entry.deleted) || Boolean(s.deleted) || net === 0 || !mine;
    await serverWrite(friend.id, [{
      entity: "iou",
      record: {
        id: `m_${s.id}`,
        person_id: meId,
        kind: net < 0 ? "borrowed" : "lent",
        amount: Math.abs(net),
        currency: entry?.currency ?? "INR",
        date: entry?.date ?? "1970-01-01",
        note: `${entry?.merchant ?? entry?.note ?? "Shared entry"} · shared by ${me.email.split("@")[0]}`,
        account_id: null,
        event_id: null,
        deleted: gone,
      },
    }]);
  }
}


/** Updates a bill the friend received by link or tap (entry m_<id>) through the same rules as the phone. */
async function mirrorAsBill(friendId: string, me: { id: string; email: string }, entry: Entry, shares: Share[], people: Map<string, Person>, theirs: Entry) {
  const event = entry.event_id ? ((await getRecord(me.id, "event", entry.event_id)) as Event | null) : null;
  const name = me.email.split("@")[0]!;
  const item = billItem(entry, shares, [...people.values()], { name, email: me.email }, event?.name);
  const [settings] = await loadEntity(friendId, "settings");
  const theirShares = (await sql`SELECT * FROM share WHERE user_id = ${friendId} AND entry_id = ${theirs.id}`) as Share[];
  const ious = (await Promise.all(item.sh.map((s) => getRecord(friendId, "iou", syncId(s.i))))).filter((x): x is Iou => !!x);
  const [friend] = await sql`SELECT email FROM users WHERE id = ${friendId}`;
  let n = 0;
  const res = applySync(
    syncPayload("bill", { name, email: me.email }, [item]),
    {
      people: await loadEntity(friendId, "person"), entries: [theirs], shares: theirShares, ious, events: await loadEntity(friendId, "event"),
      baseCurrency: settings?.base_currency ?? entry.currency, accountId: theirs.account_id,
    },
    { me: { email: friend?.email }, newId: () => `u_${entry.id}_${++n}` },
  );
  const changes: { entity: "person" | "event" | "entry" | "share" | "iou"; record: Record<string, unknown> & { id: string } }[] = [...res.local, ...res.merge];
  // No longer on the bill (their share was taken out): the bill leaves their books.
  if (res.items[0]?.status === "skip") {
    changes.push({ entity: "entry", record: { ...(theirs as unknown as Record<string, unknown>), id: theirs.id, deleted: true } });
    for (const s of theirShares) changes.push({ entity: "share", record: { ...(s as unknown as Record<string, unknown>), id: s.id, deleted: true } });
  }
  if (changes.length) await serverWrite(friendId, changes);
}
