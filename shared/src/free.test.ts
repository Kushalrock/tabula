import { describe, expect, test } from "bun:test";
import type { Account, Entry, Iou, LineupItem, MonthPlan, Owed, Planned, Source } from "@tabula/schema";
import { freeToSpend, monthReport, type FreeData } from "./free.ts";
import { neededBy, renewed } from "./lineup.ts";
import { afterPayment, emiLeft } from "./owed.ts";

const meta = { updated_at: "0000000000001:0000:t", deleted: false };
let n = 0;
const E = (p: Partial<Entry>): Entry => ({
  ...meta, id: `e${++n}`, kind: "expense", amount: 10000, currency: "INR", base_amount: p.amount ?? 10000, rate: "1",
  account_id: "hdfc", note: "", date: "2026-12-10", tags: [], source: "web", ...p,
});
const A = (p: Partial<Account>): Account => ({
  ...meta, id: "hdfc", name: "HDFC", kind: "bank", currency: "INR", opening_balance: 0, archived: false, sort: 0, ...p,
});
const L = (p: Partial<LineupItem>): LineupItem => ({
  ...meta, id: "l", name: "Item", kind: "auto", ends_on: "2026-12-31", started_on: "2026-12-01", usual_amount: 30000, usual_days: 30,
  currency: "INR", account_id: "hdfc", remind_days: 3, set_aside: 0, active: true, ...p,
});
const O = (p: Partial<Owed>): Owed => ({
  ...meta, id: "loan", name: "Education loan", kind: "open", left: 164151300, must_amount: 1805700, due_day: 9, currency: "INR",
  account_id: "bob", remind_days: 3, active: true, ...p,
});
const data = (p: Partial<FreeData>): FreeData => ({
  baseCurrency: "INR", accounts: [], entries: [], shares: [], ious: [], sources: [], planned: [], lineup: [], owed: [],
  investments: [], plans: [], goals: [], ...p,
});
const accounts = [
  A({ opening_balance: 4000000 }),
  A({ id: "bob", name: "Bank of Baroda", opening_balance: 100000, min_balance: 100000 }),
  A({ id: "cash", name: "Cash", kind: "cash", opening_balance: 74000 }),
  A({ id: "axis", name: "Axis", kind: "credit_card", opening_balance: -591600 }),
];

describe("lineup needed by a date", () => {
  test("share of the window, then charges in full plus the next cycle's share", () => {
    expect(neededBy(L({}), "2026-12-15")).toBe(15000);
    expect(neededBy(L({}), "2026-12-31")).toBe(31000);
    expect(neededBy(L({ active: false }), "2026-12-31")).toBe(0);
  });
});

