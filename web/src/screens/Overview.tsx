// Home: how much is really free to spend till month end, where every rupee sits, and what needs you.
// Numbers come from shared/src/free.ts (docs/MONEY-MODEL.md, "Home screen").

import { useMemo, useState, type ReactNode } from "react";
import { Link } from "wouter";
import { addDays, addMonths, balances, comingUp, freeToSpend, localToday, monthReport, type Free, type FreeLine, type MonthReport } from "@tabula/shared";
import { store, useAll, useSettings } from "../store.ts";
import { longDate, monthName, shortDate, useMoney } from "../format.ts";
import { QuickAdd } from "../QuickAdd.tsx";
import { EntryRow } from "../EntryRow.tsx";
import { usePending } from "./Confirm.tsx";
import { useFreeData, usePlanData } from "../plan.ts";
import { Modal, Section, openEntry, useAnimatedNumber } from "../ui.tsx";
import { PlanSheet } from "./Lineup.tsx";
import { api } from "../api.ts";

const JARS: { key: keyof Free["jars"]; label: string; colour: string; hint: string }[] = [
  { key: "minimums", label: "Minimums", colour: "var(--inkQuiet)", hint: "Minimum balances your banks want kept" },
  { key: "lineup", label: "Lineup", colour: "var(--ink-indigo)", hint: "What comes round again, as much as it needs by month end" },
  { key: "must", label: "Must-pay", colour: "var(--ink-oxblood)", hint: "EMIs and fixed investments still due this month" },
  { key: "planned", label: "Planned", colour: "var(--ink-ochre)", hint: "Planned expenses and this month's plans" },
  { key: "goals", label: "Goals", colour: "var(--ink-plum)", hint: "Money set aside in envelopes" },
  { key: "free", label: "Free", colour: "var(--accent)", hint: "Yours to spend" },
];

function useHidden(): [boolean, () => void] {
  const [hidden, setHidden] = useState(() => {
    try {
      return localStorage.getItem("tabula.hide") === "1";
    } catch {
      return false;
    }
  });
  const toggle = () => setHidden((h) => {
    try {
      localStorage.setItem("tabula.hide", h ? "0" : "1");
    } catch { /* private window */ }
    return !h;
  });
  return [hidden, toggle];
}

/** A big tappable block that opens a sheet. */
function Tap({ onClick, label, children }: { onClick: () => void; label: string; children: ReactNode }) {
  return (
    <div role="button" tabIndex={0} aria-label={label} onClick={onClick} onKeyDown={(e) => (e.key === "Enter" || e.key === " ") && onClick()}
      style={{ cursor: "pointer", borderRadius: 14, padding: "10px 12px", margin: "0 -12px" }}
      onMouseEnter={(e) => (e.currentTarget.style.background = "var(--surface)")} onMouseLeave={(e) => (e.currentTarget.style.background = "")}>
      {children}
    </div>
  );
}

export function Overview() {
  const settings = useSettings();
  return settings?.mode === "splits" ? <SplitsHome /> : <FullHome />;
}

/** Splits mode: who owes whom, trips, and one button to add a split. */
function SplitsHome() {
  const settings = useSettings()!;
  const entries = useAll("entry");
  const shares = useAll("share");
  const ious = useAll("iou");
  const people = useAll("person").filter((p) => !p.archived);
  const events = useAll("event").filter((e) => !e.archived).sort((a, b) => (a.start < b.start ? 1 : -1)).slice(0, 3);
  const money = useMoney();
  const base = settings.base_currency;
  const bal = useMemo(() => balances(entries, shares, ious), [entries, shares, ious]);
  const owing = people.map((p) => ({ p, v: bal.get(p.id) ?? 0 })).filter((x) => x.v !== 0).sort((a, b) => Math.abs(b.v) - Math.abs(a.v));
  const owedToMe = owing.filter((x) => x.v > 0).reduce((s, x) => s + x.v, 0);
  const iOwe = -owing.filter((x) => x.v < 0).reduce((s, x) => s + x.v, 0);
  const recent = entries.slice().sort((a, b) => (a.date === b.date ? (a.updated_at < b.updated_at ? 1 : -1) : a.date < b.date ? 1 : -1)).slice(0, 6);
  const f = (v: number) => money(v, base, { minor: "never" });
  return (
    <>
      <div className="label">{longDate(localToday())}</div>
      <p className="sentence" style={{ marginTop: 8 }}>
        {owedToMe === 0 && iOwe === 0 ? "Everyone is settled." : <>
          {owedToMe > 0 && <>Friends owe you <span className="mono">{f(owedToMe)}</span>. </>}
          {iOwe > 0 && <>You owe <span className="mono">{f(iOwe)}</span>.</>}
        </>}
      </p>
      <div style={{ display: "flex", gap: 8, flexWrap: "wrap", marginBottom: 20 }}>
        <button className="btn primary" onClick={() => openEntry("new", { kind: "expense" }, true)}>Add a split</button>
        <Link href="/trips" className="btn" style={{ display: "inline-flex", alignItems: "center", textDecoration: "none", color: "var(--ink)" }}>Trips</Link>
        <Link href="/friends" className="btn" style={{ display: "inline-flex", alignItems: "center", textDecoration: "none", color: "var(--ink)" }}>Friends</Link>
      </div>
      <QuickAdd />
      <Section title="Who owes whom" action={<Link href="/friends">Settle up</Link>}>
        {owing.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>{people.length ? "All square." : "Add a friend on Friends: a name is enough."}</p>}
        {owing.map(({ p, v }) => (
          <div key={p.id} className="row" style={{ gridTemplateColumns: "1fr auto" }}>
            <span className="name">{v > 0 ? `${p.name} owes you` : `You owe ${p.name}`}</span>
            <span className={`amt${v > 0 ? " in" : ""}`}>{f(Math.abs(v))}</span>
          </div>
        ))}
      </Section>
      <Section title="Trips" action={<Link href="/trips">All</Link>}>
        {events.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>Make a trip to split everything on it and get one receipt at the end.</p>}
        {events.map((ev) => (
          <Link key={ev.id} href={`/trips/${ev.id}`} className="row" style={{ gridTemplateColumns: "1fr auto", textDecoration: "none", color: "var(--ink)" }}>
            <div><div className="name">{ev.name}</div><div className="meta">{shortDate(ev.start)}{ev.end ? ` – ${shortDate(ev.end)}` : ""}{settings.active_event_id === ev.id ? " · trip on" : ""}{ev.settled ? " · settled" : ""}</div></div>
            <span className="amt">{f(entries.filter((e) => e.event_id === ev.id && (e.kind === "expense" || e.kind === "emi")).reduce((s, e) => s + e.base_amount, 0))}</span>
          </Link>
        ))}
      </Section>
      <Section title="Recent" action={<Link href="/ledger">All</Link>}>
        {recent.length ? recent.map((e) => <EntryRow key={e.id} e={e} />) : <div className="empty">Add a split above, or type “1200 dinner @asha @ravi”.</div>}
      </Section>
    </>
  );
}

