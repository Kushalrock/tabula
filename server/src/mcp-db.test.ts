import { expect, test } from "bun:test";
import { newId } from "@tabula/shared";
import { createApp } from "./app.ts";
import { client, migrate } from "./db.ts";
import { createMcpHandler } from "./mcp.ts";
import { serverWrite } from "./sync.ts";
import { changePassword, createSession, createUser, hashToken, removeUser, resetPassword } from "./users.ts";

const postgresUp = await client`SELECT 1`.then(() => true, () => false);

test.if(postgresUp)("MCP Dashboard keys are isolated, summary-only, and revocable", async () => {
  await migrate();
  const suffix = newId().toLowerCase();
  const ownerEmail = `mcp-a-${suffix}@test.local`;
  const otherEmail = `mcp-b-${suffix}@test.local`;
  const previous = process.env.TABULA_MCP_ENABLED;
  const app = createApp();

  function web(token: string, path = "/mcp/keys", method = "GET", label?: string) {
    return app.request("/api" + path, {
      method,
      headers: { authorization: `Bearer ${token}`, "content-type": "application/json" },
      ...(label ? { body: JSON.stringify({ label, userId: "ignored" }) } : {}),
    });
  }
  const mcp = createMcpHandler();
  function call(key: string) {
    return mcp(new Request("http://localhost/mcp", {
      method: "POST",
      headers: { authorization: `Bearer ${key}`, "content-type": "application/json", "mcp-protocol-version": "2025-11-25" },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name: "get_overview" } }),
    }));
  }

  try {
    const { user: owner } = await createUser(ownerEmail);
    const { user: other } = await createUser(otherEmail);
    await changePassword(owner.id, "a long test password");
    await changePassword(other.id, "another long test password");
    const { token } = await createSession(owner.id, "Test", "web");
    const { token: otherToken } = await createSession(other.id, "Test", "web");
    await serverWrite(owner.id, [
      { entity: "settings", record: { id: "main", base_currency: "INR", grouping: "indian", fy_start_month: 4, onboarded: true } },
      { entity: "account", record: { id: newId(), name: "Private label", kind: "bank", currency: "INR", opening_balance: 120_000, archived: false, sort: 0 } },
    ]);

    delete process.env.TABULA_MCP_ENABLED;
    expect(await (await web(token)).json()).toEqual({ enabled: false, keys: [] });
    expect((await web(token, "/mcp/keys", "POST", "Dashboard")).status).toBe(403);
    process.env.TABULA_MCP_ENABLED = "true";

    async function create() {
      const response = await web(token, "/mcp/keys", "POST", "Dashboard");
      expect(response.status).toBe(201);
      expect(response.headers.get("cache-control")).toBe("no-store");
      return await response.json() as { key: { id: string }; token: string };
    }
    const first = await create();
    const [stored] = await client`SELECT user_id, token_hash FROM mcp_keys WHERE id = ${first.key.id}`;
    expect(stored).toMatchObject({ user_id: owner.id, token_hash: hashToken(first.token) });
    expect(await (await web(otherToken)).json()).toEqual({ enabled: true, keys: [] });
    expect((await web(otherToken, `/mcp/keys/${first.key.id}`, "DELETE")).status).toBe(404);
    expect((await web(first.token)).status).toBe(401);
    expect((await call(token)).status).toBe(401);

    const report = await (await call(first.token)).json();
    expect(report).toMatchObject({ result: { structuredContent: { status: "ok", currency: "INR", free_to_spend: 120_000 } } });
    expect(JSON.stringify(report)).not.toContain("Private label");
    const listing = await web(token);
    const listed = await listing.text();
    expect(listed).not.toContain(first.token);
    expect(listed).not.toContain(stored.token_hash);
    expect(JSON.parse(listed).keys[0]).toMatchObject({ label: "Dashboard", last_used_at: expect.any(String) });

    expect((await web(token, `/mcp/keys/${first.key.id}`, "DELETE")).status).toBe(200);
    expect((await call(first.token)).status).toBe(401);
    const second = await create();
    await resetPassword(ownerEmail);
    expect((await call(second.token)).status).toBe(401);
    const [remaining] = await client`SELECT id FROM mcp_keys WHERE user_id = ${owner.id}`;
    expect(remaining).toBeUndefined();
  } finally {
    if (previous === undefined) delete process.env.TABULA_MCP_ENABLED;
    else process.env.TABULA_MCP_ENABLED = previous;
    await removeUser(ownerEmail);
    await removeUser(otherEmail);
  }
});