describe("free to spend", () => {
  test("money now minus minimums, Lineup, must-pay (the 15 Dec example)", () => {
    const marshall = O({ id: "marshall", name: "Marshall", kind: "emi", left: 2000000, must_amount: 250000, due_day: 20, months_left: 8, account_id: "axis" });
    const f = freeToSpend(data({ accounts, lineup: [L({})], owed: [marshall] }), "2026-12-15");
    expect(f.inAccounts).toBe(4000000 + 100000 + 74000 - 591600);
    expect(f.minimums).toBe(100000);
    expect(f.lineupTotal).toBe(31000);
    expect(f.mustTotal).toBe(250000);
    expect(f.free).toBe(f.inAccounts - 100000 - 31000 - 250000);
    expect(f.daysLeft).toBe(17);
    const j = f.jars;
    expect(j.minimums + j.lineup + j.must + j.planned + j.goals + j.free).toBe(f.inAccounts + f.comingTotal);
  });

  test("income: coming counts, late and maybe do not", () => {
    const salary: Source = { ...meta, id: "acme", name: "Acme", direction: "income", expected: 7500000, day: 7, grace_days: 3, recurring: true, keywords: [], archived: false };
    const gift: Planned = { ...meta, id: "gift", name: "Client X", direction: "income", amount: 2000000, currency: "INR", date: "2026-12-20", repeat: "none", active: true, sure: false };
    const before = freeToSpend(data({ accounts, sources: [salary], planned: [gift] }), "2026-12-05");
    expect(before.comingTotal).toBe(7500000);
    expect(before.maybe.map((m) => m.id)).toEqual(["gift"]);
    const after = freeToSpend(data({ accounts, sources: [salary], planned: [gift] }), "2026-12-08");
    expect(after.comingTotal).toBe(0);
    expect(after.late.map((l) => l.id)).toEqual(["acme"]);
    expect(after.warnings.some((w) => w.kind === "late")).toBe(true);
    const received = freeToSpend(data({ accounts, sources: [salary], entries: [E({ kind: "income", amount: 7500000, source_id: "acme", date: "2026-12-07" })] }), "2026-12-08");
    expect(received.late).toHaveLength(0);
    expect(received.free).toBe(before.free);
  });

  test("income moved or skipped for one month", () => {
    const salary: Source = { ...meta, id: "acme", name: "Acme", direction: "income", expected: 7500000, day: 7, grace_days: 3, recurring: true, keywords: [], archived: false };
    const moved = freeToSpend(data({ accounts, sources: [{ ...salary, override_month: "2026-12", override_date: "2026-12-12" }] }), "2026-12-09");
    expect(moved.comingTotal).toBe(7500000);
    expect(moved.late).toHaveLength(0);
    const skipped = freeToSpend(data({ accounts, sources: [{ ...salary, override_month: "2026-12", override_date: null }] }), "2026-12-09");
    expect(skipped.comingTotal + skipped.late.length).toBe(0);
    const nextMonth = freeToSpend(data({ accounts, sources: [{ ...salary, override_month: "2026-12", override_date: null }] }), "2027-01-03");
    expect(nextMonth.comingTotal).toBe(7500000);
  });

  test("planned expenses count in full until paid", () => {
    const repair: Planned = { ...meta, id: "repair", name: "Laptop repair", direction: "expense", amount: 500000, currency: "INR", date: "2026-12-28", repeat: "none", active: true };
    const f = freeToSpend(data({ accounts, planned: [repair] }), "2026-12-05");
    expect(f.plannedTotal).toBe(500000);
    const paid = freeToSpend(data({ accounts, planned: [repair], entries: [E({ amount: 500000, for_kind: "planned", for_id: "repair" })] }), "2026-12-12");
    expect(paid.plannedTotal).toBe(0);
    expect(paid.free).toBe(f.free);
  });

  test("paying the EMI and the planned extra leaves free unchanged; paying more lowers it", () => {
    const loan = O({});
    const plan: MonthPlan = { ...meta, id: "p", month: "2026-12", target_kind: "owed", target_id: "loan", amount: 5000000, closed: false };
    const bob = A({ id: "bob", name: "Bank of Baroda", opening_balance: 8000000, min_balance: 100000 });
    const before = freeToSpend(data({ accounts: [bob], owed: [loan], plans: [plan] }), "2026-12-05");
    expect(before.mustTotal).toBe(1805700);
    expect(before.plannedTotal).toBe(5000000);
    const pay = (amount: number) => freeToSpend(data({ accounts: [bob], owed: [loan], plans: [plan], entries: [E({ account_id: "bob", amount, for_kind: "owed", for_id: "loan" })] }), "2026-12-06");
    expect(pay(6805700).free).toBe(before.free);
    expect(pay(7000000).free).toBe(before.free - 194300);
    expect(pay(6000000).plannedTotal).toBe(805700);
  });

  test("an auto charge that lands and rolls forward leaves free unchanged", () => {
    const netflix = L({ id: "nf", ends_on: "2026-12-22", started_on: "2026-11-22", usual_amount: 19900, usual_days: 30 });
    const before = freeToSpend(data({ accounts, lineup: [netflix] }), "2026-12-15");
    const rolled = { ...netflix, ...renewed(netflix, "2026-12-22", 30, 19900) };
    const after = freeToSpend(data({ accounts, lineup: [rolled], entries: [E({ amount: 19900, date: "2026-12-22", for_kind: "lineup", for_id: "nf" })] }), "2026-12-23");
    expect(Math.abs(after.free - before.free)).toBeLessThanOrEqual(1);
  });

  test("a payment covering 2 EMIs: only what is above 2 EMIs counts towards the plan", () => {
    const plan: MonthPlan = { ...meta, id: "p", month: "2026-12", target_kind: "owed", target_id: "loan", amount: 5000000, closed: false };
    const bob = A({ id: "bob", opening_balance: 9000000 });
    const f = freeToSpend(data({ accounts: [bob], owed: [O({})], plans: [plan], entries: [E({ account_id: "bob", amount: 6500000, for_kind: "owed", for_id: "loan", covers: 2 })] }), "2026-12-06");
    expect(f.mustTotal).toBe(0);
    expect(f.plannedTotal).toBe(5000000 - (6500000 - 2 * 1805700));
  });

  test("EMIs paid ahead are not forced until after paid_until", () => {
    const ahead = O({ paid_until: "2027-11-30" });
    expect(freeToSpend(data({ accounts, owed: [ahead] }), "2026-12-05").mustTotal).toBe(0);
    expect(freeToSpend(data({ accounts, owed: [ahead] }), "2027-12-05").mustTotal).toBe(1805700);
  });

  test("an account short for what is paid from it gets a warning", () => {
    const f = freeToSpend(data({ accounts, owed: [O({})] }), "2026-12-05");
    expect(f.accounts.find((a) => a.id === "bob")!.short).toBe(true);
    expect(f.warnings.find((w) => w.kind === "short")?.ref).toBe("bob");
  });

  test("lending from an account lowers its balance", () => {
    const lent: Iou = { ...meta, id: "i", person_id: "p", kind: "lent", amount: 200000, currency: "INR", date: "2026-12-10", note: "", account_id: "hdfc" };
    const f = freeToSpend(data({ accounts, ious: [lent] }), "2026-12-15");
    expect(f.inAccounts).toBe(4000000 + 100000 + 74000 - 591600 - 200000);
  });
});

