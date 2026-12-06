// Optional assistant through OpenRouter with each user's own key (encrypted, server only). It sees
// totals only unless the user widens it. Insights and Free to spend never depend on it.

import { Hono } from "hono";
import { insights, localToday, monthEnd, monthStart, freeToSpend, monthReport, comingUp, formatMoney } from "@tabula/shared";
import type { Env } from "./app.ts";
import { client as sql } from "./db.ts";
import { decrypt, encrypt, hasSecretKey } from "./crypto.ts";
import { loadAll, type AllRecords } from "./records.ts";
import { freeData, planData } from "./reports.ts";

export let openRouterFetch: typeof fetch = fetch;
export function setOpenRouterFetch(f: typeof fetch) {
  openRouterFetch = f;
}

/** OpenRouter model slug; the user can set any model in Settings › Assistant. */
const DEFAULT_MODEL = process.env.ASSISTANT_DEFAULT_MODEL ?? "anthropic/claude-sonnet-5.5";

async function getKey(userId: string): Promise<string | null> {
  const [r] = await sql`SELECT value FROM user_secrets WHERE user_id = ${userId} AND name = 'openrouter'`;
  return r ? decrypt(r.value as string) : null;
}

export type Scope = "totals" | "merchants" | "everything";
const SCOPES: Scope[] = ["totals", "merchants", "everything"];

/**
 * What the assistant may see: totals, + merchants, or everything. The saved level is the default;
 * a single chat may pass its own level (when you want to talk about your things in detail).
 */
export function assistantContext(all: AllRecords, today: string, override?: Scope): string {
  const d = planData(all);
  if (!d) return "The user has not finished setting up.";
  const base = d.settings.base_currency;
  const money = (v: number) => formatMoney(v, base, { grouping: d.settings.grouping, minor: "never" });
  const scope = override ?? d.settings.assistant_scope ?? "totals";
  const ins = insights(d, monthStart(today), monthEnd(today));
  const fd = freeData(all, base);
  const free = freeToSpend(fd, today);
  const rep = monthReport(fd, today.slice(0, 7), today);
  const cu = comingUp(d, today, 30);
  const catName = (id: string) => all.category.find((c) => c.id === id)?.name ?? "Uncategorised";
  const lines = [
    `Today is ${today}. Base currency ${base}.`,
    `This month: spent ${money(ins.spent)}, came in ${money(ins.earned)}, kept ${money(ins.kept)}.`,
    `By category: ${ins.categories.slice(0, 10).map((c) => `${catName(c.id)} ${money(c.total)} (usual ${money(c.usual)})`).join("; ")}.`,
    `Free to spend till ${free.monthEnd}: ${money(free.free)} (about ${money(free.perDay)} a day). In accounts ${money(free.inAccounts)}, still coming ${money(free.comingTotal)}, minimums ${money(free.minimums)}, Lineup ${money(free.lineupTotal)}, must-pay ${money(free.mustTotal)}, planned ${money(free.plannedTotal)}, goals ${money(free.goalsTotal)}.`,
    `This month: gone ${money(rep.gone)}, debt down ${money(rep.debtDown)}, built ${money(rep.built)}, lent ${money(rep.lent)}.`,
    `Next 30 days: lowest balance ${money(cu.lowest.balance)} on ${cu.lowest.date}; ${cu.items.length} planned items.`,
  ];
  if (scope !== "totals") {
    const merchants = new Map<string, number>();
    for (const e of all.entry) if (e.date >= monthStart(today) && e.merchant) merchants.set(e.merchant, (merchants.get(e.merchant) ?? 0) + e.base_amount);
    lines.push(`Top merchants this month: ${[...merchants].sort((a, b) => b[1] - a[1]).slice(0, 15).map(([m, v]) => `${m} ${money(v)}`).join("; ")}.`);
    lines.push(`Lineup: ${all.lineup_item.filter((l) => !l.deleted && l.active).map((l) => `${l.name} ${money(l.usual_amount)} every ${l.usual_days} days, next ${l.ends_on}`).join("; ") || "none"}.`);
  }
  if (scope === "everything") {
    const recent = all.entry.filter((e) => e.date >= monthStart(today)).sort((a, b) => (a.date < b.date ? 1 : -1)).slice(0, 80);
    lines.push(`Entries this month:\n${recent.map((e) => `${e.date} ${e.kind} ${money(e.base_amount)} ${e.merchant ?? e.note} [${catName(e.category_id ?? "")}]`).join("\n")}`);
  }
  return lines.join("\n");
}

