// Runs the shared cases in spec/cases against the TypeScript copies. The Flutter app runs the same files.

import { describe, expect, test } from "bun:test";
import money from "../../spec/cases/money.json";
import quick from "../../spec/cases/quickadd.json";
import { formatMoney, parseAmount, type FormatOptions } from "./money.ts";
import { parseQuickAdd, type QuickAddContext } from "./quickadd.ts";

describe("money.format", () => {
  for (const c of money.format) {
    test(`${c.amount} ${c.currency} ${JSON.stringify(c.opts)}`, () => {
      expect(formatMoney(c.amount, c.currency, c.opts as FormatOptions)).toBe(c.expect);
    });
  }
});

describe("money.parse", () => {
  for (const c of money.parse) {
    test(`${c.text} ${c.currency}`, () => expect(parseAmount(c.text, c.currency)).toBe(c.expect));
  }
});

function pick(r: Record<string, unknown>, keys: string[]) {
  return Object.fromEntries(keys.map((k) => [k, k === "parsed" ? [...(r[k] as string[])].sort() : r[k]]));
}
function expected(e: Record<string, unknown>) {
  return Object.fromEntries(Object.entries(e).map(([k, v]) => [k, k === "parsed" ? [...(v as string[])].sort() : v]));
}

describe("quickadd", () => {
  const ctx = quick.context as QuickAddContext;
  for (const c of quick.cases) {
    test(c.input, () => {
      const r = parseQuickAdd(c.input, ctx) as unknown as Record<string, unknown>;
      expect(pick(r, Object.keys(c.expect))).toEqual(expected(c.expect));
    });
  }
  for (const c of quick.contextOverrides) {
    test(`${c.input} (${c.about})`, () => {
      const r = parseQuickAdd(c.input, { ...ctx, ...c.override } as QuickAddContext) as unknown as Record<string, unknown>;
      expect(pick(r, Object.keys(c.expect))).toEqual(expected(c.expect));
    });
  }
});
