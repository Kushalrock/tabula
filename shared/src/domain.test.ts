import { describe, expect, test } from "bun:test";
import type { Account, Entry, Iou, Planned, Settings, Share, Source, Subscription } from "@tabula/schema";
import { convert, invertRate, rateFromAmounts } from "./fx.ts";
import { balances, buildShares, groupNet, simplify, splitAmounts, upiLink } from "./friends.ts";
import { cardSummary } from "./cards.ts";
import { detectSubscriptions } from "./subscriptions.ts";
import { comingUp, lateSources, statement, type PlanData } from "./planning.ts";
import { addMonths } from "./dates.ts";
import { balanceOf, myBaseAmount, sharesByEntry } from "./ledger.ts";

const meta = { updated_at: "0000000000001:0000:t", deleted: false };
let n = 0;
const E = (p: Partial<Entry>): Entry => ({
  ...meta, id: `e${++n}`, kind: "expense", amount: 10000, currency: "INR", base_amount: p.amount ?? 10000, rate: "1",
  account_id: "bank", note: "", date: "2026-12-01", tags: [], source: "web", ...p,
});
const A = (p: Partial<Account>): Account => ({
  ...meta, id: "bank", name: "Bank", kind: "bank", currency: "INR", opening_balance: 0, archived: false, sort: 0, ...p,
});
const settings: Settings = { ...meta, id: "main", base_currency: "INR", grouping: "indian", fy_start_month: 4, onboarded: true };
const data = (p: Partial<PlanData>): PlanData => ({
  settings, accounts: [], entries: [], shares: [], planned: [], sources: [], subscriptions: [], owed: [], investments: [], ious: [],
  categories: [], ...p,
});

describe("fx", () => {
  test("convert with exact decimals", () => {
    expect(convert(4000, "USD", "INR", "83.5")).toBe(334000);
    expect(convert(100000, "JPY", "INR", "0.56")).toBe(5600000);
    expect(convert(334000, "INR", "USD", invertRate("83.5"))).toBe(4000);
  });
  test("rate from two amounts (your rate)", () => {
    expect(rateFromAmounts(10000, "USD", 840000, "INR")).toBe("84");
    expect(rateFromAmounts(12345, "USD", 1030000, "INR")).toBe("83.434589");
  });
});

describe("splits and friends", () => {
  test("equal split gives leftovers one paisa at a time", () => {
    expect(splitAmounts(1000, "equal", [{ personId: null, paid: 0 }, { personId: "a", paid: 0 }, { personId: "b", paid: 0 }])).toEqual([334, 333, 333]);
    expect(splitAmounts(1000, "percent", [{ personId: null, value: 60, paid: 0 }, { personId: "a", value: 40, paid: 0 }])).toEqual([600, 400]);
    expect(splitAmounts(900, "shares", [{ personId: null, value: 2, paid: 0 }, { personId: "a", value: 1, paid: 0 }])).toEqual([600, 300]);
  });

  test("I paid dinner for four: each friend owes their share; my spending is only my share", () => {
    const e = E({ id: "dinner", amount: 240000 });
    const shares = buildShares("dinner", 240000, "equal", [
      { personId: null, paid: 240000 }, { personId: "arjun", paid: 0 }, { personId: "riya", paid: 0 }, { personId: "kabir", paid: 0 },
    ]).map((s, i) => ({ ...meta, id: `s${i}`, ...s })) as Share[];
    const b = balances([e], shares, []);
    expect(Object.fromEntries(b)).toEqual({ arjun: 60000, riya: 60000, kabir: 60000 });
    expect(myBaseAmount(e, sharesByEntry(shares))).toBe(60000);
  });

  test("Arjun paid; I owe him; IOU and settlement adjust", () => {
    const e = E({ id: "cab", amount: 100000 });
    const shares = [
      { ...meta, id: "x1", entry_id: "cab", person_id: null, owed: 50000, paid: 0 },
      { ...meta, id: "x2", entry_id: "cab", person_id: "arjun", owed: 50000, paid: 100000 },
    ] as Share[];
    const ious: Iou[] = [
      { ...meta, id: "i1", person_id: "riya", kind: "lent", amount: 200000, currency: "INR", date: "2026-12-01", note: "" },
      { ...meta, id: "i2", person_id: "riya", kind: "settle_received", amount: 50000, currency: "INR", date: "2026-12-02", note: "" },
    ];
    expect(Object.fromEntries(balances([e], shares, ious))).toEqual({ arjun: -50000, riya: 150000 });
  });

  test("simplify settles a group in the fewest payments", () => {
    const pays = simplify(new Map([["me", 3000], ["a", -1000], ["b", -2000]]));
    expect(pays).toEqual([{ from: "b", to: "me", amount: 2000 }, { from: "a", to: "me", amount: 1000 }]);
    const chain = simplify(new Map([["a", -500], ["b", 0], ["c", 500]]));
    expect(chain).toEqual([{ from: "a", to: "c", amount: 500 }]);
  });

  test("group net across a trip", () => {
    const e1 = E({ id: "t1", amount: 3000, event_id: "goa" });
    const s = [
      { ...meta, id: "a", entry_id: "t1", person_id: null, owed: 1000, paid: 3000 },
      { ...meta, id: "b", entry_id: "t1", person_id: "p1", owed: 1000, paid: 0 },
      { ...meta, id: "c", entry_id: "t1", person_id: "p2", owed: 1000, paid: 0 },
    ] as Share[];
    expect(Object.fromEntries(groupNet([e1], s, "goa"))).toEqual({ me: 2000, p1: -1000, p2: -1000 });
  });

  test("UPI link", () => {
    expect(upiLink({ name: "Arjun", upi_id: "arjun@okaxis" }, 155000, "Goa")).toBe("upi://pay?pa=arjun%40okaxis&pn=Arjun&am=1550.00&cu=INR&tn=Goa");
  });
});

