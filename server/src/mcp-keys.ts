import { Hono } from "hono";
import type { Env } from "./app.ts";
import { newId } from "@tabula/shared";
import { client as sql } from "./db.ts";
import { findUser, hashToken } from "./users.ts";

export async function authenticateMcpKey(header: string | null): Promise<string | null> {
  const match = /^Bearer (tabula_mcp_[A-Za-z0-9_-]{43})$/i.exec(header ?? "");
  if (!match) return null;
  const [key] = await sql`
    UPDATE mcp_keys AS k SET last_used_at = NOW()
    FROM users AS u
    WHERE k.token_hash = ${hashToken(match[1]!)} AND k.user_id = u.id AND NOT u.must_change_password
    RETURNING k.user_id
  `;
  return key?.user_id ?? null;
}

export const mcpEnabled = () => process.env.TABULA_MCP_ENABLED === "true";

async function createKey(userId: string, label: string) {
  const token = "tabula_mcp_" + Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString("base64url");
  const id = newId();
  const [key] = await sql`INSERT INTO mcp_keys (id, user_id, label, token_hash)
    VALUES (${id}, ${userId}, ${label}, ${hashToken(token)})
    RETURNING id, label, created_at, last_used_at`;
  return { key, token };
}

const listKeys = (userId: string) =>
  sql`SELECT id, label, created_at, last_used_at FROM mcp_keys WHERE user_id = ${userId} ORDER BY created_at`;

async function revokeKey(userId: string, id: string) {
  const [key] = await sql`DELETE FROM mcp_keys WHERE id = ${id} AND user_id = ${userId} RETURNING id`;
  return Boolean(key);
}

export function mcpKeyRoutes() {
  const routes = new Hono<Env>();
  routes.use("/mcp/keys", async (c, next) => {
    c.header("Cache-Control", "no-store");
    await next();
  });
  routes.get("/mcp/keys", async (c) =>
    c.json({ enabled: mcpEnabled(), keys: await listKeys(c.get("user").id) }));
  routes.post("/mcp/keys", async (c) => {
    if (!mcpEnabled()) return c.json({ error: "MCP is disabled on this server." }, 403);
    const body = await c.req.json().catch(() => null);
    const label = typeof body?.label === "string" ? body.label.trim() : "";
    if (!label || label.length > 100) return c.json({ error: "Use a name of 1–100 characters." }, 400);
    return c.json(await createKey(c.get("user").id, label), 201);
  });
  routes.delete("/mcp/keys/:id", async (c) => {
    const revoked = await revokeKey(c.get("user").id, c.req.param("id"));
    return revoked ? c.json({ ok: true }) : c.json({ error: "Key not found." }, 404);
  });
  return routes;
}

export const mcpUsage = `  tabula mcp create-key <email> <label>  Create a summary key and print it once
  tabula mcp list-keys <email>           List key IDs, labels, and usage timestamps
  tabula mcp revoke-key <email> <id>     Revoke a summary key`;

export async function manageMcpKeys(command: string, email: string, value: string): Promise<number> {
  const user = await findUser(email);
  if (!user) { console.error("Account not found."); return 1; }

  switch (command) {
    case "create-key": {
      const label = value.trim();
      if (!label || label.length > 100 || user.must_change_password) {
        console.error("Use a label of 1–100 characters and finish changing the account’s starting password.");
        return 1;
      }
      const { key, token } = await createKey(user.id, label);
      console.log(`Key ID: ${key.id}\nAccess key (shown once): ${token}`);
      return 0;
    }
    case "list-keys":
      console.table(await listKeys(user.id));
      return 0;
    case "revoke-key": {
      const key = await revokeKey(user.id, value);
      console.log(key ? "Key revoked." : "Key not found.");
      return key ? 0 : 1;
    }
    default:
      console.error(mcpUsage);
      return 1;
  }
}