const SYSTEM = `You are the assistant inside Tabula, a private money ledger. Be brief and plain: short sentences, no jargon
("kept", not "net profit"; "free to spend", not "free cash flow"), no exclamation marks. Use the figures given; never invent
numbers. When asked to draft a message (e.g. a payment reminder to a client), write it ready to send. You cannot change data.`;

export function assistantRoutes() {
  const r = new Hono<Env>();

  r.get("/assistant", async (c) => {
    const [row] = await sql`SELECT updated_at FROM user_secrets WHERE user_id = ${c.get("user").id} AND name = 'openrouter'`;
    return c.json({ available: hasSecretKey(), has_key: Boolean(row) });
  });

  r.put("/assistant/key", async (c) => {
    if (!hasSecretKey()) return c.json({ error: "The server has no SECRET_KEY, so it can't store keys." }, 400);
    const body = await c.req.json().catch(() => ({}));
    const key = String(body.key ?? "").trim();
    if (!key) {
      await sql`DELETE FROM user_secrets WHERE user_id = ${c.get("user").id} AND name = 'openrouter'`;
      return c.json({ ok: true, has_key: false });
    }
    await sql`
      INSERT INTO user_secrets (user_id, name, value) VALUES (${c.get("user").id}, 'openrouter', ${await encrypt(key)})
      ON CONFLICT (user_id, name) DO UPDATE SET value = excluded.value, updated_at = now()`;
    return c.json({ ok: true, has_key: true });
  });

  r.post("/assistant/chat", async (c) => {
    const userId = c.get("user").id;
    const all = await loadAll(userId);
    const settings = all.settings.find((s) => s.id === "main");
    if (!settings?.assistant_on) return c.json({ error: "The assistant is off. Turn it on in Settings." }, 400);
    const key = await getKey(userId);
    if (!key) return c.json({ error: "Add your OpenRouter key in Settings › Assistant." }, 400);
    const body = await c.req.json().catch(() => ({}));
    const history = (Array.isArray(body.messages) ? body.messages : [])
      .filter((m: { role?: string; content?: string }) => (m.role === "user" || m.role === "assistant") && typeof m.content === "string")
      .slice(-20)
      .map((m: { role: string; content: string }) => ({ role: m.role, content: m.content.slice(0, 4000) }));
    if (!history.length) return c.json({ error: "Say something first." }, 400);
    const today = localToday();
    const res = await openRouterFetch("https://openrouter.ai/api/v1/chat/completions", {
      method: "POST",
      headers: { authorization: `Bearer ${key}`, "content-type": "application/json", "x-title": "Tabula" },
      body: JSON.stringify({
        model: settings.assistant_model || DEFAULT_MODEL,
        messages: [{ role: "system", content: `${SYSTEM}\n\nThe user's figures:\n${assistantContext(all, today, SCOPES.includes(body.scope) ? body.scope : undefined)}` }, ...history],
        max_tokens: 800,
      }),
    });
    const out = (await res.json().catch(() => ({}))) as { choices?: { message?: { content?: string } }[]; error?: { message?: string } };
    if (!res.ok) return c.json({ error: out.error?.message ?? `OpenRouter said ${res.status}` }, 502);
    return c.json({ reply: out.choices?.[0]?.message?.content ?? "" });
  });

  return r;
}
