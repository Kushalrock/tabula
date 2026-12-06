// Runs spec/cases/lineup.json against the TypeScript copy (the Dart copy runs the same file).
import { describe, expect, test } from "bun:test";
import cases from "../../spec/cases/lineup.json";
import { accruedBy, costPerMonth, monthAccrual, renewed, toSetAside, windowDays, type LineupLike } from "./lineup.ts";

describe("lineup accrual", () => {
  for (const c of cases.cases) {
    test(c.about, () => {
      const i = c.item as LineupLike;
      const e = c.expect as Record<string, any>;
      if ("windowDays" in e) expect(windowDays(i)).toBe(e.windowDays);
      if ("accruedBy" in e) expect(accruedBy(i, c.today)).toBe(e.accruedBy);
      if ("toSetAside" in e) expect(toSetAside(i, c.today)).toBe(e.toSetAside);
      if ("monthlyCost" in e) expect(costPerMonth(i)).toBe(e.monthlyCost);
      for (const [m, v] of Object.entries(e.monthAccrual ?? {})) expect(monthAccrual(i, m)).toBe(v as number);
    });
  }
  for (const r of cases.renewals) {
    test(r.about, () => expect(renewed(r.item, r.on, r.days, r.amount)).toEqual(r.expect));
  }
});
