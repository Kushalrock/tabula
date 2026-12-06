// Statement: filters (a tag like #business stands in for a business), saved views, summary sentence,
// profit by month, in by client, out by category, tax tag totals, every entry, export for an accountant
// (CSV; print for PDF).

import { useMemo, useState } from "react";
import { addMonths, fyStart, lateSources, localToday, monthStart, newId, statement, type StatementFilters } from "@tabula/shared";
import { store, useAll, useSettings } from "../store.ts";
import { getToken } from "../api.ts";
import { useMoney } from "../format.ts";
import { EntryRow } from "../EntryRow.tsx";
import { Section, TwoSidedBars } from "../ui.tsx";
import { nameOf } from "../plan.ts";

type Range = "today" | "week" | "month" | "quarter" | "fy" | "custom";

function rangeDates(r: Range, today: string, fyMonth: number, custom: [string, string]): [string, string] {
  switch (r) {
    case "today": return [today, today];
    case "week": { const d = new Date(`${today}T00:00:00Z`); d.setUTCDate(d.getUTCDate() - ((d.getUTCDay() + 6) % 7)); return [d.toISOString().slice(0, 10), today]; }
    case "month": return [monthStart(today), today];
    case "quarter": { const m = Number(today.slice(5, 7)); const q = Math.floor((m - 1) / 3) * 3 + 1; return [`${today.slice(0, 4)}-${String(q).padStart(2, "0")}-01`, today]; }
    case "fy": return [fyStart(today, fyMonth), today];
    default: return custom;
  }
}

