// One-off generator for spec/cases/syncpayload.json (expectations written from the TS copy, then reviewed).
import { writeFileSync } from "node:fs";
import { applySync, billItem, iouItem, encodeSync, encodeSyncPlain, type SyncPayload, type SyncBooks } from "../shared/src/syncpayload.ts";

const at = (n: number, node = "a") => `${String(1764990000000 + n).padStart(13, "0")}:0000:${node}`;

const goa: SyncPayload = {
  t: "tabula-sync", v: 1, kind: "bill", from: { name: "Asha", upi: "asha@okaxis" },
  items: [{
    id: "e1", u: at(10), d: "2026-12-04", n: "Goa dinner", a: 827700, c: "INR", tr: "Goa", py: { n: "Asha" },
    sh: [
      { i: "s1", n: "Asha", o: 275900, p: 827700, f: 1 },
      { i: "s2", n: "Sam", e: "sam@example.com", o: 275900, p: 0 },
      { i: "s3", n: "Ravi", o: 275900, p: 0 },
    ],
  }],
};

const empty = (): SyncBooks => ({ people: [], entries: [], shares: [], ious: [], events: [], baseCurrency: "INR", accountId: "cash" });
const asha = { id: "p_asha", updated_at: at(1, "b"), deleted: false, name: "Asha", email: "asha@example.com", upi_id: null, archived: false };
const ravi = { id: "p_ravi", updated_at: at(1, "b"), deleted: false, name: "ravi", email: null, upi_id: null, archived: false };

function run(payload: SyncPayload, books: SyncBooks, options: any) {
  let k = 0;
  return applySync(payload, books as any, { ...options, newId: () => `new${++k}` });
}
const clean = (v: unknown) => JSON.parse(JSON.stringify(v, (_k, x) => (x === null || x === undefined ? undefined : x)));

const first = run(goa, empty(), { me: { name: "Sam" } });
const afterFirst = (): SyncBooks => ({
  ...empty(),
  people: first.local.filter((c) => c.entity === "person").map((c) => ({ ...c.record, updated_at: at(11, "r"), deleted: false })) as any,
  events: first.local.filter((c) => c.entity === "event").map((c) => ({ ...c.record, updated_at: at(11, "r"), deleted: false })) as any,
  entries: first.merge.filter((c) => c.entity === "entry").map((c) => c.record) as any,
  shares: first.merge.filter((c) => c.entity === "share").map((c) => c.record) as any,
});

const edited: SyncPayload = { ...goa, items: [{ ...(goa.items[0] as any), u: at(20), a: 551800, n: "Goa dinner (no Ravi)", sh: [
  { i: "s1", n: "Asha", o: 275900, p: 551800, f: 1 },
  { i: "s2", n: "Sam", e: "sam@example.com", o: 275900, p: 0 },
] }] };
const deleted: SyncPayload = { ...goa, kind: "delete", items: [{ ...(goa.items[0] as any), u: at(30), x: 1 }] };

const iPaid: SyncPayload = {
  t: "tabula-sync", v: 1, kind: "bill", from: { name: "Asha", email: "asha@example.com" },
  items: [{
    id: "e2", u: at(40), d: "2026-12-05", n: "Cab", a: 120000, c: "INR", py: { n: "Me", e: "me@example.com" },
    sh: [
      { i: "s4", n: "Asha", e: "asha@example.com", o: 60000, p: 0, f: 1 },
      { i: "s5", n: "Me", e: "me@example.com", o: 60000, p: 120000 },
    ],
  }],
};
const settle: SyncPayload = {
  t: "tabula-sync", v: 1, kind: "settle", from: { name: "Asha" },
  items: [{ k: "i", id: "i1", u: at(50), d: "2026-12-06", n: "Settled up", a: 275900, c: "INR", ik: "settle_received", w: { n: "Sam" } }],
};
const group: SyncPayload = {
  t: "tabula-sync", v: 1, kind: "bill", from: { name: "Asha" },
  items: [{
    id: "e3", u: at(60), d: "2026-12-06", n: "Lunch", a: 90000, c: "USD", py: { n: "Asha" },
    sh: [
      { i: "s6", n: "Asha", o: 30000, p: 90000, f: 1 },
      { i: "s7", n: "Sam", o: 30000, p: 0 },
      { i: "s8", n: "Meera", o: 30000, p: 0 },
    ],
  }],
};
// The bill comes back to the phone that made it (ids lose their "m_").
const back: SyncPayload = {
  t: "tabula-sync", v: 1, kind: "bill", from: { name: "Sam" },
  items: [{
    id: "m_e9", u: at(70), d: "2026-12-06", n: "Snacks", a: 30000, c: "INR", py: { n: "Asha" },
    sh: [
      { i: "m_s90", n: "Sam", o: 15000, p: 0, f: 1 },
      { i: "m_s91", n: "Asha", o: 15000, p: 30000 },
    ],
  }],
};
const original: SyncBooks = {
  ...empty(),
  people: [{ ...asha, id: "p_sam", name: "Sam", email: null }] as any,
  entries: [{ id: "e9", updated_at: at(65, "x"), deleted: false, kind: "expense", amount: 20000, currency: "INR", base_amount: 20000, rate: "1", account_id: "hdfc", category_id: "food", note: "Snacks", date: "2026-12-06", tags: [], source: "keypad" }] as any,
  shares: [
    { id: "s90", updated_at: at(65, "x"), deleted: false, entry_id: "e9", person_id: "p_sam", owed: 10000, paid: 0 },
    { id: "s91", updated_at: at(65, "x"), deleted: false, entry_id: "e9", person_id: null, owed: 10000, paid: 20000 },
  ] as any,
};
const mirrored: SyncBooks = {
  ...empty(),
  people: [asha] as any,
  ious: [{ id: "m_s2", updated_at: at(15, "server"), deleted: false, person_id: "p_asha", kind: "borrowed", amount: 275900, currency: "INR", date: "2026-12-04", note: "Goa dinner · shared by asha", account_id: null, event_id: null }] as any,
};

