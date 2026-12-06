// Planning reports computed on the server from the shared maths (shared/src). The website computes the
// same things locally; the phone asks here and caches the answer for offline viewing.

import { Hono } from "hono";
import {
  balances, cardSummary, comingUp, detectSubscriptions, freeToSpend, position, fyStart, groupNet, insights, lateSources,
  localToday, monthEnd, monthReport, monthStart, simplify, statement, totals, tripSummary, type FreeData, type PlanData,
} from "@tabula/shared";
import type { Env } from "./app.ts";
import { loadAll, type AllRecords } from "./records.ts";
import { rateFor } from "./jobs.ts";

/** Maps become plain objects in JSON. */
function plain(v: unknown): unknown {
  if (v instanceof Map) return Object.fromEntries([...v].map(([k, x]) => [k, plain(x)]));
  if (Array.isArray(v)) return v.map(plain);
  if (v && typeof v === "object") return Object.fromEntries(Object.entries(v).map(([k, x]) => [k, plain(x)]));
  return v;
}

export function planData(r: AllRecords): PlanData | null {
  const settings = r.settings.find((s) => s.id === "main");
  if (!settings) return null;
  return {
    settings, accounts: r.account, entries: r.entry, shares: r.share, planned: r.planned, sources: r.source,
    subscriptions: r.subscription, owed: r.owed, investments: r.investment, ious: r.iou, categories: r.category,
    lineup: r.lineup_item,
  };
}

export function freeData(r: AllRecords, baseCurrency: string): FreeData {
  return {
    baseCurrency, accounts: r.account, entries: r.entry, shares: r.share, ious: r.iou, sources: r.source, planned: r.planned,
    lineup: r.lineup_item, owed: r.owed, investments: r.investment, plans: r.month_plan, goals: r.goal, people: r.person,
  };
}

export function reportRoutes() {
  const r = new Hono<Env>();

  /** 1 `quote` = rate base, on or before `date`. Null until the daily fetch has run. */
  r.get("/rates", async (c) => {
    const base = c.req.query("base") ?? "INR";
    const quote = c.req.query("quote") ?? "USD";
    return c.json({ base, quote, rate: await rateFor(base, quote, c.req.query("date") ?? localToday()) });
  });

  r.get("/reports/:name", async (c) => {
    const today = c.req.query("today") ?? localToday();
    const all = await loadAll(c.get("user").id);
    const name = c.req.param("name");
    // Friends work before setup (a friend may only ever see what others shared).
    if (name === "friends") {
      return c.json(plain({ balances: balances(all.entry, all.share, all.iou), net: groupNet(all.entry, all.share), payments: simplify(groupNet(all.entry, all.share)) }));
    }
    const d = planData(all);
    if (!d) return c.json({ error: "Finish setting up first." }, 400);
    const q = (k: string) => c.req.query(k);
    switch (name) {
      case "home": {
        const fd = freeData(all, d.settings.base_currency);
        return c.json(plain({
          today,
          month: totals(d, monthStart(today), today),
          free: freeToSpend(fd, today),
          report: monthReport(fd, today.slice(0, 7), today),
          comingUp: comingUp(d, today, 7),
          late: lateSources(d, today),
          friends: balances(all.entry, all.share, all.iou),
        }));
      }
      case "position":
        return c.json(plain(position({ ...freeData(all, d.settings.base_currency) }, today)));
      case "free":
        return c.json(plain(freeToSpend(freeData(all, d.settings.base_currency), today)));
      case "month":
        return c.json(plain(monthReport(freeData(all, d.settings.base_currency), q("month") ?? today.slice(0, 7), today)));
      case "coming-up":
        return c.json(plain(comingUp(d, today, Number(q("days") ?? 30))));
      case "insights": {
        const from = q("from") ?? monthStart(today);
        const to = q("to") ?? monthEnd(today);
        const fd = freeData(all, d.settings.base_currency);
        return c.json(plain({ ...insights(d, from, to, today), free: freeToSpend(fd, today), report: monthReport(fd, from.slice(0, 7), today), fyStart: fyStart(today, d.settings.fy_start_month) }));
      }
      case "friends":
        return c.json(plain({ balances: balances(all.entry, all.share, all.iou), net: groupNet(all.entry, all.share), payments: simplify(groupNet(all.entry, all.share)) }));
      case "trip": {
        const ev = all.event.find((e) => e.id === q("id"));
        if (!ev) return c.json({ error: "Not found" }, 404);
        return c.json(plain({ ...tripSummary(ev, all.entry, all.share, all.person, all.category, { leaveOutPersonal: q("leaveOutPersonal") === "1" }), balances: balances(all.entry, all.share, all.iou, ev.id) }));
      }
      case "card": {
        const card = all.account.find((a) => a.id === q("id"));
        if (!card) return c.json({ error: "Not found" }, 404);
        return c.json(plain(cardSummary(card, all.entry, all.owed, today)));
      }
      case "subscriptions":
        return c.json(plain({ candidates: detectSubscriptions(all.entry, all.subscription) }));
      case "statement":
        return c.json(plain(statement(d, {
          from: q("from") ?? fyStart(today, d.settings.fy_start_month),
          to: q("to") ?? today,
          direction: (q("direction") as "both" | "income" | "expense") ?? "both",
          sourceId: q("source") || undefined,
          categoryId: q("category") || undefined,
          tag: q("tag") || undefined,
          accountId: q("account") || undefined,
        })));
      default:
        return c.json({ error: "Unknown report" }, 404);
    }
  });

  return r;
}
