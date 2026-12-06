// Link to sync and tap to sync (docs/PRIVATE-MODE.md section 3). A bill, a trip's bills or a settlement
// travels as a small payload: compact JSON → raw deflate → base64url, carried in a link
// (https://<host>/s#<payload>), a QR code or NFC. The receiver records it from its own side:
// names map to its own friends, the sender becomes a friend, "me" is the receiver's participant.
//
// Ids: a received record's id is the sender's id with "m_" added (or taken off, when an update comes back
// to the phone that made it), the same scheme as the server's friend mirror (server/src/mirror.ts). So a
// bill arriving by tap, by link and by server mirror is one record. Latest wins by `updated_at` (HLC).
//
// Dart copy: app/lib/shared/syncpayload.dart. Pinned by spec/cases/syncpayload.json.

import type { Entry, Event, Iou, Person, Share } from "@tabula/schema";

export const SYNC_TAG = "tabula-sync";
export type SyncKind = "bill" | "trip" | "settle" | "delete";
type IouKind = Iou["kind"];

/** A participant: name, and email when known. */
export interface SyncParty {
  n: string;
  e?: string;
}

/** One person's part of a bill. `f: 1` marks the sender. */
export interface SyncShare extends SyncParty {
  /** Sender's share id. */
  i: string;
  /** Owed. */
  o: number;
  /** Paid. */
  p: number;
  f?: 1;
}

interface SyncItemBase {
  id: string;
  /** updated_at (HLC). */
  u: string;
  /** Date YYYY-MM-DD. */
  d: string;
  /** Note. */
  n: string;
  /** Amount, minor units. */
  a: number;
  /** Currency. */
  c: string;
  /** Trip name. */
  tr?: string;
  /** Deleted. */
  x?: 1;
}

/** A split bill. */
export interface SyncBill extends SyncItemBase {
  k?: "b";
  /** Who paid (the biggest payer). */
  py?: SyncParty;
  sh: SyncShare[];
}

/** An IOU between the sender and `w` (lent, borrowed, settle_*, forgave, forgiven), from the sender's side. */
export interface SyncIou extends SyncItemBase {
  k: "i";
  ik: IouKind;
  w: SyncParty;
}

export type SyncItem = SyncBill | SyncIou;

export interface SyncPayload {
  t: typeof SYNC_TAG;
  v: 1;
  kind: SyncKind;
  from: { name: string; upi?: string; email?: string };
  items: SyncItem[];
}

// ---- Ids ---------------------------------------------------------------------------------------

/** The other side's id for a record: "m_" added, or taken off when it already has it. */
export function syncId(id: string): string {
  return id.startsWith("m_") ? id.slice(2) : `m_${id}`;
}

// ---- Encoding ----------------------------------------------------------------------------------

const B64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";

export function toBase64Url(bytes: Uint8Array): string {
  let out = "";
  for (let i = 0; i < bytes.length; i += 3) {
    const b0 = bytes[i]!, b1 = bytes[i + 1], b2 = bytes[i + 2];
    out += B64[b0 >> 2]! + B64[((b0 & 3) << 4) | ((b1 ?? 0) >> 4)]!;
    if (b1 !== undefined) out += B64[((b1 & 15) << 2) | ((b2 ?? 0) >> 6)]!;
    if (b2 !== undefined) out += B64[b2 & 63]!;
  }
  return out;
}

export function fromBase64Url(s: string): Uint8Array | null {
  const clean = s.replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
  const out: number[] = [];
  let buf = 0, bits = 0;
  for (const ch of clean) {
    const v = B64.indexOf(ch);
    if (v < 0) return null;
    buf = (buf << 6) | v;
    bits += 6;
    if (bits >= 8) {
      bits -= 8;
      out.push((buf >> bits) & 255);
    }
  }
  return new Uint8Array(out);
}