describe("month report", () => {
  test("gone, debt down, built, lent, transfers", () => {
    const entries = [
      E({ amount: 300000 }),
      E({ account_id: "bob", amount: 6500000, for_kind: "owed", for_id: "loan", interest: 200000 }),
      E({ amount: 300000, for_kind: "investment", for_id: "mf" }),
      E({ kind: "transfer", amount: 6500000, to_account_id: "bob" }),
      E({ kind: "income", amount: 9000000 }),
      E({ kind: "income", amount: 1000000, one_off: true }),
    ];
    const ious: Iou[] = [{ ...meta, id: "i", person_id: "p", kind: "lent", amount: 200000, currency: "INR", date: "2026-12-10", note: "" }];
    const r = monthReport(data({ entries, ious }), "2026-12");
    expect(r).toMatchObject({ in: 10000000, oneOff: 1000000, goneDaily: 300000, interest: 200000, gone: 500000, debtDown: 6300000, built: 300000, lent: 200000, transfers: 6500000 });
  });
});

describe("owed", () => {
  test("EMI: monthly × months; paying counts an instalment", () => {
    expect(emiLeft(250000, 8)).toBe(2000000);
    expect(afterPayment({ kind: "emi", left: 2000000, must_amount: 250000, months_left: 8 }, 250000)).toEqual({ left: 1750000, months_left: 7, interest: 0 });
  });
  test("open: what you say is left, the difference is interest", () => {
    expect(afterPayment({ kind: "open", left: 40000000, must_amount: 0, months_left: null }, 5000000, 35200000)).toEqual({ left: 35200000, months_left: null, interest: 200000 });
  });
});

