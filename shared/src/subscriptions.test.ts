// Runs spec/cases/subscriptions.json against the TypeScript copy. The phone runs the same file against
// app/lib/shared/subscriptions.dart (app/test/subscriptions_spec_test.dart).

import { describe, expect, test } from "bun:test";
import cases from "../../spec/cases/subscriptions.json";
import { chargeKey, detectSubscriptions, monthlyCost } from "./subscriptions.ts";
import type { Entry, Subscription } from "@tabula/schema";

type Any = any;

describe("subscriptions", () => {
  for (const c of cases.cases as Any[]) {
    test(c.about, () => {
      const known = (c.known as string[]).map((match) => ({ match, deleted: false }) as Subscription);
      expect(JSON.parse(JSON.stringify(detectSubscriptions(c.entries as Entry[], known)))).toEqual(c.expect);
    });
  }
  test("chargeKey and monthlyCost", () => {
    for (const [raw, key] of cases.charge_key as [string, string][]) expect(chargeKey({ merchant: raw, note: "" })).toBe(key);
    for (const [amount, period, cost] of cases.monthly_cost as [number, Subscription["period"], number][]) expect(monthlyCost({ amount, period })).toBe(cost);
  });
});