export function Statement() {
  const settings = useSettings()!;
  const entries = useAll("entry");
  const sources = useAll("source");
  const categories = useAll("category");
  const accounts = useAll("account");
  const views = useAll("saved_view");
  const money = useMoney();
  const base = settings.base_currency;
  const today = localToday();
  const [direction, setDirection] = useState<"both" | "income" | "expense">("both");
  const [range, setRange] = useState<Range>("fy");
  const [custom, setCustom] = useState<[string, string]>([addMonths(today, -1), today]);
  const [sourceId, setSourceId] = useState("");
  const [categoryId, setCategoryId] = useState("");
  const [tag, setTag] = useState(() => (entries.some((e) => e.tags.includes("business")) ? "business" : ""));
  const [accountId, setAccountId] = useState("");
  const [from, to] = rangeDates(range, today, settings.fy_start_month, custom);
  const filters: StatementFilters = { from, to, direction, sourceId: sourceId || undefined, categoryId: categoryId || undefined, tag: tag || undefined, accountId: accountId || undefined };
  const st = useMemo(() => statement({ entries }, filters), [entries, JSON.stringify(filters)]);
  const waiting = lateSources({ sources, entries }, today).filter((l) => !sourceId || l.source.id === sourceId);
  const tags = [...new Set(entries.flatMap((e) => e.tags))].sort();
  const f = (v: number) => money(v, base, { minor: "never" });
  const label = tag ? `#${tag}` : sourceId ? nameOf(sources, sourceId) : "Everything";

  const saveView = async () => {
    const name = prompt("Name this view", `${label}, ${range === "fy" ? "this FY" : range}`);
    if (name) await store.write([{ entity: "saved_view", record: { id: newId(), name, filters: JSON.stringify({ direction, range, custom, sourceId, categoryId, tag, accountId }) } }]);
  };
  const applyView = (json: string) => {
    const v = JSON.parse(json);
    setDirection(v.direction ?? "both"); setRange(v.range ?? "fy"); setCustom(v.custom ?? custom);
    setSourceId(v.sourceId ?? ""); setCategoryId(v.categoryId ?? ""); setTag(v.tag ?? ""); setAccountId(v.accountId ?? "");
  };
  const exportCsv = async () => {
    const q = new URLSearchParams({ format: "csv", from, to,  ...(tag ? { tag } : {}) });
    const res = await fetch(`/api/export?${q}`, { headers: { authorization: `Bearer ${getToken() ?? ""}` } });
    const a = document.createElement("a");
    a.href = URL.createObjectURL(await res.blob());
    a.download = `tabula-${from}-to-${to}.csv`;
    a.click();
  };

  return (
    <>
      <div style={{ display: "flex", alignItems: "baseline", justifyContent: "space-between", gap: 12, flexWrap: "wrap" }}>
        <h1 className="title">Statement</h1>
        <div style={{ display: "flex", gap: 8, flexWrap: "wrap" }}>
          {views.length > 0 && (
            <select className="input" defaultValue="" onChange={(e) => e.target.value && applyView(e.target.value)} aria-label="Saved views">
              <option value="">Saved views…</option>{views.map((v) => <option key={v.id} value={v.filters}>{v.name}</option>)}
            </select>
          )}
          <button className="btn small" onClick={saveView}>Save view</button>
          <button className="btn small" onClick={exportCsv}>Export CSV</button>
          <button className="btn small" onClick={() => window.print()}>PDF</button>
        </div>
      </div>
      <div style={{ display: "flex", gap: 10, flexWrap: "wrap", margin: "16px 0" }}>
        {tags.length > 0 && (
          <div className="seg" role="group" aria-label="Tag" style={{ flexWrap: "wrap" }}>
            <button aria-pressed={!tag} onClick={() => setTag("")}>Everything</button>
            {tags.slice(0, 8).map((t) => <button key={t} aria-pressed={tag === t} onClick={() => setTag(tag === t ? "" : t)}>#{t}</button>)}
          </div>
        )}
        <div className="seg" role="group" aria-label="Direction">
          {(["both", "income", "expense"] as const).map((d) => <button key={d} aria-pressed={direction === d} onClick={() => setDirection(d)}>{d === "both" ? "Both" : d === "income" ? "Income" : "Expenses"}</button>)}
        </div>
        <div className="seg" role="group" aria-label="Period">
          {(["today", "week", "month", "quarter", "fy", "custom"] as const).map((r) => <button key={r} aria-pressed={range === r} onClick={() => setRange(r)}>{r === "fy" ? "FY" : r[0]!.toUpperCase() + r.slice(1)}</button>)}
        </div>
        {range === "custom" && (
          <>
            <input className="input" type="date" value={custom[0]} onChange={(e) => setCustom([e.target.value, custom[1]])} />
            <input className="input" type="date" value={custom[1]} onChange={(e) => setCustom([custom[0], e.target.value])} />
          </>
        )}
      </div>
      <div style={{ display: "flex", gap: 10, flexWrap: "wrap", marginBottom: 16 }}>
        <select className="input" value={sourceId} onChange={(e) => setSourceId(e.target.value)}><option value="">Every client or source</option>{sources.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}</select>
        <select className="input" value={categoryId} onChange={(e) => setCategoryId(e.target.value)}><option value="">Every category</option>{categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select>
        <select className="input" value={tag} onChange={(e) => setTag(e.target.value)}><option value="">Any tag</option>{tags.map((t) => <option key={t}>{t}</option>)}</select>
        <select className="input" value={accountId} onChange={(e) => setAccountId(e.target.value)}><option value="">Every account</option>{accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select>
      </div>

      <p className="sentence">
        {label}: In <span className="mono">{f(st.in)}</span> · Out <span className="mono">{f(st.out)}</span> · {st.kept >= 0 ? "Made" : "Net"} <span className="mono">{f(st.kept)}</span>
        {st.in > 0 ? <> — <span className="mono">{money(st.keptPer100 * 100, base, { minor: "never" })}</span> of every <span className="mono">{money(10000, base)}</span>.</> : "."}
      </p>
      {waiting.length > 0 && (
        <p>Waiting on clients: {waiting.map((w) => `${w.source.name} (${w.daysLate} days late${w.source.expected ? `, ${f(w.source.expected)}` : ""})`).join("; ")}.</p>
      )}

      {st.byMonth.length > 0 && (
        <Section title="Profit by month">
          <TwoSidedBars data={st.byMonth.map((m) => ({ label: m.month, in: m.in, out: m.out }))} money={f} />
          <div style={{ display: "flex", justifyContent: "space-between" }} className="label">
            <span>{st.byMonth[0]!.month}</span><span>{st.byMonth.at(-1)!.month}</span>
          </div>
        </Section>
      )}
      <div className="grid2">
        <Section title="In by client">
          {[...st.inBySource].sort((a, b) => b[1] - a[1]).map(([id, v]) => (
            <div key={id} className="row" style={{ gridTemplateColumns: "1fr auto" }}><span className="name">{nameOf(sources, id, "Other income")}</span><span className="amt in">{f(v)}</span></div>
          ))}
        </Section>
        <Section title="Out by category">
          {[...st.outByCategory].sort((a, b) => b[1] - a[1]).map(([id, v]) => (
            <div key={id} className="row" style={{ gridTemplateColumns: "1fr auto" }}><span className="name">{nameOf(categories, id, "Uncategorised")}</span><span className="amt">{f(v)}</span></div>
          ))}
        </Section>
      </div>
      {st.tagTotals.size > 0 && (
        <Section title="Tax and tags">
          {[...st.tagTotals].map(([t, v]) => <div key={t} className="row" style={{ gridTemplateColumns: "1fr auto" }}><span className="name">{t}</span><span className="amt">{f(v)}</span></div>)}
        </Section>
      )}
      <Section title={`Every entry (${st.rows.length})`}>{st.rows.slice(0, 500).map((e) => <EntryRow key={e.id} e={e} />)}</Section>
    </>
  );
}