async function pipe(bytes: Uint8Array, stream: CompressionStream | DecompressionStream): Promise<Uint8Array> {
  const out = new Blob([bytes as BlobPart]).stream().pipeThrough(stream);
  return new Uint8Array(await new Response(out).arrayBuffer());
}

/** Drops empty optional fields so the JSON stays small. */
function compact(p: SyncPayload): SyncPayload {
  return JSON.parse(JSON.stringify(p, (_k, v) => (v === null || v === undefined || v === "" ? undefined : v)));
}

/** Payload without compression (base64url of the JSON). Every decoder accepts it. */
export function encodeSyncPlain(p: SyncPayload): string {
  return toBase64Url(new TextEncoder().encode(JSON.stringify(compact(p))));
}

/** Compact JSON → raw deflate → base64url. */
export async function encodeSync(p: SyncPayload): Promise<string> {
  const json = new TextEncoder().encode(JSON.stringify(compact(p)));
  return toBase64Url(await pipe(json, new CompressionStream("deflate-raw")));
}

/** A payload when the JSON is one; null otherwise. */
export function parseSyncJson(text: string): SyncPayload | null {
  try {
    const p = JSON.parse(text) as SyncPayload;
    if (!p || p.t !== SYNC_TAG || p.v !== 1 || !Array.isArray(p.items) || !p.from || typeof p.from.name !== "string") return null;
    return p;
  } catch {
    return null;
  }
}

/** Reads an encoded payload (deflated or plain), or a whole link containing one. Null when it is not one. */
export async function decodeSync(encoded: string): Promise<SyncPayload | null> {
  const bytes = fromBase64Url(payloadFromLink(encoded) ?? encoded.trim());
  if (!bytes || !bytes.length) return null;
  if (bytes[0] === 0x7b) {
    const plain = parseSyncJson(new TextDecoder().decode(bytes));
    if (plain) return plain;
  }
  try {
    return parseSyncJson(new TextDecoder().decode(await pipe(bytes, new DecompressionStream("deflate-raw"))));
  } catch {
    return null;
  }
}

/** https://<host>/s#<payload>; with no host, tabula://s#<payload> (opens only in Tabula). */
export function syncLink(host: string, encoded: string): string {
  return host.trim() ? `${host.trim().replace(/\/+$/, "")}/s#${encoded}` : `tabula://s#${encoded}`;
}

