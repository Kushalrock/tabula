// Coming up: the projected balance of everyday accounts, regular income and clients, planned ins and outs,
// and goals. Things that come round again, loans and investments live in Lineup.

import { useMemo, useState } from "react";
import type { Goal, Planned, Source } from "@tabula/schema";
import {
  comingUp, daysBetween, localToday, newId, parseAmount,
} from "@tabula/shared";
import { store, useAll, useSettings } from "../store.ts";
import { shortDate, useMoney } from "../format.ts";
import { Field, Line, Modal, Section } from "../ui.tsx";
import { usePlanData } from "../plan.ts";
import { Link } from "wouter";

const amountText = (v?: number | null) => (v ? String(v / 100) : "");

export function Coming() {
  const d = usePlanData();
  const settings = useSettings()!;
  const money = useMoney();
  const base = settings.base_currency;
  const today = localToday();
  const [days, setDays] = useState(30);
  const cu = useMemo(() => (d ? comingUp(d, today, days) : null), [d, today, days]);
  if (!d || !cu) return null;
  const f = (v: number) => money(v, base, { minor: "never" });

  return (
    <>
      <h1 className="title">Coming up</h1>
      <p className="sentence">
        Lowest on {shortDate(cu.lowest.date)} at <span className="mono">{f(cu.lowest.balance)}</span>
        {cu.items.some((i) => i.kind === "source" && i.amount > 0 && i.date > cu.lowest.date) ? ", before money comes in." : "."}
      </p>
      <div className="seg" role="group" style={{ marginBottom: 12 }}>
        {[30, 60, 90].map((n) => <button key={n} aria-pressed={days === n} onClick={() => setDays(n)}>{n} days</button>)}
      </div>
      <Line points={cu.points.map((p) => ({ x: daysBetween(today, p.date), y: p.balance }))} />

      <Section title="Coming up">
        {cu.items.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>Add regular income, planned items and Lineup items to see what's coming.</p>}
        {cu.items.map((it, i) => (
          <div key={i} className="row">
            <span className="date">{shortDate(it.date)}</span>
            <div><div className="name">{it.name}</div><div className="meta">{it.meta}</div></div>
            <span className={`amt${it.amount > 0 ? " in" : ""}`}>{money(it.amount, base, { sign: "in", minor: "never" })}</span>
          </div>
        ))}
      </Section>

      <p className="quiet" style={{ marginTop: 24 }}>Subscriptions, prepaid plans, loans, EMIs and investments live in <Link href="/lineup">Lineup</Link>.</p>
      <Sources />
      <PlannedItems />
      <Goals />
    </>
  );
}

function Goals() {
  const goals = useAll("goal").filter((g) => !g.archived);
  const money = useMoney();
  const [form, setForm] = useState<Goal | "new" | null>(null);
  const [add, setAdd] = useState<Goal | null>(null);
  return (
    <Section title="Goals" action={<button className="btn small" onClick={() => setForm("new")}>New goal</button>}>
      {goals.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>Envelopes set money aside inside your accounts; wishes are things to save for.</p>}
      {goals.map((g) => {
        const have = g.saved;
        const pct = g.target ? Math.min(100, Math.round((have / g.target) * 100)) : 0;
        return (
          <div key={g.id} style={{ padding: "14px 0", borderBottom: "1px solid var(--rule)" }}>
            <div style={{ display: "flex", justifyContent: "space-between", gap: 10, flexWrap: "wrap" }}>
              <div>
                <div className="name">{g.name}</div>
                <div className="meta label">{g.kind === "envelope" ? "Envelope" : "Wish"}{g.by_date ? ` · by ${shortDate(g.by_date)}` : ""} · {pct}%</div>
              </div>
              <div style={{ display: "flex", gap: 8, alignItems: "center" }}>
                <span className="mono">{money(have, g.currency, { minor: "never" })} / {money(g.target, g.currency, { minor: "never" })}</span>
                <button className="btn small" onClick={() => setAdd(g)}>Add money</button>
                <button className="btn small" onClick={() => setForm(g)}>Edit</button>
              </div>
            </div>
            <div className="bar" style={{ marginTop: 8 }}><span style={{ width: `${pct}%`, background: g.colour }} /></div>
          </div>
        );
      })}
      {form && <GoalForm goal={form === "new" ? null : form} onDone={() => setForm(null)} />}
      {add && (
        <Modal title={`Add to ${add.name}`} onClose={() => setAdd(null)}>
          <AddMoney goal={add} onDone={() => setAdd(null)} />
        </Modal>
      )}
    </Section>
  );
}

function AddMoney({ goal, onDone }: { goal: Goal; onDone: () => void }) {
  const [v, setV] = useState("");
  return (
    <>
      <Field label="Amount (negative to take out)"><input className="input mono" value={v} onChange={(e) => setV(e.target.value)} autoFocus /></Field>
      <button className="btn primary" onClick={async () => {
        const neg = v.trim().startsWith("-");
        const n = parseAmount(v.trim().replace(/^-/, ""), goal.currency);
        if (!n) return;
        await store.write([{ entity: "goal", record: { id: goal.id, saved: Math.max(0, goal.saved + (neg ? -n : n)) } }]);
        onDone();
      }}>Save</button>
    </>
  );
}

function GoalForm({ goal, onDone }: { goal: Goal | null; onDone: () => void }) {
  const settings = useSettings()!;
  const accounts = useAll("account").filter((a) => !a.archived);
  const [name, setName] = useState(goal?.name ?? "");
  const [kind, setKind] = useState<Goal["kind"]>(goal?.kind ?? "envelope");
  const [target, setTarget] = useState(amountText(goal?.target));
  const [by, setBy] = useState(goal?.by_date ?? "");
  const [account, setAccount] = useState(goal?.account_id ?? "");
  return (
    <Modal title={goal ? "Edit goal" : "New goal"} onClose={onDone}>
      <div className="seg" role="group" style={{ marginBottom: 14 }}>
        <button aria-pressed={kind === "envelope"} onClick={() => setKind("envelope")}>Envelope</button>
        <button aria-pressed={kind === "wish"} onClick={() => setKind("wish")}>Wish</button>
      </div>
      <Field label="Name"><input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus placeholder={kind === "wish" ? "Sony A7 IV" : "Emergency"} /></Field>
      <Field label="Target"><input className="input mono" value={target} onChange={(e) => setTarget(e.target.value)} /></Field>
      <Field label="By (optional)"><input className="input" type="date" value={by} onChange={(e) => setBy(e.target.value)} /></Field>
      <Field label="Kept in (optional)">
        <select className="input" value={account} onChange={(e) => setAccount(e.target.value)}><option value="">Any account</option>{accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select>
      </Field>
      <div style={{ display: "flex", gap: 10 }}>
        <button className="btn primary" onClick={async () => {
          const t = parseAmount(target, settings.base_currency);
          if (!name.trim() || !t) return;
          await store.write([{
            entity: "goal",
            record: { id: goal?.id ?? newId(), kind, name: name.trim(), target: t, currency: settings.base_currency, by_date: by || null, saved: goal?.saved ?? 0, account_id: account || null, colour: goal?.colour ?? (kind === "wish" ? "#B7862E" : "#1F3A2E"), archived: false },
          }]);
          onDone();
        }}>Save</button>
        {goal && <button className="btn" onClick={async () => { await store.write([{ entity: "goal", record: { id: goal.id, archived: true } }]); onDone(); }}>Archive</button>}
      </div>
    </Modal>
  );
}

function PlannedItems() {
  const items = useAll("planned").filter((p) => p.active);
  const money = useMoney();
  const [form, setForm] = useState<Planned | "new" | null>(null);
  return (
    <Section title="Planned" action={<button className="btn small" onClick={() => setForm("new")}>Add</button>}>
      {items.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>Rent, a planned prepayment, a known client payment.</p>}
      {items.map((p) => (
        <div key={p.id} className="row" onClick={() => setForm(p)} style={{ cursor: "pointer" }}>
          <span className="date">{shortDate(p.date)}</span>
          <div><div className="name">{p.name}</div><div className="meta">{[p.repeat === "none" ? "Once" : p.repeat, p.direction === "income" ? (p.sure === false ? "Maybe: not counted" : "Sure") : null].filter(Boolean).join(" · ")}</div></div>
          <span className={`amt${p.direction === "income" ? " in" : ""}`}>{money(p.amount, p.currency, { sign: p.direction === "income" ? "in" : "never" })}</span>
        </div>
      ))}
      {form && <PlannedForm item={form === "new" ? null : form} onDone={() => setForm(null)} />}
    </Section>
  );
}

function PlannedForm({ item, onDone }: { item: Planned | null; onDone: () => void }) {
  const settings = useSettings()!;
  const accounts = useAll("account").filter((a) => !a.archived);
  const [name, setName] = useState(item?.name ?? "");
  const [direction, setDirection] = useState<Planned["direction"]>(item?.direction ?? "expense");
  const [amount, setAmount] = useState(amountText(item?.amount));
  const [date, setDate] = useState(item?.date ?? localToday());
  const [repeat, setRepeat] = useState<Planned["repeat"]>(item?.repeat ?? "monthly");
  const [account, setAccount] = useState(item?.account_id ?? "");
  const [sure, setSure] = useState(item?.sure !== false);
  return (
    <Modal title={item ? "Planned item" : "Plan something"} onClose={onDone}>
      <div className="seg" role="group" style={{ marginBottom: 14 }}>
        <button aria-pressed={direction === "expense"} onClick={() => setDirection("expense")}>Going out</button>
        <button aria-pressed={direction === "income"} onClick={() => setDirection("income")}>Coming in</button>
      </div>
      <div className="form-grid">
        <Field label="Name"><input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus /></Field>
        <Field label="Amount"><input className="input mono" value={amount} onChange={(e) => setAmount(e.target.value)} /></Field>
        <Field label="Date"><input className="input" type="date" value={date} onChange={(e) => setDate(e.target.value)} /></Field>
        <Field label="Repeats">
          <select className="input" value={repeat} onChange={(e) => setRepeat(e.target.value as Planned["repeat"])}>
            <option value="none">Once</option><option value="monthly">Monthly</option><option value="quarterly">Quarterly</option><option value="yearly">Yearly</option>
          </select>
        </Field>
        <Field label="Account"><select className="input" value={account} onChange={(e) => setAccount(e.target.value)}><option value="">—</option>{accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select></Field>
      </div>
      {direction === "income" && (
        <div className="field">
          <span className="label">How sure is it?</span>
          <div className="seg" role="group">
            <button aria-pressed={sure} onClick={() => setSure(true)}>Sure</button>
            <button aria-pressed={!sure} onClick={() => setSure(false)}>Maybe</button>
          </div>
          <span className="quiet" style={{ fontSize: 13 }}>{sure ? "Counted in Free to spend once its day comes this month." : "Not counted until it arrives; shown as “+ maybe”."}</span>
        </div>
      )}
      <div style={{ display: "flex", gap: 10 }}>
        <button className="btn primary" onClick={async () => {
          const v = parseAmount(amount, settings.base_currency);
          if (!name.trim() || !v) return;
          await store.write([{ entity: "planned", record: { id: item?.id ?? newId(), name: name.trim(), direction, amount: v, currency: settings.base_currency, date, repeat, account_id: account || null, category_id: item?.category_id ?? null, source_id: item?.source_id ?? null, active: true, sure: direction === "income" ? sure : null } }]);
          onDone();
        }}>Save</button>
        {item && <button className="btn" onClick={async () => { await store.write([{ entity: "planned", record: { id: item.id, active: false } }]); onDone(); }}>Remove</button>}
      </div>
    </Modal>
  );
}

export function Sources() {
  const sources = useAll("source").filter((s) => !s.archived);
  const base = useSettings()!.base_currency;
  const money = useMoney();
  const [form, setForm] = useState<Source | "new" | null>(null);
  return (
    <Section title="Income and clients" action={<button className="btn small" onClick={() => setForm("new")}>Add</button>}>
      {sources.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>Salary, a retainer client, rent from a flat. Recurring ones are flagged when late.</p>}
      {sources.map((s) => (
        <div key={s.id} className="row" style={{ gridTemplateColumns: "1fr auto", cursor: "pointer" }} onClick={() => setForm(s)}>
          <div><div className="name">{s.name}</div><div className="meta">{s.recurring && s.day ? `every month on the ${s.day}, ${s.grace_days} days grace` : "occasional"}</div></div>
          <span className="amt">{s.expected ? money(s.expected, base) : ""}</span>
        </div>
      ))}
      {form && <SourceForm source={form === "new" ? null : form} onDone={() => setForm(null)} />}
    </Section>
  );
}

function SourceForm({ source, onDone }: { source: Source | null; onDone: () => void }) {
  const settings = useSettings()!;
  const [name, setName] = useState(source?.name ?? "");
  const [direction, setDirection] = useState<Source["direction"]>(source?.direction ?? "income");
  const [expected, setExpected] = useState(amountText(source?.expected));
  const [day, setDay] = useState(source?.day ? String(source.day) : "");
  const [grace, setGrace] = useState(String(source?.grace_days ?? 3));
  const [words, setWords] = useState(source?.keywords.join(", ") ?? "");
  return (
    <Modal title={source ? source.name : "Add a source"} onClose={onDone}>
      <div className="seg" role="group" style={{ marginBottom: 14 }}>
        <button aria-pressed={direction === "income"} onClick={() => setDirection("income")}>Money in</button>
        <button aria-pressed={direction === "expense"} onClick={() => setDirection("expense")}>Counterparty</button>
      </div>
      <div className="form-grid">
        <Field label="Name"><input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus placeholder="Mosaic Foods" /></Field>
        <Field label="Expected amount"><input className="input mono" value={expected} onChange={(e) => setExpected(e.target.value)} /></Field>
        <Field label="Day of month"><input className="input mono" value={day} onChange={(e) => setDay(e.target.value.replace(/\D/g, ""))} /></Field>
        <Field label="Grace days"><input className="input mono" value={grace} onChange={(e) => setGrace(e.target.value.replace(/\D/g, ""))} /></Field>
        <Field label="Words that identify it"><input className="input" value={words} onChange={(e) => setWords(e.target.value)} placeholder="mosaic, retainer" /></Field>
      </div>
      <div style={{ display: "flex", gap: 10 }}>
        <button className="btn primary" onClick={async () => {
          if (!name.trim()) return;
          const d = Number(day) || null;
          await store.write([{ entity: "source", record: { id: source?.id ?? newId(), name: name.trim(), direction, expected: parseAmount(expected, settings.base_currency), day: d && d >= 1 && d <= 31 ? d : null, grace_days: Number(grace) || 0, recurring: Boolean(d), keywords: words.split(",").map((w) => w.trim().toLowerCase()).filter(Boolean), archived: false } }]);
          onDone();
        }}>Save</button>
        {source && <button className="btn" onClick={async () => { await store.write([{ entity: "source", record: { id: source.id, archived: true } }]); onDone(); }}>Archive</button>}
      </div>
    </Modal>
  );
}
