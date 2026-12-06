// Runs spec/cases/inbound.json against the server's reader. The phone runs the same file against its Dart
// copy (app/test/inbound_spec_test.dart).

import { describe, expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import cases from "../../../spec/cases/inbound.json";
import { DART_RULES, dartRules } from "./gen-dart.ts";
import { readMessage, type RawMessage, type ReadContext } from "./read.ts";
import { cleanMerchant, parseMessage } from "./rules.ts";

type Any = any;

describe("inbound parse", () => {
  for (const c of cases.parse as Any[]) test(c.about, () => expect(parseMessage(c.source, c.sender, c.text)).toEqual(c.expect));
});

test("inbound clean_merchant", () => {
  for (const [raw, out] of cases.clean_merchant as [string, string | null][]) expect(cleanMerchant(raw)).toBe(out);
});

describe("inbound detect", () => {
  for (const c of cases.detect as Any[]) test(c.about, () => expect(readMessage(c.message as RawMessage, c.context as ReadContext)).toEqual(c.expect));
});

test("the phone's copy of rules/*.json is up to date (bun run gen)", () => {
  expect(readFileSync(DART_RULES, "utf8").replace(/\r\n/g, "\n")).toBe(dartRules());
});
