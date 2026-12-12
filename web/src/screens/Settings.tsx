import { useState } from "react";
import type { Category } from "@tabula/schema";
import { newId } from "@tabula/shared";
import { store, useAll, useSettings } from "../store.ts";
import { monthName } from "../format.ts";
import { getTheme, setTheme, type ThemeChoice } from "../theme.ts";
import { AssistantSettings } from "../Assistant.tsx";
import { getToken } from "../api.ts";
import { MerchantRules } from "../Rules.tsx";
import { McpSettings } from "../McpSettings.tsx";
import { openTour } from "../Tour.tsx";

export function Settings() {
  const s = useSettings()!;
  const accounts = useAll("account").filter((a) => !a.archived).sort((a, b) => a.sort - b.sort);
  const [theme, setThemeState] = useState<ThemeChoice>(getTheme());
  const splits = s.mode === "splits";
  const set = (fields: Record<string, unknown>) => store.write([{ entity: "settings", record: { id: "main", ...fields } }]);

  return (
    <>
      <h1 className="title">Settings</h1>

      <section className="section">
        <h2 className="serif" style={{ fontSize: 28, margin: "0 0 8px" }}>What Tabula is for</h2>
        <div className="rows" style={{ paddingTop: 16 }}>
          <div className="seg" role="group" aria-label="Mode" style={{ flexWrap: "wrap" }}>
            <button aria-pressed={splits === false} onClick={() => set({ mode: "full" })}>Everything: what's really free to spend</button>
            <button aria-pressed={splits} onClick={() => set({ mode: "splits" })}>Just trips and splitting with friends</button>
          </div>
          <p className="quiet" style={{ fontSize: 13 }}>Switch any time; nothing you've written down is lost.</p>
          <button className="btn small" onClick={() => openTour()}>How Tabula works</button>
        </div>
      </section>

      <section className="section">
        <h2 className="serif" style={{ fontSize: 28, margin: "0 0 8px" }}>Quick add</h2>
        <div className="grid2 rows" style={{ paddingTop: 16 }}>
          <label className="field"><span className="label">Default account</span>
            <select className="input" value={s.default_account_id ?? ""} onChange={(e) => set({ default_account_id: e.target.value || null })}>
              <option value="">Last used</option>
              {accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
            </select>
          </label>
        </div>
      </section>

      <section className="section">
        <h2 className="serif" style={{ fontSize: 28, margin: "0 0 8px" }}>Money</h2>
        <div className="grid2 rows" style={{ paddingTop: 16 }}>
          <div className="field"><span className="label">Base currency</span><span className="mono" style={{ lineHeight: "48px" }}>{s.base_currency}</span></div>
          <div className="field"><span className="label">Digit grouping</span>
            <div className="seg" role="group">
              <button aria-pressed={s.grouping === "indian"} onClick={() => set({ grouping: "indian" })}><span className="mono">12,50,000</span></button>
              <button aria-pressed={s.grouping === "international"} onClick={() => set({ grouping: "international" })}><span className="mono">1,250,000</span></button>
            </div>
          </div>
          <label className="field"><span className="label">Financial year starts</span>
            <select className="input" value={s.fy_start_month} onChange={(e) => set({ fy_start_month: Number(e.target.value) })}>
              {Array.from({ length: 12 }, (_, i) => <option key={i} value={i + 1}>{monthName(i + 1)}</option>)}
            </select>
          </label>
        </div>
      </section>

      <AssistantSettings />
      <McpSettings />


      <section className="section">
        <h2 className="serif" style={{ fontSize: 28, margin: "0 0 8px" }}>Your data</h2>
        <div className="rows" style={{ paddingTop: 12, display: "flex", gap: 10, flexWrap: "wrap" }}>
          {(["json", "csv"] as const).map((fmt) => (
            <button key={fmt} className="btn small" onClick={async () => {
              const res = await fetch(`/api/export?format=${fmt}`, { headers: { authorization: `Bearer ${getToken() ?? ""}` } });
              const a = document.createElement("a");
              a.href = URL.createObjectURL(await res.blob());
              a.download = `tabula.${fmt}`;
              a.click();
            }}>Export everything ({fmt.toUpperCase()})</button>
          ))}
        </div>
      </section>

      <Categories />
      {!splits && <MerchantRules />}

      <section className="section">
        <h2 className="serif" style={{ fontSize: 28, margin: "0 0 8px" }}>Look</h2>
        <div className="rows" style={{ paddingTop: 16 }}>
          <div className="seg" role="group" aria-label="Theme">
            {(["auto", "note", "vault", "passbook"] as const).map((t) => (
              <button key={t} aria-pressed={theme === t} onClick={() => { setTheme(t); setThemeState(t); }}>
                {t === "auto" ? "Note · auto" : t[0]!.toUpperCase() + t.slice(1)}
              </button>
            ))}
          </div>
        </div>
      </section>
    </>
  );
}

function Categories() {
  const all = useAll("category").filter((c) => !c.archived).sort((a, b) => a.sort - b.sort);
  const [direction, setDirection] = useState<"expense" | "income">("expense");
  const [editing, setEditing] = useState<Category | "new" | null>(null);
  const list = all.filter((c) => c.direction === direction);
  return (
    <section className="section">
      <div className="section-head">
        <h2 className="serif" style={{ fontSize: 28, margin: 0 }}>Categories</h2>
        <button className="btn small" onClick={() => setEditing("new")}>Add category</button>
      </div>
      <div className="seg" role="group" style={{ marginBottom: 12 }}>
        <button aria-pressed={direction === "expense"} onClick={() => setDirection("expense")}>Money out</button>
        <button aria-pressed={direction === "income"} onClick={() => setDirection("income")}>Money in</button>
      </div>
      {editing && <CategoryForm category={editing === "new" ? null : editing} direction={direction} count={all.length} onDone={() => setEditing(null)} />}
      <div className="rows">
        {list.map((c) => (
          <div key={c.id} className="row" style={{ gridTemplateColumns: "1fr auto" }}>
            <div>
              <div className="name">{c.name}</div>
              <div className="meta">{c.keywords.length ? c.keywords.slice(0, 6).join(" · ") : "No words yet"}</div>
            </div>
            <button className="btn small" onClick={() => setEditing(c)}>Edit</button>
          </div>
        ))}
      </div>
    </section>
  );
}

function CategoryForm({ category, direction, count, onDone }: { category: Category | null; direction: "expense" | "income"; count: number; onDone: () => void }) {
  const [name, setName] = useState(category?.name ?? "");
  const [words, setWords] = useState(category?.keywords.join(", ") ?? "");
  const save = async () => {
    if (!name.trim()) return;
    await store.write([{
      entity: "category",
      record: {
        id: category?.id ?? newId(),
        name: name.trim(),
        direction: category?.direction ?? direction,
        keywords: words.split(",").map((w) => w.trim().toLowerCase()).filter(Boolean),
        archived: false,
        sort: category?.sort ?? count,
      },
    }]);
    onDone();
  };
  return (
    <div className="card" style={{ marginBottom: 16 }}>
      <label className="field"><span className="label">Name</span><input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus /></label>
      <label className="field"><span className="label">Words that mean this</span><input className="input" value={words} onChange={(e) => setWords(e.target.value)} placeholder="swiggy, zomato, lunch" /></label>
      <div style={{ display: "flex", gap: 10, flexWrap: "wrap" }}>
        <button className="btn primary" onClick={save}>Save</button>
        <button className="btn" onClick={onDone}>Cancel</button>
        {category && (
          <button className="btn" onClick={async () => { await store.write([{ entity: "category", record: { id: category.id, archived: true } }]); onDone(); }}>
            Archive
          </button>
        )}
      </div>
    </div>
  );
}
