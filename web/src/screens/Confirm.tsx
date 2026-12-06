// To confirm: payments found in SMS and notifications. Was this you?

import { useMemo, useState } from "react";
import type { Detection } from "@tabula/schema";
import { useAll } from "../store.ts";
import { shortDate, useMoney } from "../format.ts";
import { parseAmount } from "@tabula/shared";
import { FOR_NAMES, linkTargets, type ForKind } from "../links.ts";
import { acceptDetection, alreadyRecorded, dismissDetection, linkDetection } from "../detections.ts";

const SOURCE: Record<Detection["source"], string> = { email: "Email", sms: "SMS", notification: "Notification", statement: "Statement" };
const KIND: Record<string, string> = { transfer: "Transfer between your accounts", card_payment: "Card bill payment", refund: "Refund", settlement: "A friend settling up" };

export function usePending(): Detection[] {
  const all = useAll("detection");
  return useMemo(() => all.filter((d) => d.status === "pending").sort((a, b) => (a.date < b.date ? 1 : -1)), [all]);
}

export function Confirm() {
  const pending = usePending();
  return (
    <>
      <h1 className="title">To confirm</h1>
      <p className="sentence" style={{ fontSize: 24 }}>
        {pending.length === 0 ? "Nothing waiting." : `${pending.length} ${pending.length === 1 ? "payment" : "payments"} found. Was this you?`}
      </p>
      {pending.length === 0 && <p className="quiet">Payments read from your phone's SMS and notifications show up here.</p>}
      <div className="rows">{pending.map((d) => <Card key={d.id} d={d} />)}</div>
    </>
  );
}

function Card({ d }: { d: Detection }) {
  const accounts = useAll("account");
  const entries = useAll("entry");
  const categories = useAll("category").filter((c) => !c.archived && c.direction === d.direction);
  const money = useMoney();
  const [name, setName] = useState(d.merchant ?? "");
  const [cat, setCat] = useState<string | undefined>(undefined);
  const acc = accounts.find((a) => a.id === d.account_id);
  const to = accounts.find((a) => a.id === d.to_account_id);
  const match = d.match_entry_id ? entries.find((e) => e.id === d.match_entry_id && !e.deleted) : undefined;
  const moving = d.suggested_kind === "transfer" || d.suggested_kind === "card_payment";
  // Link to… (Lineup, a loan, an investment, a goal, planned): same effects as paying from Lineup.
  const lineupItems = useAll("lineup_item");
  const owedItems = useAll("owed");
  const investments = useAll("investment");
  const targets = useMemo(() => (moving ? [] : linkTargets(d.direction)), [moving, d.direction, lineupItems, owedItems, investments]);
  const [link, setLink] = useState("");
  const [linkKind, linkId] = (link ? link.split(":") : ["", ""]) as [ForKind | "", string];
  const owed = linkKind === "owed" ? owedItems.find((o) => o.id === linkId) : undefined;
  const inv = linkKind === "investment" ? investments.find((v) => v.id === linkId) : undefined;
  const item = linkKind === "lineup" ? lineupItems.find((i) => i.id === linkId) : undefined;
  const per = owed?.must_amount || (inv?.mode === "fixed" ? inv.amount : 0);
  const guess = per > 0 ? Math.min(24, Math.max(1, Math.floor(d.amount / per))) : 1;
  const [covers, setCovers] = useState<number | null>(null);
  const [leftNow, setLeftNow] = useState("");
  const [newPrice, setNewPrice] = useState(false);
  const n = covers ?? guess;
  const accept = () => acceptDetection(d, {
    name, categoryId: cat === undefined ? undefined : cat || null,
    link: linkKind && linkId ? { kind: linkKind, id: linkId, choice: { covers: n, newPrice, leftNow: leftNow.trim() ? parseAmount(leftNow.trim(), d.currency) : null } } : undefined,
  });
  return (
    <div style={{ padding: "16px 0", borderBottom: "1px solid var(--rule)" }}>
      <div className="row" style={{ border: 0, padding: 0 }}>
        <span className="date">{shortDate(d.date)}</span>
        <div>
          <div className="name">{moving && to ? `${acc?.name ?? "?"} → ${to.name}` : (d.merchant ?? "Unknown payee")}</div>
          <div className="meta">{[d.suggested_kind ? KIND[d.suggested_kind] : null, SOURCE[d.source], d.source_account, acc ? acc.name : d.last4 ? `··${d.last4}` : null].filter(Boolean).join(" · ")}</div>
        </div>
        <span className={`amt${d.direction === "income" && !moving ? " in" : moving ? " quiet" : ""}`}>{money(d.amount, d.currency, { sign: d.direction === "income" && !moving ? "in" : "never" })}</span>
      </div>
      <p className="quiet" style={{ margin: "8px 0 10px 78px", fontSize: 13 }}>{d.snippet}</p>
      {!moving && (
        <div style={{ display: "flex", gap: 8, flexWrap: "wrap", margin: "0 0 10px 78px" }}>
          <input className="input" style={{ height: 38 }} value={name} onChange={(e) => setName(e.target.value)} aria-label="Name" />
          <select className="input" style={{ height: 38 }} value={cat ?? d.category_id ?? ""} onChange={(e) => setCat(e.target.value)} aria-label="Category">
            <option value="">Guess category</option>{categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
          </select>
        </div>
      )}
      {!moving && !match && targets.length > 0 && (
        <div style={{ margin: "0 0 10px 78px" }}>
          <select className="input" style={{ height: 38 }} value={link} onChange={(e) => { setLink(e.target.value); setCovers(null); }} aria-label="Link to">
            <option value="">{d.direction === "income" ? "Link to… (optional)" : "Pays towards… (optional)"}</option>
            {(["lineup", "owed", "investment", "goal", "planned"] as ForKind[]).map((k) => {
              const list = targets.filter((t) => t.kind === k);
              return list.length ? <optgroup key={k} label={FOR_NAMES[k]}>{list.map((t) => <option key={t.id} value={`${k}:${t.id}`}>{t.name}</option>)}</optgroup> : null;
            })}
          </select>
          {per > 0 && (
            <div style={{ display: "flex", gap: 8, alignItems: "center", marginTop: 8, flexWrap: "wrap" }}>
              <span className="quiet" style={{ fontSize: 13 }}>{owed?.kind === "emi" ? "Covers EMIs" : "Covers months"}</span>
              <div className="seg" role="group">
                {[...new Set([1, 2, 3, 12, guess])].sort((a, b) => a - b).map((k) => <button key={k} aria-pressed={n === k} onClick={() => setCovers(k)}>{k}</button>)}
              </div>
            </div>
          )}
          {owed?.kind === "open" && (
            <input className="input mono" style={{ height: 38, marginTop: 8 }} value={leftNow} onChange={(e) => setLeftNow(e.target.value)} placeholder="How much is left now? (optional)" aria-label="Left now" />
          )}
          {item && d.amount !== item.usual_amount && (
            <div className="seg" role="group" style={{ marginTop: 8 }}>
              <button aria-pressed={newPrice} onClick={() => setNewPrice(true)}>New price from now on</button>
              <button aria-pressed={!newPrice} onClick={() => setNewPrice(false)}>Just this once</button>
            </div>
          )}
        </div>
      )}
      {match && <p style={{ margin: "0 0 10px 78px", fontSize: 13 }}>Looks like “{match.note || match.merchant || "an entry"}” on {shortDate(match.date)}, already written down.</p>}
      <div style={{ display: "flex", gap: 8, flexWrap: "wrap", marginLeft: 78 }}>
        {match ? (
          <>
            <button className="btn small primary" onClick={() => linkDetection(d, match.id)}>Same payment</button>
            <button className="btn small" onClick={accept}>Add as new</button>
          </>
        ) : <button className="btn small primary" onClick={accept}>Yes, add it</button>}
        {!match && <button className="btn small" title="It's in the ledger already (for example a Lineup item that charged itself)" onClick={() => alreadyRecorded(d)}>Already recorded</button>}
        <button className="btn small" onClick={() => dismissDetection(d)}>Not mine</button>
      </div>
    </div>
  );
}
