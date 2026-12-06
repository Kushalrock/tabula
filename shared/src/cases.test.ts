// Runs the planning cases in spec/cases (free, month_report, position, friends, coming_up, planning, trips) against
// the TypeScript maths. The Flutter app runs the same files against its Dart copies (app/test/planning_spec_test.dart).
// Outputs are compared as JSON with Maps as objects and null / undefined fields left out.

import { describe, expect, test } from "bun:test";
import free from "../../spec/cases/free.json";
import monthCases from "../../spec/cases/month_report.json";
import positionCases from "../../spec/cases/position.json";
import friendCases from "../../spec/cases/friends.json";
import comingCases from "../../spec/cases/coming_up.json";
import planning from "../../spec/cases/planning.json";
import tripCases from "../../spec/cases/trips.json";
import { freeToSpend, monthReport, type FreeData } from "./free.ts";
import { position, type PositionData } from "./position.ts";
import { balances, groupNet, simplify } from "./friends.ts";
import { comingUp, insights, lateSources, statement, totals, type PlanData, type StatementFilters } from "./planning.ts";
import { cardSummary } from "./cards.ts";
import { tripSummary } from "./trips.ts";
import type { Account } from "@tabula/schema";

function plain(v: unknown): unknown {
  if (v instanceof Map) return Object.fromEntries([...v].map(([k, x]) => [k, plain(x)]));
  if (Array.isArray(v)) return v.map(plain);
  if (v && typeof v === "object") {
    return Object.fromEntries(Object.entries(v).filter(([, x]) => x !== null && x !== undefined).map(([k, x]) => [k, plain(x)]));
  }
  return v;
}
const json = (v: unknown) => JSON.parse(JSON.stringify(plain(v)));
type Any = any;

describe("free", () => {
  for (const c of free.cases as Any[]) test(c.about, () => expect(json(freeToSpend(c.data as FreeData, c.today))).toEqual(c.expect));
});

describe("month_report", () => {
  for (const c of monthCases.cases as Any[]) test(c.about, () => expect(json(monthReport(c.data as FreeData, c.month, c.today))).toEqual(c.expect));
});

describe("position", () => {
  for (const c of positionCases.cases as Any[]) test(c.about, () => expect(json(position(c.data as PositionData, c.today))).toEqual(c.expect));
});

describe("friends", () => {
  for (const c of friendCases.cases as Any[]) {
    test(c.about, () => {
      const net = groupNet(c.data.entries, c.data.shares, c.eventId);
      expect(json({ balances: balances(c.data.entries, c.data.shares, c.data.ious, c.eventId), net, payments: simplify(net) })).toEqual(c.expect);
    });
  }
});

describe("coming_up", () => {
  for (const c of comingCases.cases as Any[]) test(c.about, () => expect(json(comingUp(c.data as PlanData, c.today, c.days))).toEqual(c.expect));
});

describe("planning", () => {
  const p = planning as Any;
  for (const c of p.insights) test(`insights: ${c.about}`, () => expect(json(insights(c.data, c.from, c.to, c.today))).toEqual(c.expect));
  for (const c of p.lateSources) test(`lateSources: ${c.about}`, () => expect(json(lateSources(c.data, c.today))).toEqual(c.expect));
  for (const c of p.cardSummary) {
    test(`cardSummary: ${c.about}`, () => {
      const card = (c.data.accounts as Account[]).find((a) => a.id === c.card)!;
      expect(json(cardSummary(card, c.data.entries, c.data.owed, c.today))).toEqual(c.expect);
    });
  }
  for (const c of p.totals) test(`totals: ${c.about}`, () => expect(json(totals(c.data, c.from, c.to))).toEqual(c.expect));
  for (const c of p.statement) test(`statement: ${c.about}`, () => expect(json(statement(c.data, c.filters as StatementFilters))).toEqual(c.expect));
});

describe("trips", () => {
  for (const c of tripCases.cases as Any[]) {
    test(c.about, () => {
      const d = c.data;
      expect(json(tripSummary(c.event, d.entries, d.shares, d.people, d.categories, { leaveOutPersonal: c.leaveOutPersonal }))).toEqual(c.expect);
    });
  }
});
