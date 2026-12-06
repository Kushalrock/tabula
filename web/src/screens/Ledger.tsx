// Ledger desk: search, filters, a tag's In / Out / Made, bulk edit (category, trip, tags), new entry.

import { useMemo, useState } from "react";
import { useAll, store, useSettings } from "../store.ts";
import { isMoneyIn, isSpending, longDate, useMoney } from "../format.ts";
import { EntryRow } from "../EntryRow.tsx";
import { QuickAdd } from "../QuickAdd.tsx";
import { openEntry } from "../ui.tsx";

export function Ledger() {
  const entries = useAll("entry");
  const settings = useSettings()!;
  const money = useMoney();
  const categories = useAll("category").filter((c) => !c.archived);
  const accounts = useAll("account").filter((a) => !a.archived);
  const events = useAll("event").filter((e) => !e.archived);

  const [account, setAccount] = useState("");
  const [category, setCategory] = useState("");
  const [tag, setTag] = useState("");
  const [from, setFrom] = useState("");
  const [to, setTo] = useState("");
  const [q, setQ] = useState("");
  const [selected, setSelected] = useState<Set<string>>(new Set());
  const [limit, setLimit] = useState(300);

  const allTags = useMemo(() => [...new Set(entries.flatMap((e) => e.tags))].sort(), [entries]);
  // Most used tags first, as quick filters.
  const topTags = useMemo(() => {
    const n = new Map<string, number>();
    for (const e of entries) for (const t of e.tags) n.set(t, (n.get(t) ?? 0) + 1);
    return [...n].sort((a, b) => b[1] - a[1]).slice(0, 8).map(([t]) => t);
  }, [entries]);
  const list = useMemo(() => {
    const needle = q.trim().toLowerCase();
    return entries
      .filter((e) => !account || e.account_id === account || e.to_account_id === account)
      .filter((e) => (!category || e.category_id === category) && (!tag || e.tags.includes(tag)))
      .filter((e) => (!from || e.date >= from) && (!to || e.date <= to))
      .filter((e) => !needle || `${e.note} ${e.merchant ?? ""}`.toLowerCase().includes(needle))
      .sort((a, b) => (a.date === b.date ? (a.updated_at < b.updated_at ? 1 : -1) : a.date < b.date ? 1 : -1));
  }, [entries, account, category, tag, from, to, q]);

  // What the shown entries add up to (base currency): money in, money out (transfers aside).
  const sums = useMemo(() => {
    let inSum = 0;
    let outSum = 0;
    for (const e of list) {
      if (isMoneyIn(e) && e.kind !== "settlement") inSum += e.base_amount;
      else if (isSpending(e)) outSum += e.base_amount;
    }
    return { in: inSum, out: outSum, net: inSum - outSum };
  }, [list]);
  const f = (v: number) => money(v, settings.base_currency, { minor: "never" });

  const days = useMemo(() => {
    const out: { date: string; items: typeof list }[] = [];
    for (const e of list.slice(0, limit)) {
      const last = out[out.length - 1];
      if (last?.date === e.date) last.items.push(e);
      else out.push({ date: e.date, items: [e] });
    }
    return out;
  }, [list, limit]);

  const bulk = async (fields: Record<string, unknown> | ((tags: string[]) => Record<string, unknown>)) => {
    const changes = [...selected].map((id) => {
      const e = store.get("entry", id)!;
      return { entity: "entry" as const, record: { id, ...(typeof fields === "function" ? fields(e.tags) : fields) } };
    });
    await store.write(changes);
    setSelected(new Set());
  };

  const toggle = (id: string, on: boolean) => setSelected((s) => {
    const n = new Set(s);
    if (on) n.add(id);
    else n.delete(id);
    return n;
  });

  return (
    <>
      <div style={{ display: "flex", alignItems: "baseline", justifyContent: "space-between", gap: 12, flexWrap: "wrap" }}>
        <h1 className="title">Ledger</h1>
        <button className="btn small primary" onClick={() => openEntry("new")}>New entry</button>
      </div>
      <div style={{ display: "flex", gap: 10, flexWrap: "wrap", margin: "18px 0 16px", alignItems: "center" }}>
        {topTags.length > 0 && (
          <div className="seg" role="group" aria-label="Tag" style={{ flexWrap: "wrap" }}>
            <button aria-pressed={!tag} onClick={() => setTag("")}>All</button>
            {topTags.map((t) => <button key={t} aria-pressed={tag === t} onClick={() => setTag(tag === t ? "" : t)}>#{t}</button>)}
          </div>
        )}
        <input className="input" style={{ flex: "1 1 200px" }} placeholder="Search notes and merchants" value={q} onChange={(e) => setQ(e.target.value)} />
      </div>
      <div style={{ display: "flex", gap: 10, flexWrap: "wrap", marginBottom: 20 }}>
        <select className="input" value={account} onChange={(e) => setAccount(e.target.value)} aria-label="Account">
          <option value="">Every account</option>{accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
        </select>
        <select className="input" value={category} onChange={(e) => setCategory(e.target.value)} aria-label="Category">
          <option value="">Every category</option>{categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
        </select>
        <select className="input" value={tag} onChange={(e) => setTag(e.target.value)} aria-label="Tag">
          <option value="">Any tag</option>{allTags.map((t) => <option key={t}>{t}</option>)}
        </select>
        <input className="input" type="date" value={from} onChange={(e) => setFrom(e.target.value)} aria-label="From" />
        <input className="input" type="date" value={to} onChange={(e) => setTo(e.target.value)} aria-label="To" />
      </div>
      {(tag || sums.in > 0 || sums.out > 0) && (
        <p className="sentence" style={{ fontSize: 22, maxWidth: "none", margin: "0 0 18px" }}>
          {tag ? `#${tag} ` : ""}In <span className="mono">{f(sums.in)}</span> · Out <span className="mono">{f(sums.out)}</span> · {sums.net >= 0 ? "Made" : "Net"} <span className="mono">{f(sums.net)}</span>
          <span className="quiet" style={{ fontSize: 14, fontFamily: "var(--font-sans)", display: "block", marginTop: 4 }}>For the {list.length} {list.length === 1 ? "entry" : "entries"} shown. Transfers between your accounts are left out.</span>
        </p>
      )}
      <QuickAdd />
      <div className="section">
        {selected.size > 0 && (
          <div className="bulk">
            <strong>{selected.size} selected</strong>
            <select className="input" defaultValue="" onChange={(e) => e.target.value && bulk({ category_id: e.target.value === "none" ? null : e.target.value })}>
              <option value="">Set category…</option><option value="none">None</option>{categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
            </select>
            <select className="input" defaultValue="" onChange={(e) => e.target.value && bulk({ event_id: e.target.value === "none" ? null : e.target.value })}>
              <option value="">Trip…</option><option value="none">Not part of a trip</option>{events.map((ev) => <option key={ev.id} value={ev.id}>{ev.name}</option>)}
            </select>
            <input className="input" placeholder="Add tag, Enter" style={{ width: 150 }} onKeyDown={(e) => {
              const v = (e.target as HTMLInputElement).value.trim();
              if (e.key === "Enter" && v) bulk((t) => ({ tags: [...new Set([...t, v])] }));
            }} />
            <button className="btn small" onClick={() => setSelected(new Set())}>Clear</button>
          </div>
        )}
        {list.length > 0 && (
          <label className="quiet" style={{ display: "flex", gap: 8, alignItems: "center", fontSize: 13, marginBottom: 6 }}>
            <input type="checkbox" className="check" checked={selected.size > 0 && selected.size === Math.min(list.length, limit)}
              onChange={(e) => setSelected(e.target.checked ? new Set(list.slice(0, limit).map((x) => x.id)) : new Set())} />
            Select all {Math.min(list.length, limit)} shown
          </label>
        )}
        {days.length === 0 && <div className="empty">No entries match.</div>}
        {days.map((d) => (
          <div key={d.date}>
            <div className="day-head label double-rule">{longDate(d.date)}</div>
            {d.items.map((e) => <EntryRow key={e.id} e={e} showDate={false} selected={selected.has(e.id)} onSelect={(on) => toggle(e.id, on)} />)}
          </div>
        ))}
        {list.length > limit && <button className="btn" style={{ marginTop: 16 }} onClick={() => setLimit((l) => l + 300)}>Show more</button>}
      </div>
    </>
  );
}