describe("friend-paid bills", () => {
  test("a bill a friend paid never moves my accounts, but what I owe them is held back", () => {
    const bill = E({ id: "din", amount: 300000, paid_by: "asha" });
    const shares = [
      { ...meta, id: "s1", entry_id: "din", person_id: null, owed: 150000, paid: 0 },
      { ...meta, id: "s2", entry_id: "din", person_id: "asha", owed: 150000, paid: 300000 },
    ];
    const f = freeToSpend(data({ accounts, entries: [bill], shares, people: [{ ...meta, id: "asha", name: "Asha", archived: false }] }), "2026-12-15");
    expect(f.inAccounts).toBe(4000000 + 100000 + 74000 - 591600);
    expect(f.must).toContainEqual(expect.objectContaining({ name: "You owe Asha", amount: 150000, kind: "friend" }));
  });
});

describe("where you stand", () => {
  test("net position, and as-of is the oldest part", async () => {
    const { position } = await import("./position.ts");
    const loan = O({ left: 164151300, updated_at: `${Date.parse("2027-01-09T10:00:00Z")}:0000:t` });
    const fund = { ...meta, id: "mf", name: "Fund", mode: "choice" as const, amount: 300000, currency: "INR", put_in: 4000000, worth: 4350000, worth_on: "2027-01-01", remind_days: 3, active: true };
    const p = position(data({ accounts, owed: [loan], investments: [fund] }), "2027-01-15");
    expect(p.haveTotal).toBe(4000000 + 100000 + 74000 + 4350000);
    expect(p.oweTotal).toBe(591600 + 164151300);
    expect(p.net).toBe(p.haveTotal - p.oweTotal);
    expect(p.asOf).toBe("2027-01-01");
  });
});

describe("writing off and available now", () => {
  test("forgiving part of a loan to a friend clears it and counts as gone", async () => {
    const { balances } = await import("./friends.ts");
    const I = (id: string, kind: Iou["kind"], amount: number, account_id: string | null = "hdfc"): Iou =>
      ({ ...meta, id, person_id: "arjun", kind, amount, currency: "INR", date: "2026-12-10", note: "", account_id });
    const ious = [I("a", "lent", 1000000), I("b", "settle_received", 600000), I("c", "forgave", 400000, null)];
    expect(balances([], [], ious).get("arjun")).toBeUndefined();
    const r = monthReport(data({ ious }), "2026-12");
    expect(r.writtenOff).toBe(400000);
    expect(r.gone).toBe(400000);
    expect(r.lent).toBe(0);
  });
  test("available now leaves out income still to come", () => {
    const salary: Source = { ...meta, id: "acme", name: "Acme", direction: "income", expected: 7500000, day: 7, grace_days: 3, recurring: true, keywords: [], archived: false };
    const f = freeToSpend(data({ accounts, sources: [salary] }), "2026-12-05");
    expect(f.availableNow).toBe(f.inAccounts - 100000);
    expect(f.free).toBeGreaterThan(f.availableNow);
  });
});

describe("taking money out of an investment", () => {
  test("is not income; it lowers built", () => {
    const r = monthReport(data({ entries: [E({ kind: "income", amount: 200000, for_kind: "investment", for_id: "mf" }), E({ amount: 500000, for_kind: "investment", for_id: "mf" })] }), "2026-12");
    expect(r.in).toBe(0);
    expect(r.built).toBe(300000);
  });
});

describe("withdrawals don't count as paying in", () => {
  test("a SIP withdrawal leaves the month's SIP still due", () => {
    const sip = { ...meta, id: "sip", name: "SIP", mode: "fixed" as const, amount: 500000, day: 10, currency: "INR", put_in: 0, remind_days: 3, active: true, account_id: "hdfc" };
    const f = freeToSpend(data({ accounts, investments: [sip], entries: [E({ kind: "income", amount: 500000, for_kind: "investment", for_id: "sip" })] }), "2026-12-05");
    expect(f.mustTotal).toBe(500000);
  });
});
