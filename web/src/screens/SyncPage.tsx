// Public page for sync links: https://<host>/s#<payload>. The bill lives in the part after "#", which the
// browser never sends to any server, so this page works without signing in and without any API call.
// Shows the bill read-only, a UPI pay button (when the sender gave a UPI id) and "Open in Tabula".
// Signed in on this server, it also offers "Add to my Tabula" (same rules as the phone: shared/src/syncpayload.ts).

import { useEffect, useMemo, useState } from "react";
import { applySync, decodeSync, findMe, formatMoney, newId, type SyncApplyResult, type SyncBill, type SyncItem, type SyncParty, type SyncPayload } from "@tabula/shared";
import type { EntityName } from "@tabula/schema";
import { api, getToken, type Me } from "../api.ts";
import { store } from "../store.ts";

const money = (v: number, c: string) => formatMoney(v, c, { grouping: c === "INR" ? "indian" : "international", minor: "auto" });
const low = (s?: string | null) => (s ?? "").trim().toLowerCase();

function upiLink(upi: string, name: string, amount: number, note: string): string {
  const q = new URLSearchParams({ pa: upi, pn: name, am: (amount / 100).toFixed(2), cu: "INR", tn: note.slice(0, 50) });
  return `upi://pay?${q.toString()}`;
}

/** What `who` owes the sender over the bills (positive) or is owed (negative), per currency. */
function owedBy(items: SyncItem[], who: SyncParty | null): Record<string, number> {
  const out: Record<string, number> = {};
  if (!who) return out;
  for (const it of items) {
    if (it.k === "i") {
      if (low(it.w.n) !== low(who.n) || it.x) continue;
      // From the sender's side: lent / settle_paid / forgiven → they owe the sender more.
      const sign = it.ik === "lent" || it.ik === "settle_paid" || it.ik === "forgiven" ? 1 : -1;
      out[it.c] = (out[it.c] ?? 0) + sign * it.a;
      continue;
    }
    if (it.x) continue;
    const s = it.sh.find((x) => !x.f && low(x.n) === low(who.n));
    if (s) out[it.c] = (out[it.c] ?? 0) + (s.o - s.p);
  }
  return out;
}

