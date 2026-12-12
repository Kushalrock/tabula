import { expect, test } from "bun:test";
import { ENTITY_NAMES, type Account, type Planned, type Settings } from "@tabula/schema";
import { createMcpHandler } from "./mcp.ts";
import { buildMcpReport } from "./mcp-reports.ts";
import type { AllRecords } from "./records.ts";

function ledger(): AllRecords {
  const records = Object.fromEntries(ENTITY_NAMES.map((name) => [name, []])) as unknown as AllRecords;
  const record = { updated_at: "0000000000000:0000:test", deleted: false };
  records.settings.push({ ...record, id: "main", base_currency: "INR", mode: "full" } as Settings);
  records.account.push({
    ...record, id: "private-id", kind: "bank", name: "Private account name",
    currency: "INR", opening_balance: 100_000, min_balance: 10_000, archived: false, sort: 0,
  } as Account);
  records.planned.push({
    ...record, id: "private-bill-id", name: "Private bill name", currency: "INR",
    date: "2026-12-16", repeat: "none", direction: "expense", amount: 20_000, active: true,
  } as Planned);
  return records;
}

const now = new Date("2026-12-12T12:00:00Z");

test("overview totals match detailed reports and exclude identifying labels", () => {
  const records = ledger();
  const overview = buildMcpReport(records, "get_overview", {}, now);
  const free = buildMcpReport(records, "get_free_to_spend", {}, now);
  const upcoming = buildMcpReport(records, "get_upcoming", {}, now);
  expect(overview).toMatchObject({
    status: "ok", currency: "INR", amount_unit: "minor", free_to_spend: 70_000,
    upcoming: { outgoing_count: 1, outgoing_amount: 20_000 },
  });
  expect(free).toMatchObject({ free_to_spend: 70_000, breakdown: { minimum_balances: 10_000, planned: 20_000 } });
  expect(upcoming).toMatchObject({ outgoing_count: 1, outgoing_amount: 20_000 });
  expect(JSON.stringify([overview, free, upcoming])).not.toMatch(/Private|private-id|private-bill-id/);
});

test("setup required is represented separately from a zero amount", () => {
  const records = ledger();
  records.settings = [];
  expect(buildMcpReport(records, "get_overview", {}, now)).toMatchObject({ status: "setup_required" });
});

test("MCP requires a key, rejects browser origins, and uses the key's user", async () => {
  let reads = 0;
  const handler = createMcpHandler(async (header) => header === "Bearer test-key" ? "ledger-owner" : null,
    async (user, name, args) => {
      expect(user).toBe("ledger-owner");
      reads++;
      return buildMcpReport(ledger(), name, args, now);
    });
  const request = (method: string, params: object, headers: Record<string, string> = {}, path = "/mcp") =>
    handler(new Request("http://localhost:8789" + path, {
      method: "POST",
      headers: { "content-type": "application/json", ...headers },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method, params }),
    }));
  const auth = { authorization: "Bearer test-key" };
  const tool = { name: "get_overview" };
  expect((await request("tools/call", tool)).status).toBe(401);
  expect((await request("tools/call", tool, { ...auth, origin: "https://example.com" })).status).toBe(403);
  expect((await request("tools/call", tool, auth, "/api/sync/pull")).status).toBe(404);
  const init = await request("initialize", { protocolVersion: "2025-11-25" }, auth);
  expect(await init.json()).toMatchObject({ result: { protocolVersion: "2025-11-25" } });
  const list = await request("tools/list", {}, auth);
  expect((await list.json() as { result: { tools: unknown[] } }).result.tools).toHaveLength(5);
  const invalid = await request("tools/call", { ...tool, arguments: { userId: "another-user" } }, auth);
  expect(await invalid.json()).toMatchObject({ error: { code: -32602 } });
  expect(reads).toBe(0);
  const valid = await request("tools/call", tool, auth);
  expect(valid.headers.get("cache-control")).toBe("no-store");
  expect(await valid.json()).toMatchObject({ result: { structuredContent: { free_to_spend: 70_000 } } });
  expect(reads).toBe(1);
});