/** The payload part of a sync link (https://…/s#…, tabula://s#…) inside any text, or null. */
export function payloadFromLink(text: string): string | null {
  const m = /(?:https?:\/\/[^\s/#]+\/s|tabula:\/\/s)\/?#([A-Za-z0-9_\-]+)/.exec(text);
  return m ? m[1]! : null;
}

// ---- Building (sender side) -----------------------------------------------------------------------

export interface SyncMe {
  name?: string | null;
  email?: string | null;
}

const party = (name: string, email?: string | null): SyncParty => (email ? { n: name, e: email } : { n: name });
const maxAt = (xs: string[]) => xs.reduce((a, b) => (b > a ? b : a), "");

/** One split entry as a payload item (from my side: my share is marked as the sender's). */
export function billItem(entry: Entry, shares: Share[], people: Person[], me: SyncMe, tripName?: string | null): SyncBill {
  const byId = new Map(people.map((p) => [p.id, p]));
  const live = shares.filter((s) => s.entry_id === entry.id && !s.deleted);
  const sh: SyncShare[] = live.map((s) => {
    const p = s.person_id ? byId.get(s.person_id) : undefined;
    const base = s.person_id ? party(p?.name ?? "Friend", p?.email) : party(me.name || "Me", me.email);
    return { i: s.id, ...base, o: s.owed, p: s.paid, ...(s.person_id ? {} : { f: 1 as const }) };
  });
  const payer = [...sh].sort((a, b) => b.p - a.p)[0];
  const item: SyncBill = {
    id: entry.id,
    u: maxAt([entry.updated_at, ...shares.filter((s) => s.entry_id === entry.id).map((s) => s.updated_at)]),
    d: entry.date,
    n: entry.merchant || entry.note || "Shared bill",
    a: entry.amount,
    c: entry.currency,
    sh,
  };
  if (payer && payer.p > 0) item.py = party(payer.n, payer.e);
  if (tripName) item.tr = tripName;
  if (entry.deleted) item.x = 1;
  return item;
}

/** One IOU (a settlement, a loan) with `person` as a payload item. */
export function iouItem(iou: Iou, person: Person, tripName?: string | null): SyncIou {
  const item: SyncIou = { k: "i", id: iou.id, u: iou.updated_at, d: iou.date, n: iou.note, a: iou.amount, c: iou.currency, ik: iou.kind, w: party(person.name, person.email) };
  if (tripName) item.tr = tripName;
  if (iou.deleted) item.x = 1;
  return item;
}

export function syncPayload(kind: SyncKind, from: { name: string; upi?: string | null; email?: string | null }, items: SyncItem[]): SyncPayload {
  const f: SyncPayload["from"] = { name: from.name };
  if (from.upi) f.upi = from.upi;
  if (from.email) f.email = from.email;
  return { t: SYNC_TAG, v: 1, kind, from: f, items };
}

// ---- Applying (receiver side) ---------------------------------------------------------------------

/** The receiver's records (deleted ones included, so newer-wins sees tombstones). */
export interface SyncBooks {
  people: Person[];
  entries: Entry[];
  shares: Share[];
  ious: Iou[];
  events: Event[];
  baseCurrency: string;
  /** Placeholder account for bills (only moves when I paid). */
  accountId: string | null;
}

export interface SyncApplyOptions {
  /** Who I am (my email when signed in, the name I gave). */
  me?: SyncMe;
  /** Which participant is me, when asked (a name from `needMe`). */
  meName?: string | null;
  newId: () => string;
}

export type SyncStatus = "new" | "update" | "older" | "same" | "skip";

export interface SyncItemResult {
  id: string;
  status: SyncStatus;
  note: string;
  amount: number;
  currency: string;
  /** From my side: positive = they owe me, negative = I owe. */
  net: number;
}

export interface SyncRecordChange {
  entity: "person" | "event" | "entry" | "share" | "iou";
  record: Record<string, unknown> & { id: string };
}

export interface SyncApplyResult {
  /** Write with a fresh local clock: new friends and trips, retired mirror IOUs. */
  local: SyncRecordChange[];
  /** Merge with the `updated_at` they carry (newer wins): entries, shares, IOUs. */
  merge: SyncRecordChange[];
  items: SyncItemResult[];
  /** Set when it is unclear which participant is me: the names to choose from. Nothing is applied then. */
  needMe?: string[];
}

const INVERT: Record<IouKind, IouKind> = {
  lent: "borrowed",
  borrowed: "lent",
  settle_received: "settle_paid",
  settle_paid: "settle_received",
  forgave: "forgiven",
  forgiven: "forgave",
};

const low = (s: string | null | undefined) => (s ?? "").trim().toLowerCase();
const sameParty = (a: SyncParty, name?: string | null, email?: string | null) =>
  (email && a.e && low(a.e) === low(email)) || (!!name && low(a.n) === low(name));

/** Which participant is me: by email, then name, then the only one left. Null = ask (see `needMe`). */
export function findMe(payload: SyncPayload, people: Person[], me: SyncMe = {}, meName?: string | null): SyncParty | null | "none" {
  const others: SyncParty[] = [];
  for (const it of payload.items) {
    if (it.k === "i") others.push(it.w);
    else for (const s of it.sh) if (!s.f) others.push(s);
  }
  const unique = new Map<string, SyncParty>();
  for (const o of others) if (!unique.has(low(o.n))) unique.set(low(o.n), o);
  const list = [...unique.values()];
  if (!list.length) return "none";
  if (meName) return list.find((o) => low(o.n) === low(meName)) ?? { n: meName };
  const byEmail = me.email ? list.find((o) => o.e && low(o.e) === low(me.email)) : undefined;
  if (byEmail) return byEmail;
  const byName = me.name ? list.find((o) => low(o.n) === low(me.name)) : undefined;
  if (byName) return byName;
  if (list.length === 1) return list[0]!;
  const strangers = list.filter((o) => !people.some((p) => !p.deleted && ((o.e && low(p.email) === low(o.e)) || low(p.name) === low(o.n))));
  return strangers.length === 1 ? strangers[0]! : null;
}

/** Everyone who is not the sender, for "Which one is you?". */
function candidates(payload: SyncPayload): string[] {
  const names = new Set<string>();
  for (const it of payload.items) {
    if (it.k === "i") names.add(it.w.n);
    else for (const s of it.sh) if (!s.f) names.add(s.n);
  }
  return [...names];
}

/** What receiving `payload` changes in `books`. Pure: the caller writes `local` and merges `merge`. */
export function applySync(payload: SyncPayload, books: SyncBooks, opts: SyncApplyOptions): SyncApplyResult {
  const out: SyncApplyResult = { local: [], merge: [], items: [] };
  const meParty = findMe(payload, books.people, opts.me, opts.meName);
  if (meParty === null) return { ...out, needMe: candidates(payload) };
  const isMe = (p: SyncParty) => meParty !== "none" && (sameParty(p, meParty.n, meParty.e) || (!!opts.me?.email && !!p.e && low(p.e) === low(opts.me.email)));

  const people = books.people.filter((p) => !p.deleted);
  const personFor = (p: SyncParty, upi?: string): string => {
    const found = (p.e ? people.find((x) => low(x.email) === low(p.e)) : undefined) ?? people.find((x) => low(x.name) === low(p.n));
    if (found) {
      if (upi && !found.upi_id) {
        const rec = { ...found, upi_id: upi };
        out.local.push({ entity: "person", record: rec });
        Object.assign(found, rec);
      }
      return found.id;
    }
    const rec = { id: opts.newId(), name: p.n.trim() || "Friend", email: p.e ? low(p.e) : null, upi_id: upi ?? null, archived: false } as unknown as Person;
    people.push(rec);
    out.local.push({ entity: "person", record: rec as unknown as SyncRecordChange["record"] });
    return rec.id;
  };
  const sender: SyncParty = party(payload.from.name, payload.from.email);
  const events = books.events.filter((e) => !e.deleted);
  const tripFor = (name: string | undefined, it: SyncItem, members: string[]): string | null => {
    if (!name) return null;
    const found = events.find((e) => low(e.name) === low(name));
    if (found) return found.id;
    const start = payload.items.filter((x) => x.tr && low(x.tr) === low(name)).map((x) => x.d).sort()[0] ?? it.d;
    const rec = {
      id: opts.newId(), name: name.trim(), kind: "trip", start, end: null, budget: null, currency: it.c, member_ids: members,
      trip_rate: null, colour: "#2F3E6B", settled: false, archived: false,
    } as unknown as Event;
    events.push(rec);
    out.local.push({ entity: "event", record: rec as unknown as SyncRecordChange["record"] });
    return rec.id;
  };
  const result = (it: SyncItem, status: SyncStatus, net: number) => out.items.push({ id: syncId(it.id), status, note: it.n, amount: it.a, currency: it.c, net });

  for (const it of payload.items) {
    const id = syncId(it.id);
    if (it.k === "i") {
      // My side of it (INVERT): lent / settle_paid / forgiven mean they owe me more (or I owe less).
      const net = ["lent", "settle_paid", "forgiven"].includes(INVERT[it.ik]) ? it.a : -it.a;
      const cur = books.ious.find((x) => x.id === id);
      if (cur && cur.updated_at >= it.u) {
        result(it, cur.updated_at === it.u ? "same" : "older", net);
        continue;
      }
      // Only settlements between the sender and me are mine to record.
      if ((!cur && it.x) || !isMe(it.w)) {
        result(it, "skip", net);
        continue;
      }
      const personId = personFor(sender, payload.from.upi);
      const eventId = it.tr ? tripFor(it.tr, it, [personId]) : (cur?.event_id ?? null);
      out.merge.push({
        entity: "iou",
        record: {
          ...(cur ?? {}), id, updated_at: it.u, deleted: !!it.x, person_id: personId, kind: INVERT[it.ik], amount: it.a, currency: it.c, date: it.d,
          note: it.n, account_id: cur?.account_id ?? null, event_id: eventId,
        },
      });
      result(it, cur ? "update" : "new", net);
      continue;
    }

    const mine = it.sh.find((s) => !s.f && isMe(s));
    const net = mine ? mine.p - mine.o : 0;
    const cur = books.entries.find((x) => x.id === id);
    if (cur && cur.updated_at >= it.u) {
      result(it, cur.updated_at === it.u ? "same" : "older", net);
      continue;
    }
    if (!mine || !books.accountId || (!cur && it.x)) {
      result(it, "skip", net);
      continue;
    }
    // Everyone else on the bill becomes (or is) a friend; the sender too.
    const ids = new Map<SyncShare, string | null>();
    for (const s of it.sh) ids.set(s, s === mine ? null : personFor(s.f ? { n: s.n || sender.n, e: s.e ?? sender.e } : s, s.f ? payload.from.upi : undefined));
    const payerShare = [...it.sh].sort((a, b) => b.p - a.p)[0];
    const paidBy = mine.p > 0 || !payerShare || payerShare.p === 0 ? null : ids.get(payerShare)!;
    const members = [...new Set([...ids.values()].filter((x): x is string => !!x))];
    const eventId = it.tr ? tripFor(it.tr, it, members) : (cur?.event_id ?? null);
    const sameMoney = cur && cur.amount === it.a && cur.currency === it.c;
    const base = it.c === books.baseCurrency;
    out.merge.push({
      entity: "entry",
      record: {
        kind: "expense", category_id: null, merchant: null, tags: [], source: "import",
        ...(cur ?? {}),
        id, updated_at: it.u, deleted: !!it.x, amount: it.a, currency: it.c,
        base_amount: sameMoney ? cur.base_amount : base ? it.a : 0,
        rate: sameMoney ? cur.rate : base ? "1" : "0",
        account_id: cur?.account_id ?? books.accountId, note: it.n, date: it.d, event_id: eventId,
        just_me: eventId ? false : null, paid_by: paidBy,
      },
    });
    const keep = new Set<string>();
    for (const s of it.sh) {
      const sid = syncId(s.i);
      keep.add(sid);
      out.merge.push({ entity: "share", record: { id: sid, updated_at: it.u, deleted: !!it.x, entry_id: id, person_id: ids.get(s)!, owed: s.o, paid: s.p } });
      // The server's friend mirror may have written this bill as an IOU (m_<share id>): one record, not two.
      const mirror = books.ious.find((x) => x.id === sid && !x.deleted);
      if (mirror) out.local.push({ entity: "iou", record: { ...mirror, deleted: true } as unknown as SyncRecordChange["record"] });
    }
    for (const s of books.shares) {
      if (s.entry_id === id && !s.deleted && !keep.has(s.id)) out.merge.push({ entity: "share", record: { ...s, updated_at: it.u, deleted: true } as unknown as SyncRecordChange["record"] });
    }
    result(it, cur ? "update" : "new", net);
  }
  return out;
}

/** Net from my side per currency over the items that would change: positive = they owe me. */
export function syncNet(items: SyncItemResult[]): Record<string, number> {
  const out: Record<string, number> = {};
  for (const i of items) if (i.status === "new" || i.status === "update") out[i.currency] = (out[i.currency] ?? 0) + i.net;
  return out;
}