export function SyncPage() {
  const encoded = typeof window === "undefined" ? "" : window.location.hash.slice(1);
  const [payload, setPayload] = useState<SyncPayload | null | undefined>(undefined);
  const [who, setWho] = useState<string | null>(null);
  const [added, setAdded] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const signedIn = !!getToken();

  useEffect(() => {
    void decodeSync(encoded).then(setPayload);
  }, [encoded]);

  const others = useMemo(() => {
    if (!payload) return [] as SyncParty[];
    const seen = new Map<string, SyncParty>();
    for (const it of payload.items) {
      const list = it.k === "i" ? [it.w] : it.sh.filter((s) => !s.f);
      for (const p of list) if (!seen.has(low(p.n))) seen.set(low(p.n), p);
    }
    return [...seen.values()];
  }, [payload]);

  if (payload === undefined) return null;
  if (!payload) {
    return (
      <div className="center-page">
        <div className="card" style={{ maxWidth: 440 }}>
          <h1 className="title">Tabula</h1>
          <p className="quiet">This link is incomplete. Ask your friend to send it again.</p>
        </div>
      </div>
    );
  }

  const from = payload.from.name;
  const me = who ? others.find((o) => o.n === who) ?? null : others.length === 1 ? others[0]! : null;
  const owes = owedBy(payload.items, me);
  const inr = owes.INR ?? 0;
  const bills = payload.items.filter((i): i is SyncBill => i.k !== "i");
  const trip = payload.items.find((i) => i.tr)?.tr;
  const title =
    payload.kind === "delete"
      ? `${from} deleted ${payload.items[0]?.n ?? "a bill"}`
      : payload.items.length === 1
        ? payload.items[0]!.n
        : trip ?? `${payload.items.length} bills from ${from}`;

  const addToMine = async () => {
    setBusy(true);
    setError(null);
    try {
      const meInfo = await api<Me>("/auth/me");
      if (!store.ready) await store.pull();
      const settings = store.all("settings").find((s) => s.id === "main");
      const accounts = store.all("account").filter((a) => !a.archived);
      const books = {
        people: store.raw("person"), entries: store.raw("entry"), shares: store.raw("share"), ious: store.raw("iou"), events: store.raw("event"),
        baseCurrency: settings?.base_currency ?? "INR",
        accountId: settings?.default_account_id ?? accounts.find((a) => a.kind === "cash")?.id ?? accounts[0]?.id ?? null,
      };
      let r: SyncApplyResult = applySync(payload, books, { me: { email: meInfo.email }, meName: who ?? undefined, newId });
      if (r.needMe) {
        const guess = findMe(payload, books.people, { email: meInfo.email });
        if (!guess || guess === "none") {
          setError("Pick which one is you first.");
          return;
        }
        r = applySync(payload, books, { me: { email: meInfo.email }, meName: guess.n, newId });
      }
      const changing = r.items.filter((i) => i.status === "new" || i.status === "update");
      if (!changing.length) {
        setAdded(r.items.some((i) => i.status === "same" || i.status === "older") ? "Already in your Tabula." : "Nothing here for you.");
        return;
      }
      if (r.local.length) await store.write(r.local.map((c) => ({ entity: c.entity as EntityName, record: c.record as never })));
      await store.merge(r.merge.map((c) => ({ entity: c.entity as EntityName, record: c.record as never })));
      setAdded(payload.kind === "delete" ? "Removed from your Tabula." : "Added to your Tabula.");
    } catch {
      setError("Could not reach your Tabula. Try again.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="center-page">
      <div className="card" style={{ maxWidth: 480, width: "100%" }}>
        <p className="label" style={{ margin: 0 }}>From {from} · Tabula</p>
        <h1 className="serif" style={{ fontSize: 34, margin: "6px 0 4px", lineHeight: 1.15 }}>{title}</h1>
        {Object.entries(owes).filter(([, v]) => v !== 0).map(([c, v]) => (
          <p key={c} className="mono" style={{ fontSize: 18, margin: "4px 0" }}>
            {v > 0 ? `${me && others.length > 1 ? `${me.n} owes` : "You owe"} ${from} ${money(v, c)}` : `${from} owes ${me && others.length > 1 ? me.n : "you"} ${money(-v, c)}`}
          </p>
        ))}

        {others.length > 1 && (
          <div style={{ margin: "14px 0" }}>
            <span className="label">Which one is you?</span>
            <div className="chips">
              {others.map((o) => (
                <button key={o.n} className="chip" aria-pressed={me?.n === o.n} style={me?.n === o.n ? { background: "var(--ink)", color: "var(--bg)" } : undefined} onClick={() => setWho(o.n)}>{o.n}</button>
              ))}
            </div>
          </div>
        )}

        <div className="rows" style={{ marginTop: 16 }}>
          {payload.items.map((it) => (
            <div key={it.id} className="row" style={{ display: "block", padding: "12px 0" }}>
              <div style={{ display: "flex", justifyContent: "space-between", gap: 12 }}>
                <span style={it.x ? { textDecoration: "line-through" } : undefined}>{it.n}</span>
                <span className="mono">{money(it.a, it.c)}</span>
              </div>
              <div className="quiet" style={{ fontSize: 13, marginTop: 2 }}>
                {it.d}
                {it.k === "i"
                  ? ` · ${it.ik.replace("_", " ")} with ${it.w.n}`
                  : ` · ${it.sh.filter((s) => s.p > 0).map((s) => `${s.n} paid ${money(s.p, it.c)}`).join(", ") || "nobody paid yet"}`}
              </div>
              {it.k !== "i" && (
                <div className="quiet" style={{ fontSize: 13 }}>{it.sh.map((s) => `${s.n} ${money(s.o, it.c)}`).join(" · ")}</div>
              )}
            </div>
          ))}
        </div>

        <div style={{ display: "flex", flexDirection: "column", gap: 10, marginTop: 22 }}>
          {payload.from.upi && inr > 0 && (
            <a className="btn primary" style={{ display: "flex", alignItems: "center", justifyContent: "center", textDecoration: "none" }}
              href={upiLink(payload.from.upi, from, inr, trip ?? bills[0]?.n ?? "Tabula")}>
              Pay {from} {money(inr, "INR")} by UPI
            </a>
          )}
          <a className="btn" style={{ display: "flex", alignItems: "center", justifyContent: "center", textDecoration: "none", color: "inherit" }} href={`tabula://s#${encoded}`}>
            Open in Tabula
          </a>
          {signedIn && !added && (
            <button className="btn" disabled={busy || (others.length > 1 && !me)} onClick={addToMine}>Add to my Tabula</button>
          )}
          {added && <p className="quiet" role="status" style={{ margin: 0 }}>{added} <a href="/friends">See friends</a></p>}
          {error && <p className="error" role="alert">{error}</p>}
        </div>
        <p className="quiet" style={{ fontSize: 12, marginTop: 20, marginBottom: 0 }}>
          The bill is inside this link; it was not sent to any server.
        </p>
      </div>
    </div>
  );
}