function FullHome() {
  const entries = useAll("entry");
  const goals = useAll("goal");
  const settings = useSettings()!;
  const fd = useFreeData();
  const d = usePlanData();
  const money = useMoney();
  const base = settings.base_currency;
  const today = localToday();
  const m = Number(today.slice(5, 7));
  const [hidden, toggleHidden] = useHidden();
  const [sheet, setSheet] = useState<"free" | "jars" | "month" | null>(null);
  const [moving, setMoving] = useState<FreeLine | null>(null);
  const [info, setInfo] = useState(false);

  const free = useMemo(() => (fd ? freeToSpend(fd, today) : null), [fd, today]);
  const report = useMemo(() => (fd ? monthReport(fd, today.slice(0, 7), today) : null), [fd, today]);
  const week = useMemo(() => (d ? comingUp(d, today, 7) : null), [d, today]);
  const pending = usePending().length;
  const recent = useMemo(
    () => entries.slice().sort((a, b) => (a.date === b.date ? (a.updated_at < b.updated_at ? 1 : -1) : a.date < b.date ? 1 : -1)).slice(0, 8),
    [entries],
  );
  const shownFree = useAnimatedNumber(free?.free ?? 0);
  // "Salary's in": once income from a regular source lands this month, offer to plan extra towards loans or
  // investments, unless already planned or put off till next month.
  const sources = useAll("source");
  const plans = useAll("month_plan");
  const owedItems = useAll("owed");
  const investItems = useAll("investment");
  const [planOpen, setPlanOpen] = useState(false);
  const [promptOff, setPromptOff] = useState(() => {
    try {
      return localStorage.getItem("tabula.planPrompt.off") === today.slice(0, 7);
    } catch {
      return false;
    }
  });
  const arrivedSource = useMemo(() => {
    const m = today.slice(0, 7);
    const e = entries.find((x) => x.kind === "income" && x.source_id && x.date.slice(0, 7) === m && sources.some((s) => s.id === x.source_id && s.recurring));
    return e ? sources.find((s) => s.id === e.source_id) : undefined;
  }, [entries, sources, today]);
  const canPlan = owedItems.some((o) => o.active && o.left > 0) || investItems.some((v) => v.active);
  const showPlanPrompt = Boolean(arrivedSource) && canPlan && !promptOff && !plans.some((p) => p.month === today.slice(0, 7));
  const lastPlans = plans.filter((p) => p.month === addMonths(`${today.slice(0, 7)}-01`, -1).slice(0, 7) && p.amount > 0);
  const notThisMonth = () => {
    try {
      localStorage.setItem("tabula.planPrompt.off", today.slice(0, 7));
    } catch { /* private window */ }
    setPromptOff(true);
  };
  if (!free || !report) return null;

  const f = (v: number) => (hidden ? "••••" : money(v, base, { minor: "never" }));
  const fin = (v: number) => (hidden ? "+••••" : money(v, base, { minor: "never", sign: "in" }));
  const willHave = free.inAccounts + free.comingTotal;
  const envelopes = goals.filter((g) => !g.archived && g.kind === "envelope" && g.currency === base && g.saved > 0);
  const lateTotal = free.late.reduce((s, l) => s + l.amount, 0);
  const maybeTotal = free.maybe.reduce((s, l) => s + l.amount, 0);
  const shortWarnings = free.warnings.filter((w) => w.kind === "short" && w.ref);
  const belowMin = free.warnings.filter((w) => w.kind === "below_min" && w.ref);
  const holds = [
    ...free.lineup.map((l) => ({ ...l, group: "Lineup" })), ...free.must.map((l) => ({ ...l, group: "Must-pay" })), ...free.planned.map((l) => ({ ...l, group: "Planned" })),
  ].sort((a, b) => b.amount - a.amount);

  const month = today.slice(0, 7);
  /** Late income came in: an income entry linked to its source (or planned item), ready to save. */
  const arrived = (l: FreeLine) => {
    const p = l.kind === "planned" ? store.get("planned", l.id) : undefined;
    openEntry("new", {
      kind: "income", amount: l.amount, currency: base, note: l.name, date: today,
      ...(l.kind === "source" ? { source_id: l.id } : { for_kind: "planned" as const, for_id: l.id, source_id: p?.source_id ?? null, account_id: p?.account_id ?? undefined }),
    });
  };
  const didntHappen = async (l: FreeLine) => {
    if (l.kind === "source") {
      await store.write([{ entity: "source", record: { id: l.id, override_month: (l.date ?? today).slice(0, 7), override_date: null } }]);
      return;
    }
    const p = store.get("planned", l.id);
    if (!p) return;
    const step = p.repeat === "monthly" ? 1 : p.repeat === "quarterly" ? 3 : p.repeat === "yearly" ? 12 : 0;
    // A one-off stops; a repeating one skips to its next date.
    await store.write([{ entity: "planned", record: step ? { id: p.id, date: addMonths(l.date ?? p.date, step) } : { id: p.id, active: false } }]);
  };
  const remind = async (name: string) => {
    const r = await api<{ reply: string }>("/assistant/chat", { body: { messages: [{ role: "user", content: `Draft a short, polite payment reminder to ${name}, who is late with this month's payment.` }] } }).catch(() => null);
    if (r) prompt("Reminder (copy it)", r.reply);
  };

  // Jar bar: widths over what you'll have (or, when short, over everything held).
  const positive = JARS.map((j) => Math.max(0, free.jars[j.key]));
  const span = Math.max(1, positive.reduce((s, v) => s + v, 0));

  return (
    <>
      <div style={{ display: "flex", justifyContent: "space-between", gap: 12, alignItems: "center" }}>
        <div className="label">{longDate(today)}</div>
        <button className="btn small" onClick={toggleHidden} aria-pressed={hidden} title={hidden ? "Show amounts" : "Hide amounts"}>{hidden ? "Show amounts" : "Hide amounts"}</button>
      </div>

      <Tap label="Free to spend: see how it's worked out" onClick={() => setSheet("free")}>
        <div className="label" style={{ marginTop: 6, display: "flex", alignItems: "center", gap: 8 }}>
          Free to spend till {shortDate(free.monthEnd)}
          <button className="btn small" style={{ height: 26, width: 26, padding: 0, borderRadius: 99 }} aria-label="What is Free to spend?" title="What is Free to spend?"
            onClick={(e) => { e.stopPropagation(); setInfo(true); }}>i</button>
        </div>
        <div className="serif" style={{ fontSize: 64, lineHeight: 1.05, color: free.free < 0 ? "var(--ink-oxblood)" : "var(--accent)" }}>{f(shownFree)}</div>
        <div style={{ fontSize: 16 }}>
          {free.free > 0
            ? <>about <span className="mono">{f(free.perDay)}</span> a day for {free.daysLeft} {free.daysLeft === 1 ? "day" : "days"}</>
            : free.free === 0 ? <>Nothing spare till month end.</>
            : <>You're short by <span className="mono">{f(-free.free)}</span> this month.</>}
        </div>
        <div className="quiet" style={{ fontSize: 14, marginTop: 4 }}>
          Available now <span className="mono">{f(free.availableNow)}</span> · in your accounts today · <a href="#" onClick={(e) => { e.preventDefault(); e.stopPropagation(); setSheet("free"); }}>by account</a>
          {free.coming.length > 0 && <>; the number above is after {listNames(free.coming.slice(0, 2).map((c) => `${f(c.amount)} ${c.name}${c.date ? ` on ${shortDate(c.date)}` : ""}`))}{free.coming.length > 2 ? ` and ${free.coming.length - 2} more` : ""}</>}
        </div>
      </Tap>

      <Tap label="This month's report" onClick={() => setSheet("month")}>
        <div className="label" style={{ marginBottom: 4 }}>{monthName(m)} so far</div>
        <div className="mono" style={{ fontSize: 14, display: "flex", gap: "6px 14px", flexWrap: "wrap" }}>
          <span>In <span style={{ color: "var(--accent)" }}>{f(report.in)}</span></span>
          <span>· Gone {f(report.gone)}</span>
          <span>· Debt down {f(report.debtDown)}</span>
          <span>· Built {f(report.built)}</span>
          <span>· Lent {f(report.lent)}</span>
        </div>
      </Tap>

      <Tap label="Where your money sits, per account" onClick={() => setSheet("jars")}>
        <div className="label" style={{ marginBottom: 6 }}>Where your {f(willHave)} sits</div>
        <div style={{ display: "flex", height: 14, borderRadius: 99, overflow: "hidden", background: "var(--surface2)" }}>
          {JARS.map((j, k) => positive[k]! > 0 && <span key={j.key} title={`${j.label} ${f(free.jars[j.key])}`} style={{ width: `${(positive[k]! / span) * 100}%`, background: j.colour }} />)}
        </div>
        <div style={{ display: "flex", gap: "4px 14px", flexWrap: "wrap", marginTop: 8, fontSize: 13 }}>
          {JARS.map((j) => (free.jars[j.key] !== 0 || j.key === "free") && (
            <span key={j.key} style={{ display: "inline-flex", alignItems: "center", gap: 6 }}>
              <span style={{ width: 10, height: 10, borderRadius: 3, background: j.colour, display: "inline-block" }} />
              {j.label} <span className="mono">{f(free.jars[j.key])}</span>
            </span>
          ))}
        </div>
      </Tap>

      {(showPlanPrompt || free.late.length > 0 || shortWarnings.length > 0 || belowMin.length > 0 || free.maybe.length > 0 || free.free < 0 || pending > 0) && (
        <Section title="Needs you">
          {showPlanPrompt && (
            <div className="row" style={{ gridTemplateColumns: "1fr auto", gap: 12 }}>
              <div>
                <div className="name">{/salary|salaries|pay ?roll/i.test(arrivedSource?.name ?? "") ? "Salary's in." : "Money's in."} Put extra towards your loan or investments this month?</div>
                {lastPlans.length > 0 && (
                  <div className="meta">Last month: {lastPlans.map((p) => `${f(p.amount)} to ${(p.target_kind === "owed" ? owedItems : investItems).find((x) => x.id === p.target_id)?.name ?? "something"}`).join(", ")}</div>
                )}
              </div>
              <div style={{ display: "flex", gap: 6, flexWrap: "wrap", justifyContent: "flex-end" }}>
                <button className="btn small primary" onClick={() => setPlanOpen(true)}>Plan it</button>
                <button className="btn small" onClick={notThisMonth}>Not this month</button>
              </div>
            </div>
          )}
          {free.free < 0 && (
            <div className="row" style={{ gridTemplateColumns: "1fr auto" }}>
              <div>
                <div className="name">Short by {f(-free.free)} till {shortDate(free.monthEnd)}</div>
                <div className="meta">You'll have {f(willHave)}; held back {f(willHave - free.free)}{holds.length ? `, mostly ${holds.slice(0, 2).map((h) => h.name).join(" and ")}` : ""}</div>
              </div>
              <button className="btn small" onClick={() => setSheet("free")}>See why</button>
            </div>
          )}
          {free.late.map((l) => (
            <div key={l.id + (l.date ?? "")} style={{ padding: "12px 0", borderBottom: "1px solid var(--rule)" }}>
              <div style={{ display: "flex", justifyContent: "space-between", gap: 12, flexWrap: "wrap" }}>
                <div><div className="name">{l.name} was due {l.date ? shortDate(l.date) : ""}</div><div className="meta label">Not counted till it arrives</div></div>
                <span className="mono" style={{ color: "var(--accent)" }}>{fin(l.amount)} if it arrives</span>
              </div>
              <div style={{ display: "flex", gap: 6, flexWrap: "wrap", marginTop: 8 }}>
                <button className="btn small primary" onClick={() => arrived(l)}>Arrived</button>
                {(l.kind === "source" || store.get("planned", l.id)?.repeat === "none") && <button className="btn small" onClick={() => setMoving(l)}>New date</button>}
                <button className="btn small" onClick={() => didntHappen(l)}>Didn't happen</button>
                {settings.assistant_on && l.kind === "source" && <button className="btn small" onClick={() => remind(l.name)}>Draft a reminder</button>}
              </div>
            </div>
          ))}
          {free.maybe.map((l) => (
            <div key={l.id + (l.date ?? "")} className="row" style={{ gridTemplateColumns: "1fr auto" }}>
              <div><div className="name">{l.name}{l.date ? ` · ${shortDate(l.date)}` : ""}</div><div className="meta">Maybe: not counted</div></div>
              <span className="amt in">{fin(l.amount)} maybe</span>
            </div>
          ))}
          {belowMin.map((w) => {
            // Usually a transfer in that isn't recorded yet.
            const acc = free.accounts.find((a) => a.id === w.ref);
            const amount = w.amount ?? 0;
            const from = free.accounts.filter((a) => a.id !== w.ref && a.kind !== "credit_card" && a.free >= amount).sort((a, b) => b.free - a.free)[0];
            return (
              <div key={`min-${w.ref}`} className="row" style={{ gridTemplateColumns: "1fr auto", gap: 12 }}>
                <div>
                  <div className="name">{acc?.name ?? "An account"} is {f(amount)} below its minimum</div>
                  <div className="meta">Did money move in that isn't recorded?</div>
                </div>
                {from && <button className="btn small" onClick={() => openEntry("new", { kind: "transfer", amount, currency: base, account_id: from.id, to_account_id: w.ref, note: "" })}>Record move from {from.name}</button>}
              </div>
            );
          })}
          {shortWarnings.map((w) => {
            const acc = free.accounts.find((a) => a.id === w.ref);
            const amount = w.amount ?? 0;
            // Another everyday account with enough free money can cover it in one transfer.
            const from = free.accounts.filter((a) => a.id !== w.ref && a.kind !== "credit_card" && a.free >= amount).sort((a, b) => b.free - a.free)[0];
            return (
              <div key={w.ref} className="row" style={{ gridTemplateColumns: "1fr auto", gap: 12 }}>
                <div>
                  <div className="name">{acc?.name ?? "An account"} needs {f(amount)} more{w.date ? ` by ${shortDate(w.date)}` : ""}{w.items?.length ? ` for ${listNames(w.items)}` : ""}</div>
                  <div className="meta">{from ? `${from.name} has ${f(from.free)} free` : "Move money in before it's due"}</div>
                </div>
                {from
                  ? <button className="btn small primary" onClick={() => openEntry("new", { kind: "transfer", amount, currency: base, account_id: from.id, to_account_id: w.ref, note: `For ${listNames(w.items ?? [])}` })}>Move from {from.name}</button>
                  : <button className="btn small" onClick={() => setSheet("jars")}>See</button>}
              </div>
            );
          })}
          {pending > 0 && (
            <div className="row" style={{ gridTemplateColumns: "1fr auto" }}>
              <div className="name">{pending} {pending === 1 ? "payment" : "payments"} found in messages</div>
              <Link href="/confirm" className="btn small primary" style={{ display: "inline-flex", alignItems: "center", textDecoration: "none" }}>To confirm</Link>
            </div>
          )}
        </Section>
      )}

      <div style={{ marginTop: 28 }}><QuickAdd /></div>

      <Section title="Next 7 days" action={<Link href="/lineup">Lineup</Link>}>
        {week && week.items.length > 0 ? week.items.map((it, i) => (
          <div key={i} className="row">
            <span className="date">{shortDate(it.date)}</span>
            <div><div className="name">{it.name}</div><div className="meta">{it.meta}</div></div>
            <span className={`amt${it.amount > 0 ? " in" : ""}`}>{hidden ? "••••" : money(it.amount, base, { sign: "in", minor: "never" })}</span>
          </div>
        )) : <p className="quiet" style={{ padding: "12px 0" }}>Nothing due in the next week.</p>}
      </Section>

      <Section title="Accounts" action={<Link href="/accounts">All</Link>}>
        {free.accounts.map((a) => (
          <div key={a.id} className="row" style={{ gridTemplateColumns: "1fr auto" }}>
            <div>
              <div className="name">{a.name}</div>
              <div className="meta">{a.kind === "credit_card" ? (a.balance < 0 ? `owes ${f(-a.balance)}` : "nothing owed") : a.held || a.min ? `${f(Math.max(0, a.free))} free after what's held` : "all free"}</div>
            </div>
            <span className="amt">{f(a.balance)}</span>
          </div>
        ))}
        {free.accounts.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>Add your bank accounts and cash on the <Link href="/accounts">Accounts</Link> page.</p>}
      </Section>

      <Section title="Recent" action={<Link href="/ledger">All</Link>}>
        {recent.length ? recent.map((e) => <EntryRow key={e.id} e={e} />) : <div className="empty">Write down your first entry above, like “450 lunch cash”.</div>}
      </Section>

      {planOpen && <PlanSheet onDone={() => setPlanOpen(false)} />}
      {moving && <NewDate line={moving} month={month} onDone={() => setMoving(null)} />}
      {info && <FreeInfo onClose={() => setInfo(false)} />}
      {sheet === "free" && <Breakdown free={free} f={f} fin={fin} envelopes={envelopes.map((g) => ({ id: g.id, name: g.name, amount: g.saved }))} lateTotal={lateTotal} maybeTotal={maybeTotal} onClose={() => setSheet(null)} />}
      {sheet === "jars" && <PerAccount free={free} f={f} onClose={() => setSheet(null)} />}
      {sheet === "month" && <MonthSheet first={report} f={f} onClose={() => setSheet(null)} />}
    </>
  );
}

const listNames = (l: string[]) => (l.length <= 1 ? (l[0] ?? "") : `${l.slice(0, -1).join(", ")} and ${l[l.length - 1]}`);

/** Income that will come on another day this month (or later): a one-month change, the usual day stays. */
function NewDate({ line, month, onDone }: { line: FreeLine; month: string; onDone: () => void }) {
  const [date, setDate] = useState(addDays(localToday(), 3));
  return (
    <Modal title={`When will ${line.name} come?`} onClose={onDone}>
      <p className="quiet" style={{ marginTop: 0 }}>{line.kind === "source" ? "Only this month moves; next month it's expected on its usual day again." : "The planned date moves."}</p>
      <label className="field"><span className="label">New date</span><input className="input" type="date" value={date} onChange={(e) => setDate(e.target.value)} autoFocus /></label>
      <button className="btn primary" onClick={async () => {
        if (!date) return;
        await store.write([line.kind === "source"
          ? { entity: "source", record: { id: line.id, override_month: (line.date ?? `${month}-01`).slice(0, 7), override_date: date } }
          : { entity: "planned", record: { id: line.id, date } }]);
        onDone();
      }}>Save</button>
    </Modal>
  );
}

/** The ⓘ next to Free to spend: the formula in plain words. */
function FreeInfo({ onClose }: { onClose: () => void }) {
  return (
    <Modal title="What is Free to spend?" onClose={onClose}>
      <p style={{ fontSize: 17, lineHeight: 1.5, marginTop: 0 }}>It's what you can spend between now and month end without touching money that already has a job.</p>
      <ol style={{ lineHeight: 1.7, paddingLeft: 20 }}>
        <li>Start with what's in your bank, cash and wallets, minus what your cards owe.</li>
        <li>Add income still to come this month (only what's sure and not late).</li>
        <li>Take off what's promised: bank minimums, Lineup (what comes round again, its share up to month end), EMIs and SIPs still due, planned spending and this month's plans, and money set aside for goals.</li>
        <li>What's left is free. Divide by the days left for a daily amount.</li>
      </ol>
      <p className="quiet">Spending you've already done is out of your balances, so it's never counted twice. Late or "maybe" income is shown apart and only counts once it arrives.</p>
    </Modal>
  );
}

/** One line of the formula with its items listed under it. */
function Part({ sign, label, total, lines, f, note }: { sign: string; label: string; total: number; lines: { key: string; name: string; amount: number; meta?: string }[]; f: (v: number) => string; note?: string }) {
  const [open, setOpen] = useState(lines.length > 0 && lines.length <= 4);
  return (
    <div style={{ borderBottom: "1px solid var(--rule)", padding: "10px 0" }}>
      <div role="button" tabIndex={0} onClick={() => setOpen(!open)} onKeyDown={(e) => e.key === "Enter" && setOpen(!open)}
        style={{ display: "grid", gridTemplateColumns: "22px 1fr auto", gap: 8, cursor: lines.length ? "pointer" : "default", alignItems: "baseline" }}>
        <span className="mono" style={{ color: "var(--inkQuiet)" }}>{sign}</span>
        <span>{label}{lines.length > 0 && <span className="quiet" style={{ fontSize: 12 }}> · {lines.length} {open ? "▾" : "▸"}</span>}</span>
        <span className="mono">{f(total)}</span>
      </div>
      {note && <div className="quiet" style={{ fontSize: 12, marginLeft: 30 }}>{note}</div>}
      {open && lines.map((l) => (
        <div key={l.key} style={{ display: "grid", gridTemplateColumns: "1fr auto", gap: 8, marginLeft: 30, fontSize: 13, padding: "3px 0" }}>
          <span>{l.name}{l.meta && <span className="quiet"> · {l.meta}</span>}</span>
          <span className="mono quiet">{f(l.amount)}</span>
        </div>
      ))}
    </div>
  );
}

const asLines = (l: FreeLine[]) => l.map((x, i) => ({ key: `${x.kind}${x.id}${i}`, name: x.name, amount: x.amount, meta: x.date ? shortDate(x.date) : undefined }));

function Breakdown({ free, f, fin, envelopes, lateTotal, maybeTotal, onClose }: {
  free: Free; f: (v: number) => string; fin: (v: number) => string; envelopes: { id: string; name: string; amount: number }[]; lateTotal: number; maybeTotal: number; onClose: () => void;
}) {
  return (
    <Modal title="How Free to spend is worked out" onClose={onClose}>
      <ByAccount free={free} f={f} />
      <h3 className="label" style={{ marginTop: 22 }}>The whole sum</h3>
      <p className="quiet" style={{ marginTop: 0 }}>Everything you have and will get this month, minus everything that already has a job. Tap a line to see what's in it.</p>
      <Part sign="" label="Money in accounts now" total={free.inAccounts} f={f} note="Bank, cash and wallets, minus what cards owe"
        lines={free.accounts.map((a) => ({ key: a.id, name: a.name, amount: a.balance }))} />
      <Part sign="+" label="Income still coming" total={free.comingTotal} f={f} lines={asLines(free.coming)} />
      <Part sign="−" label="Minimums" total={free.minimums} f={f} lines={free.accounts.filter((a) => a.min > 0).map((a) => ({ key: a.id, name: a.name, amount: a.min }))} />
      <Part sign="−" label="Lineup needed by month end" total={free.lineupTotal} f={f} note="Each item's share up to month end; anything ending sooner counts in full" lines={asLines(free.lineup)} />
      <Part sign="−" label="Must-pay left" total={free.mustTotal} f={f} note="EMIs and fixed investments not yet paid this month" lines={asLines(free.must)} />
      <Part sign="−" label="Planned" total={free.plannedTotal} f={f} note="Planned expenses and this month's plans" lines={asLines(free.planned)} />
      <Part sign="−" label="Goals set aside" total={free.goalsTotal} f={f} lines={envelopes.map((g) => ({ key: g.id, name: g.name, amount: g.amount }))} />
      <div style={{ display: "grid", gridTemplateColumns: "22px 1fr auto", gap: 8, padding: "14px 0", borderBottom: "3px double var(--ruleStrong)", fontWeight: 600 }}>
        <span className="mono">=</span><span>Free to spend</span><span className="mono">{f(free.free)}</span>
      </div>
      <p>That's about <span className="mono">{f(free.perDay)}</span> a day for {free.daysLeft} {free.daysLeft === 1 ? "day" : "days"} (today included).</p>
      {(lateTotal > 0 || maybeTotal > 0) && (
        <>
          <h3 className="label" style={{ marginTop: 20 }}>Not counted</h3>
          {free.late.map((l, i) => <p key={`l${i}`} style={{ margin: "4px 0" }}>{l.name} (was due {l.date ? shortDate(l.date) : "earlier"}): <span className="mono">{fin(l.amount)}</span> if it arrives</p>)}
          {free.maybe.map((l, i) => <p key={`m${i}`} style={{ margin: "4px 0" }}>{l.name}: <span className="mono">{fin(l.amount)}</span> maybe</p>)}
        </>
      )}
      <p className="quiet" style={{ fontSize: 13 }}>Spending, lending and payments already made are out of your balances, so they're never taken off twice.</p>
    </Modal>
  );
}

/**
 * Where Free to spend sits, account by account: each spendable account's free part (balance − minimum − what is
 * held for things paid from it), cards' bills, and a line that adds back up to the big number:
 * accounts free − card bills + income still coming − holds not tied to an account − goals = Free to spend.
 */
function byAccount(free: Free) {
  const spend = free.accounts.filter((a) => a.kind !== "credit_card");
  const cards = free.accounts.filter((a) => a.kind === "credit_card");
  const accountsFree = spend.reduce((s, a) => s + a.free, 0);
  const cardsBill = cards.reduce((s, a) => s + a.free, 0);
  const tied = free.accounts.reduce((s, a) => s + a.held, 0);
  const unassigned = free.lineupTotal + free.mustTotal + free.plannedTotal - tied;
  return { spend, cards, accountsFree, cardsBill, unassigned };
}

function ByAccount({ free, f }: { free: Free; f: (v: number) => string }) {
  const { spend, cards, accountsFree, cardsBill, unassigned } = byAccount(free);
  if (!free.accounts.length) return null;
  const row = (sign: string, label: string, v: number, strong = false) => (
    <div style={{ display: "grid", gridTemplateColumns: "22px 1fr auto", gap: 8, fontSize: strong ? 15 : 13, padding: "3px 0", fontWeight: strong ? 600 : undefined }}>
      <span className="mono quiet">{sign}</span><span className={strong ? undefined : "quiet"}>{label}</span><span className="mono">{f(v)}</span>
    </div>
  );
  return (
    <>
      <h3 className="label" style={{ marginTop: 0 }}>By account</h3>
      <p className="quiet" style={{ marginTop: 0 }}>What is free in each account after its minimum and what is paid from it.</p>
      {spend.map((a) => (
        <div key={a.id} style={{ borderBottom: "1px solid var(--rule)", padding: "8px 0" }}>
          <div style={{ display: "flex", justifyContent: "space-between", gap: 10 }}>
            <span>{a.name}</span>
            <span className="mono" style={{ color: a.free < 0 ? "var(--ink-oxblood)" : undefined }}>{f(a.free)}</span>
          </div>
          <div className="quiet" style={{ fontSize: 12 }}>
            has <span className="mono">{f(a.balance)}</span>
            {a.min > 0 && <> · minimum <span className="mono">{f(a.min)}</span></>}
            {a.held > 0 && <> · <span className="mono">{f(a.held)}</span> for what is paid from it</>}
          </div>
          {a.short && <div style={{ fontSize: 12, color: "var(--ink-oxblood)" }}>Short by {f(-a.free)} for its own charges. Move money in before they go out.</div>}
        </div>
      ))}
      {cards.map((a) => (
        <div key={a.id} style={{ borderBottom: "1px solid var(--rule)", padding: "8px 0" }}>
          <div style={{ display: "flex", justifyContent: "space-between", gap: 10 }}>
            <span>{a.name}</span><span className="mono">−{f(a.free)}</span>
          </div>
          <div className="quiet" style={{ fontSize: 12 }}>
            owes <span className="mono">{f(Math.max(0, -a.balance))}</span> now{a.held > 0 && <> + <span className="mono">{f(a.held)}</span> still to land before the bill</>}
          </div>
        </div>
      ))}
      <div style={{ padding: "8px 0" }}>
        {row("", "Free in accounts", accountsFree)}
        {cards.length > 0 && row("−", "Card bills", cardsBill)}
        {free.comingTotal !== 0 && row("+", "Income still coming", free.comingTotal)}
        {unassigned !== 0 && row("−", "Held, not tied to an account", unassigned)}
        {free.goalsTotal !== 0 && row("−", "Kept in goals", free.goalsTotal)}
        {row("=", "Free to spend", free.free, true)}
      </div>
    </>
  );
}

function PerAccount({ free, f, onClose }: { free: Free; f: (v: number) => string; onClose: () => void }) {
  const held = [...free.lineup, ...free.must, ...free.planned];
  const unassigned = held.filter((l) => !l.accountId || !free.accounts.some((a) => a.id === l.accountId));
  return (
    <Modal title="Per account" onClose={onClose}>
      <p className="quiet" style={{ marginTop: 0 }}>Each thing is held in the account it's paid from.</p>
      {free.accounts.map((a) => {
        const mine = held.filter((l) => l.accountId === a.id);
        const card = a.kind === "credit_card";
        return (
          <div key={a.id} style={{ borderBottom: "1px solid var(--rule)", padding: "12px 0" }}>
            <div style={{ display: "flex", justifyContent: "space-between", gap: 10 }}>
              <strong>{a.name}</strong>
              <span className="mono">{f(a.balance)}</span>
            </div>
            {card ? (
              <p style={{ margin: "4px 0", fontSize: 13 }}>Owes <span className="mono">{f(Math.max(0, -a.balance))}</span> now{a.held ? <> + <span className="mono">{f(a.held)}</span> still to land on it</> : null} = bill about <span className="mono">{f(a.free)}</span></p>
            ) : (
              <p style={{ margin: "4px 0", fontSize: 13 }}>
                Minimum <span className="mono">{f(a.min)}</span> · Held <span className="mono">{f(a.held)}</span> · Free{" "}
                <span className="mono" style={{ color: a.free < 0 ? "var(--ink-oxblood)" : undefined }}>{f(a.free)}</span>
                {a.short && <strong style={{ color: "var(--ink-oxblood)" }}> · short by {f(-a.free)}</strong>}
              </p>
            )}
            {mine.map((l, i) => (
              <div key={i} style={{ display: "flex", justifyContent: "space-between", fontSize: 13, marginLeft: 14 }} className="quiet">
                <span>{l.name}{l.date ? ` · ${shortDate(l.date)}` : ""}</span><span className="mono">{f(l.amount)}</span>
              </div>
            ))}
          </div>
        );
      })}
      {unassigned.length > 0 && (
        <div style={{ padding: "12px 0" }}>
          <strong>Not tied to an account</strong>
          {unassigned.map((l, i) => (
            <div key={i} style={{ display: "flex", justifyContent: "space-between", fontSize: 13, marginLeft: 14 }} className="quiet">
              <span>{l.name}</span><span className="mono">{f(l.amount)}</span>
            </div>
          ))}
          <p className="quiet" style={{ fontSize: 12 }}>Set "paid from" on these in Lineup to see which account needs the money.</p>
        </div>
      )}
    </Modal>
  );
}

function MonthSheet({ first, f, onClose }: { first: MonthReport; f: (v: number) => string; onClose: () => void }) {
  const fd = useFreeData();
  const [month, setMonth] = useState(first.month);
  const r = useMemo(() => (fd && month !== first.month ? monthReport(fd, month, localToday()) : first), [fd, month, first]);
  const shift = (n: number) => setMonth(addMonths(`${month}-01`, n).slice(0, 7));
  const thisMonth = localToday().slice(0, 7);
  const row = (label: string, v: number, note?: string, strong?: boolean) => (
    <div style={{ borderBottom: "1px solid var(--rule)", padding: "10px 0" }}>
      <div style={{ display: "flex", justifyContent: "space-between", fontWeight: strong ? 600 : 400 }}><span>{label}</span><span className="mono">{f(v)}</span></div>
      {note && <div className="quiet" style={{ fontSize: 12 }}>{note}</div>}
    </div>
  );
  return (
    <Modal title={`${monthName(Number(month.slice(5)))} ${month.slice(0, 4)}`} onClose={onClose}>
      <div style={{ display: "flex", gap: 8, marginBottom: 12 }}>
        <button className="btn small" onClick={() => shift(-1)}>← Earlier</button>
        {month < thisMonth && <button className="btn small" onClick={() => shift(1)}>Later →</button>}
      </div>
      <p className="quiet" style={{ marginTop: 0 }}>What your money did this month.</p>
      {row("In", r.in, r.oneOff ? `${f(r.oneOff)} of it one-off` : "Income and refunds", true)}
      {row("Gone", r.gone, "Spent for good", true)}
      <div style={{ marginLeft: 16 }}>
        {row("Everyday spending", r.goneDaily)}
        {row("Lineup's share", r.goneLineup, "What this month's use of things that come round costs, whenever it's paid")}
        {row("Loan interest", r.interest)}
        {r.writtenOff > 0 && row("Written off", r.writtenOff, "Money friends owed you that you let go")}
      </div>
      {row("Debt down", r.debtDown, "Loan and EMI payments, minus interest", true)}
      {row("Built", r.built, "Put into investments and goals", true)}
      {row("Lent", r.lent, "Lent to friends, minus what came back", true)}
      {row("Transfers", r.transfers, "Between your own accounts, card bills included. Never spending.")}
    </Modal>
  );
}