const apply = [
  { about: "new bill from an unknown friend: friends and trip made, Asha paid so I owe my share", payload: goa, books: empty(), options: { me: { name: "Sam" } } },
  { about: "perspective flip: I paid the whole bill, the sender is a known friend found by email, me found by email", payload: iPaid, books: { ...empty(), people: [asha] }, options: { me: { email: "me@example.com" } } },
  { about: "duplicate arrival (same updated_at): nothing changes", payload: goa, books: afterFirst(), options: { me: { name: "Sam" } } },
  { about: "newer edit wins: amount and note change, the dropped share becomes a tombstone, my account kept", payload: edited, books: afterFirst(), options: { me: { name: "Sam" } } },
  { about: "older copy never overwrites a newer one", payload: goa, books: { ...afterFirst(), entries: afterFirst().entries.map((e) => ({ ...e, updated_at: at(25, "r") })) }, options: { me: { name: "Sam" } } },
  { about: "delete arrives as a tombstone for the bill and its shares", payload: deleted, books: afterFirst(), options: { me: { name: "Sam" } } },
  { about: "delete of a bill I never had: nothing to do", payload: deleted, books: empty(), options: { me: { name: "Sam" } } },
  { about: "settlement: Asha received, so I paid (m_ id, kind flipped)", payload: settle, books: { ...empty(), people: [asha] }, options: { me: {} } },
  { about: "trip: a settlement between the sender and someone else is not mine to record", payload: { ...settle, kind: "trip", items: [goa.items[0], { ...settle.items[0], w: { n: "Ravi" } }] }, books: empty(), options: { me: { name: "Sam" } } },
  { about: "unclear which participant is me: ask, change nothing", payload: group, books: empty(), options: { me: {} } },
  { about: "after asking: me picked by name; foreign currency waits for a rate", payload: group, books: empty(), options: { me: {}, meName: "Meera" } },
  { about: "one known friend, one stranger: the stranger is me", payload: group, books: { ...empty(), people: [{ ...ravi, name: "Meera" }] }, options: { me: {} } },
  { about: "server mirror IOU for the same bill is retired: one record across routes", payload: goa, books: mirrored, options: { me: { name: "Sam" } } },
  { about: "an update comes back to the phone that made it: ids lose m_, newer wins over the original", payload: back, books: original, options: { me: { name: "Asha" } } },
].map((c) => ({ ...c, books: clean(c.books), expect: clean(run(c.payload, c.books as SyncBooks, c.options)) }));

const build = [
  { about: "my split entry as an item: my share is the sender's, friends by name and email, biggest payer, trip", entry: original.entries[0], shares: [...original.shares, { id: "s99", updated_at: at(68, "x"), deleted: true, entry_id: "e9", person_id: "p_sam", owed: 1, paid: 0 }], people: original.people, me: { name: "Asha", email: "asha@example.com" }, tripName: "Goa" },
  { about: "deleted entry carries x; no payer when nobody paid", entry: { ...original.entries[0], deleted: true, merchant: "Chai point" }, shares: original.shares.map((s: any) => ({ ...s, paid: 0 })), people: [], me: {}, tripName: null },
].map((c: any) => ({ ...c, expect: clean(billItem(c.entry, c.shares, c.people, c.me, c.tripName)) }));
const iouBuild = [
  { about: "settlement as an item", iou: { id: "i7", updated_at: at(80, "x"), deleted: false, person_id: "p_asha", kind: "settle_paid", amount: 5000, currency: "INR", date: "2026-12-06", note: "Settled up", account_id: null, event_id: null }, person: asha, tripName: "Goa" },
].map((c: any) => ({ ...c, expect: clean(iouItem(c.iou, c.person, c.tripName)) }));

const out = {
  about: "Link and tap sync payloads (shared/src/syncpayload.ts, app/lib/shared/syncpayload.dart). codec: decode(encoded) and decode(encode(payload)) give the payload back; encoded was made by the TS copy (raw deflate), plain is base64url JSON. apply: applySync(payload, books, options) with newId = new1, new2, …; null fields left out.",
  codec: [
    { about: "Goa dinner, three people, deflated", payload: goa, encoded: await encodeSync(goa), plain: encodeSyncPlain(goa) },
    { about: "settlement", payload: settle, encoded: await encodeSync(settle), plain: encodeSyncPlain(settle) },
    { about: "trip of two bills with emails and unicode", payload: { ...group, kind: "trip", from: { name: "Ásha ✈", upi: "asha@okaxis" }, items: [{ ...group.items[0], tr: "Goa ✈" }, iPaid.items[0]] }, encoded: "", plain: "" },
  ],
  links: [
    { text: "Goa dinner https://tabula.agrsam.site/s#abc-_09 tap to add", payload: "abc-_09" },
    { text: "tabula://s#XYZ", payload: "XYZ" },
    { text: "http://10.0.2.2:8788/s/#Q1", payload: "Q1" },
    { text: "https://example.com/other#abc", payload: null },
  ],
  build,
  iouBuild,
  apply,
};
const trip = out.codec[2]!;
trip.encoded = await encodeSync(trip.payload as SyncPayload);
trip.plain = encodeSyncPlain(trip.payload as SyncPayload);
writeFileSync(new URL("../spec/cases/syncpayload.json", import.meta.url), JSON.stringify(out, null, 1) + "\n");
console.log("ok");
