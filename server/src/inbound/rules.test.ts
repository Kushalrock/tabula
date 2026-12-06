// Every sample in rules/*.json is a test. Add real (anonymised) messages there when a bank changes format.

import { describe, expect, test } from "bun:test";
import { cleanMerchant, loadRules, parseMessage } from "./rules.ts";

describe("rules samples", () => {
  for (const file of loadRules()) {
    const sender = file.email_senders[0] ?? "unknown@example.com";
    for (const s of file.samples) {
      test(`${file.id}: ${s.text.slice(0, 60)}`, () => {
        const r = parseMessage("email", sender, s.text);
        if (s.expect === null) return expect(r).toBeNull();
        expect(r).not.toBeNull();
        const { merchant, ...rest } = s.expect;
        expect(r).toMatchObject(rest);
        if (merchant !== undefined) expect(r!.merchant).toBe(cleanMerchant(merchant));
      });
    }
  }
});

test("cleanMerchant", () => {
  expect(cleanMerchant("SWIGGY LIMITED")).toBe("Swiggy");
  expect(cleanMerchant("Britto's")).toBe("Britto's");
  expect(cleanMerchant("  ")).toBeNull();
});