describe("cards", () => {
  test("bill so far, statement and due dates, limit", () => {
    const card = A({ id: "card", kind: "credit_card", credit_limit: 20000000, bill_day: 20, due_day: 8 });
    const entries = [
      E({ account_id: "card", amount: 500000, date: "2026-11-25" }),
      E({ account_id: "card", amount: 200000, date: "2026-11-10" }),
      E({ kind: "card_payment", account_id: "bank", to_account_id: "card", amount: 100000, date: "2026-11-12" }),
    ];
    const s = cardSummary(card, entries, [], "2026-12-03");
    expect(s.used).toBe(600000);
    expect(s.lastStatement).toBe("2026-11-20");
    expect(s.dueDate).toBe("2026-12-08");
    expect(s.billSoFar).toBe(500000);
    expect(s.available).toBe(19400000);
    expect(balanceOf(card, entries)).toBe(-600000);
  });
});

describe("subscriptions", () => {
  test("monthly charges become a subscription; a price change is noted", () => {
    const es = ["2026-09-05", "2026-10-05", "2026-11-05"].map((d, i) => E({ date: d, merchant: "Spotify", amount: i === 2 ? 13900 : 11900 }));
    const [s] = detectSubscriptions(es, []);
    expect(s).toMatchObject({ match: "spotify", period: "monthly", amount: 13900, previous_amount: 11900, next_date: "2026-12-05" });
    const known = { ...meta, id: "k", match: "spotify" } as Subscription;
    expect(detectSubscriptions(es, [known])).toHaveLength(0);
  });
});

describe("planning", () => {
  const bank = A({ opening_balance: 10000000 });
  test("coming up finds the lowest point before salary", () => {
    const rent: Planned = { ...meta, id: "rent", name: "Rent", direction: "expense", amount: 2800000, currency: "INR", date: "2026-12-28", repeat: "monthly", active: true };
    const salary: Source = { ...meta, id: "sal", name: "Salary", direction: "income", expected: 28500000, day: 31, grace_days: 3, recurring: true, keywords: ["salary"], archived: false };
    const cu = comingUp(data({ accounts: [bank], planned: [rent], sources: [salary] }), "2026-12-03", 30);
    expect(cu.start).toBe(10000000);
    expect(cu.lowest).toEqual({ date: "2026-12-28", balance: 7200000 });
    expect(cu.items.map((i) => i.name)).toEqual(["Rent", "Salary"]);
    expect(cu.end).toBe(7200000 + 28500000);
  });
  test("late client", () => {
    const client: Source = { ...meta, id: "ferro", name: "Ferro Design", direction: "income", expected: 4000000, day: 1, grace_days: 2, recurring: true, keywords: ["ferro"], archived: false };
    expect(lateSources(data({ sources: [client] }), "2026-12-09")[0]).toMatchObject({ daysLate: 8 });
    const paid = E({ kind: "income", note: "ferro invoice", date: "2026-12-04" });
    expect(lateSources(data({ sources: [client], entries: [paid] }), "2026-12-09")).toHaveLength(0);
  });
  test("statement totals and kept per 100", () => {
    const st = statement(data({ entries: [E({ kind: "income", amount: 1000000, tags: ["studio"] }), E({ amount: 300000, tags: ["studio", "GST input"] }), E({ amount: 99 })] }), { from: "2026-12-01", to: "2026-12-31", tag: "studio" });
    expect([st.in, st.out, st.kept, st.keptPer100]).toEqual([1000000, 300000, 700000, 70]);
    expect(st.tagTotals.get("GST input")).toBe(300000);
  });
  test("addMonths clamps", () => {
    expect(addMonths("2026-01-31", 1)).toBe("2026-02-28");
  });
});
