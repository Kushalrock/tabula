// spec/cases/syncpayload.json against the TypeScript copy. app/test/syncpayload_spec_test.dart runs the same
// cases against app/lib/shared/syncpayload.dart. (Regenerate expectations: bun scripts/gen-syncpayload-cases.ts.)

import { describe, expect, test } from "bun:test";
import cases from "../../spec/cases/syncpayload.json";
import { applySync, billItem, iouItem, decodeSync, encodeSync, encodeSyncPlain, payloadFromLink, syncId, type SyncBooks, type SyncPayload } from "./syncpayload.ts";

type Any = any;
const clean = (v: unknown) => JSON.parse(JSON.stringify(v, (_k, x) => (x === null || x === undefined ? undefined : x)));

describe("syncpayload codec", () => {
  for (const c of cases.codec as Any[]) {
    test(c.about, async () => {
      expect(await decodeSync(c.encoded)).toEqual(c.payload);
      expect(await decodeSync(c.plain)).toEqual(c.payload);
      expect(await decodeSync(await encodeSync(c.payload as SyncPayload))).toEqual(c.payload);
      expect(encodeSyncPlain(c.payload as SyncPayload)).toBe(c.plain);
      expect(await decodeSync(`Dinner https://tabula.example.com/s#${c.encoded}`)).toEqual(c.payload);
    });
  }
  test("not a payload", async () => {
    expect(await decodeSync("hello")).toBeNull();
    expect(await decodeSync("")).toBeNull();
  });
});

describe("syncpayload links", () => {
  for (const c of cases.links as Any[]) test(c.text, () => expect(payloadFromLink(c.text)).toBe(c.payload));
  test("ids flip both ways", () => {
    expect(syncId("e1")).toBe("m_e1");
    expect(syncId("m_e1")).toBe("e1");
  });
});

describe("syncpayload build", () => {
  for (const c of cases.build as Any[]) test(c.about, () => expect(clean(billItem(c.entry, c.shares, c.people, c.me, c.tripName))).toEqual(c.expect));
  for (const c of cases.iouBuild as Any[]) test(c.about, () => expect(clean(iouItem(c.iou, c.person, c.tripName))).toEqual(c.expect));
});

describe("syncpayload apply", () => {
  for (const c of cases.apply as Any[]) {
    test(c.about, () => {
      let k = 0;
      const got = applySync(c.payload as SyncPayload, c.books as SyncBooks, { ...c.options, newId: () => `new${++k}` });
      expect(clean(got)).toEqual(c.expect);
    });
  }
});
