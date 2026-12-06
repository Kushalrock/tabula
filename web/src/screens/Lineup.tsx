// Lineup: everything money is already promised to. Three groups: Comes round (subscriptions, prepaid plans,
// things that run out, bills), I owe (loans, EMIs) and Investing (SIPs, funds). Each one's cost is held back
// from Free to spend before it happens (docs/MONEY-MODEL.md, "Lineup screen").

import { useMemo, useState, type ReactNode } from "react";
import type { Entry, Investment, LineupItem, MonthPlan, Owed } from "@tabula/schema";
import {
  KNOWN_CURRENCIES, accruedBy, addDays, addMonths, costPerMonth, dayInMonth, daysBetween, decimalsOf, emiLeft, extended, freeToSpend,
  investmentMustLeft, learnedInterval, localToday, newId, owedMustLeft, paidInMonth, parseAmount, planLeft, possibleRenewals,
} from "@tabula/shared";
import { store, useAll, useSettings } from "../store.ts";
import { monthName, shortDate, useMoney } from "../format.ts";
import { Field, Modal, Section } from "../ui.tsx";
import { useFreeData, nameOf } from "../plan.ts";
import { EntryRow } from "../EntryRow.tsx";
import { lineupRenewal, linkEffects, payTowards, type ForKind } from "../links.ts";

const KIND: Record<LineupItem["kind"], string> = { auto: "Charges itself", prepaid: "Prepaid", runs_out: "Runs out", bill: "Bill" };
const KIND_HINT: Record<LineupItem["kind"], string> = {
  auto: "Netflix, a card subscription: it takes the money on its own.",
  prepaid: "Jio, a VPS: you renew it when it ends.",
  runs_out: "Skincare, gas: an estimate of when you'll buy again.",
  bill: "Insurance, a yearly fee: due on a date.",
};
const DATE_LABEL: Record<LineupItem["kind"], string> = { auto: "Next charge on", prepaid: "Ends on", runs_out: "Probably runs out on", bill: "Due on" };
interface Option { label: string; days: number; amount: number }
const optionsOf = (i: LineupItem): Option[] => {
  try {
    return i.options ? (JSON.parse(i.options) as Option[]) : [];
  } catch {
    return [];
  }
};
const toText = (v: number | null | undefined, cur: string) => {
  if (!v) return "";
  const d = decimalsOf(cur);
  return d ? (v / 10 ** d).toFixed(d).replace(/\.?0+$/, "") : String(v);
};
const when = (date: string, today: string) => {
  const n = daysBetween(today, date);
  return n === 0 ? "today" : n === 1 ? "tomorrow" : n > 1 ? `in ${n} days` : n === -1 ? "yesterday" : `${-n} days ago`;
};
const monthYear = (date: string) => `${monthName(Number(date.slice(5, 7))).slice(0, 3)} ${date.slice(0, 4)}`;
const ordinal = (n: number) => `${n}${n % 10 === 1 && n !== 11 ? "st" : n % 10 === 2 && n !== 12 ? "nd" : n % 10 === 3 && n !== 13 ? "rd" : "th"}`;
const byName = <T extends { name: string }>(a: T, b: T) => a.name.localeCompare(b.name);

type Sheet =
  | { t: "new" }
  | { t: "lineup"; item: LineupItem | null }
  | { t: "owed"; item: Owed | null }
  | { t: "investment"; item: Investment | null }
  | { t: "renew"; item: LineupItem; entry?: Entry }
  | { t: "end"; item: LineupItem }
  | { t: "pay"; item: Owed }
  | { t: "putin"; item: Investment }
  | { t: "worth"; item: Investment }
  | { t: "takeout"; item: Investment }
  | { t: "history"; kind: ForKind; id: string; name: string }
  | { t: "plan" };

export function Lineup() {
  const settings = useSettings()!;
  const items = useAll("lineup_item");
  const owed = useAll("owed");
  const investments = useAll("investment");
  const plans = useAll("month_plan");
  const entries = useAll("entry");
  const fd = useFreeData();
  const money = useMoney();
  const base = settings.base_currency;
  const today = localToday();
  const month = today.slice(0, 7);
  const [sheet, setSheet] = useState<Sheet | null>(null);
  const [showClosed, setShowClosed] = useState(false);
  const free = useMemo(() => (fd ? freeToSpend(fd, today) : null), [fd, today]);
  const f = (v: number, cur = base) => money(v, cur, { minor: "never" });

  const lineup = items.filter((i) => i.active).sort((a, b) => (a.ends_on < b.ends_on ? -1 : 1));
  const paused = items.filter((i) => !i.active).sort(byName);
  const owing = owed.filter((o) => o.active).sort(byName);
  const closedOwed = owed.filter((o) => !o.active).sort(byName);
  const investing = investments.filter((i) => i.active).sort(byName);
  const stopped = investments.filter((i) => !i.active).sort(byName);
  const thisMonthPlans = plans.filter((p) => p.month === month);

  const neededBy = (kind: string, id: string) =>
    (free ? [...free.lineup, ...free.must, ...free.planned] : []).filter((l) => (l.kind === kind && l.id === id) || (l.kind === "plan" && thisMonthPlans.some((p) => p.id === l.id && p.target_id === id))).reduce((s, l) => s + l.amount, 0);
  const needed = free ? free.lineupTotal + free.mustTotal + free.planned.filter((l) => l.kind === "plan").reduce((s, l) => s + l.amount, 0) : 0;
  const perMonth = {
    lineup: lineup.filter((i) => i.currency === base).reduce((s, i) => s + costPerMonth(i), 0),
    owed: owing.filter((o) => o.currency === base && o.left > 0).reduce((s, o) => s + Math.min(o.must_amount, o.left), 0),
    investing: investing.filter((i) => i.currency === base && i.mode === "fixed").reduce((s, i) => s + i.amount, 0),
  };
  const costs = perMonth.lineup + perMonth.owed + perMonth.investing;
  const empty = items.length + owed.length + investments.length === 0;

  return (
    <>
      <div style={{ display: "flex", alignItems: "baseline", justifyContent: "space-between", gap: 12, flexWrap: "wrap" }}>
        <h1 className="title">Lineup</h1>
        <div style={{ display: "flex", gap: 8 }}>
          {(owing.length > 0 || investing.length > 0) && <button className="btn small" onClick={() => setSheet({ t: "plan" })}>Plan this month</button>}
          <button className="btn small primary" onClick={() => setSheet({ t: "new" })}>New</button>
        </div>
      </div>
      <p className="sentence" style={{ maxWidth: "none" }}>
        Needed by month end <span className="mono">{f(needed)}</span> · costs you <span className="mono">{f(costs)}</span> / month
      </p>
      <p className="quiet" style={{ marginTop: -18 }}>
        Everything your money is already promised to. What's needed by month end is held back, so it's never counted as free to spend.
        {costs > 0 && <> Comes round {f(perMonth.lineup)} · I owe {f(perMonth.owed)} · Investing {f(perMonth.investing)} a month.</>}
      </p>
      {empty && (
        <div className="empty" style={{ marginTop: 24 }}>
          Add your subscriptions, prepaid plans, loans and SIPs. <button className="btn small primary" style={{ marginLeft: 8 }} onClick={() => setSheet({ t: "new" })}>New</button>
        </div>
      )}

      <Section title="Comes round" action={<span className="quiet mono" style={{ fontSize: 13 }}>{f(perMonth.lineup)} / month</span>}>
        {lineup.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>Subscriptions, prepaid plans (Jio, a VPS), things that run out (skincare) and yearly bills.</p>}
        {lineup.map((i) => <LineupRow key={i.id} item={i} entries={entries} need={neededBy("lineup", i.id)} today={today} open={setSheet} />)}
        {showClosed && paused.map((i) => <LineupRow key={i.id} item={i} entries={entries} need={0} today={today} open={setSheet} />)}
      </Section>

      <Section title="I owe" action={<span className="quiet mono" style={{ fontSize: 13 }}>{f(perMonth.owed)} / month</span>}>
        {owing.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>Loans and EMIs. Enter what's left and what you must pay each month.</p>}
        {owing.map((o) => <OwedRow key={o.id} item={o} entries={entries} plan={thisMonthPlans.find((p) => p.target_kind === "owed" && p.target_id === o.id)} need={neededBy("owed", o.id)} today={today} open={setSheet} />)}
        {showClosed && closedOwed.map((o) => <OwedRow key={o.id} item={o} entries={entries} need={0} today={today} open={setSheet} />)}
      </Section>

      <Section title="Investing" action={<span className="quiet mono" style={{ fontSize: 13 }}>{f(perMonth.investing)} / month fixed</span>}>
        {investing.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>SIPs, funds, FDs, gold: what you put in, and what it's worth when you check.</p>}
        {investing.map((v) => <InvestRow key={v.id} item={v} entries={entries} plan={thisMonthPlans.find((p) => p.target_kind === "investment" && p.target_id === v.id)} need={neededBy("investment", v.id)} today={today} open={setSheet} />)}
        {showClosed && stopped.map((v) => <InvestRow key={v.id} item={v} entries={entries} need={0} today={today} open={setSheet} />)}
      </Section>

      {paused.length + closedOwed.length + stopped.length > 0 && (
        <button className="btn small" style={{ marginTop: 16 }} onClick={() => setShowClosed(!showClosed)}>
          {showClosed ? "Hide paused and closed" : `Show paused and closed (${paused.length + closedOwed.length + stopped.length})`}
        </button>
      )}

      {sheet?.t === "new" && <NewSheet onPick={(t) => setSheet(t === "lineup" ? { t, item: null } : t === "owed" ? { t, item: null } : { t: "investment", item: null })} onClose={() => setSheet(null)} />}
      {sheet?.t === "lineup" && <LineupForm item={sheet.item} onDone={() => setSheet(null)} />}
      {sheet?.t === "owed" && <OwedForm item={sheet.item} onDone={() => setSheet(null)} />}
      {sheet?.t === "investment" && <InvestForm item={sheet.item} onDone={() => setSheet(null)} />}
      {sheet?.t === "renew" && <RenewForm item={sheet.item} entry={sheet.entry} onDone={() => setSheet(null)} />}
      {sheet?.t === "end" && <EndDateForm item={sheet.item} onDone={() => setSheet(null)} />}
      {sheet?.t === "pay" && <PayOwedForm item={sheet.item} onDone={() => setSheet(null)} />}
      {sheet?.t === "putin" && <PutInForm item={sheet.item} onDone={() => setSheet(null)} />}
      {sheet?.t === "worth" && <WorthForm item={sheet.item} onDone={() => setSheet(null)} />}
      {sheet?.t === "takeout" && <TakeOutForm item={sheet.item} onDone={() => setSheet(null)} />}
      {sheet?.t === "history" && <History kind={sheet.kind} id={sheet.id} name={sheet.name} onDone={() => setSheet(null)} />}
      {sheet?.t === "plan" && <PlanSheet onDone={() => setSheet(null)} />}
    </>
  );
}

/** A row that opens its actions when tapped. */
function Row({ title, meta, right, below, actions, quick, dim }: { title: ReactNode; meta: string; right: ReactNode; below?: ReactNode; actions: ReactNode; quick?: ReactNode; dim?: boolean }) {
  const [open, setOpen] = useState(false);
  return (
    <div style={{ padding: "14px 0", borderBottom: "1px solid var(--rule)", opacity: dim ? 0.55 : 1 }}>
      <div role="button" tabIndex={0} aria-expanded={open} onClick={() => setOpen(!open)} onKeyDown={(e) => e.key === "Enter" && setOpen(!open)}
        style={{ display: "flex", justifyContent: "space-between", gap: 12, cursor: "pointer" }}>
        <div style={{ minWidth: 0 }}>
          <div className="name" style={{ fontSize: 16 }}>{title}</div>
          <div className="meta label" style={{ marginTop: 2 }}>{meta}</div>
        </div>
        <div style={{ textAlign: "right", whiteSpace: "nowrap" }}>{right}</div>
      </div>
      {below}
      <div style={{ display: "flex", gap: 6, flexWrap: "wrap", marginTop: 10 }}>
        {quick}
        {open && actions}
        {!open && <button className="btn small" onClick={() => setOpen(true)}>{quick ? "More…" : "Actions…"}</button>}
      </div>
    </div>
  );
}

function Progress({ value, of }: { value: number; of: number }) {
  const pct = of > 0 ? Math.min(100, Math.max(0, Math.round((value / of) * 100))) : 0;
  return <div className="bar" style={{ margin: "10px 0 4px", maxWidth: 520 }} title={`${pct}%`}><span style={{ width: `${pct}%` }} /></div>;
}

function LineupRow({ item: i, entries, need, today, open }: { item: LineupItem; entries: Entry[]; need: number; today: string; open: (s: Sheet) => void }) {
  const money = useMoney();
  const accounts = useAll("account");
  const f = (v: number) => money(v, i.currency, { minor: "never" });
  const est = i.kind === "runs_out" ? "~" : "";
  const accrued = accruedBy(i, today);
  const left = daysBetween(today, i.ends_on);
  const due = i.active && left <= i.remind_days;
  const found = useMemo(() => possibleRenewals(i, entries).filter((e) => !e.for_kind && e.source !== "auto"), [i, entries]);
  const learned = i.kind === "runs_out" ? learnedInterval(i, entries) : null;
  const dateText = i.kind === "auto" ? `charges ${shortDate(i.ends_on)}` : i.kind === "runs_out" ? `runs out ~${shortDate(i.ends_on)}` : i.kind === "bill" ? `due ${shortDate(i.ends_on)}` : `ends ${shortDate(i.ends_on)}`;
  const set = (fields: Partial<LineupItem>) => store.write([{ entity: "lineup_item", record: { id: i.id, ...fields } }]);
  const last = found[found.length - 1];
  return (
    <Row
      dim={!i.active}
      title={<>{i.name}{!i.active && <span className="quiet"> · paused</span>}</>}
      meta={[KIND[i.kind], i.active ? `${dateText} (${when(i.ends_on, today)})` : null, nameOf(accounts, i.account_id) || null, `every ${est}${i.usual_days} days`].filter(Boolean).join(" · ")}
      right={<>
        <div className="mono">{est}{f(costPerMonth(i))} <span className="quiet" style={{ fontSize: 12 }}>/ month</span></div>
        {need > 0 && <div className="quiet" style={{ fontSize: 12 }}>{f(need)} by month end</div>}
      </>}
      below={i.active && <>
        <Progress value={accrued} of={i.usual_amount} />
        <div className="quiet" style={{ fontSize: 13 }}>
          {f(accrued)} of {f(i.usual_amount)} used so far{i.note && !i.note.startsWith("entry:") ? ` · ${i.note}` : ""}{learned ? ` · you usually buy every ${learned} days` : ""}
        </div>
        {last && i.kind !== "auto" && (
          <p style={{ margin: "8px 0 0", fontSize: 13 }}>
            Paid {money(last.amount, last.currency)} on {shortDate(last.date)}. Was that this one?{" "}
            <button className="btn small" onClick={() => open({ t: "renew", item: i, entry: last })}>Yes, count it</button>
          </p>
        )}
      </>}
      quick={i.active && due ? <button className="btn small primary" onClick={() => open({ t: "renew", item: i })}>{i.kind === "runs_out" ? "Ran out · bought again" : i.kind === "auto" ? "Paid" : "Renew"}</button> : undefined}
      actions={i.active ? <>
        {!due && <button className="btn small primary" onClick={() => open({ t: "renew", item: i })}>{i.kind === "runs_out" ? "Ran out · bought again" : i.kind === "auto" ? "Paid" : "Paid / Renew"}</button>}
        {[7, 15, 30].map((d) => <button key={d} className="btn small" title="It lasts longer: same cost spread over more days" onClick={() => set(extended(i, d))}>+{d} days</button>)}
        <button className="btn small" onClick={() => open({ t: "end", item: i })}>Change end date</button>
        <button className="btn small" onClick={() => open({ t: "lineup", item: i })}>Edit</button>
        <button className="btn small" onClick={() => set({ active: false })}>Pause</button>
        <button className="btn small" onClick={() => open({ t: "history", kind: "lineup", id: i.id, name: i.name })}>History</button>
      </> : <>
        <button className="btn small primary" onClick={() => set({ active: true })}>Resume</button>
        <button className="btn small" onClick={() => open({ t: "lineup", item: i })}>Edit</button>
        <button className="btn small" onClick={() => open({ t: "history", kind: "lineup", id: i.id, name: i.name })}>History</button>
      </>}
    />
  );
}

function PlanLine({ plan, entries }: { plan?: MonthPlan; entries: Entry[] }) {
  const money = useMoney();
  const settings = useSettings()!;
  const owed = useAll("owed");
  const investments = useAll("investment");
  if (!plan) return null;
  const left = planLeft(plan, entries, owed, investments);
  const done = plan.amount - left;
  const f = (v: number) => money(v, settings.base_currency, { minor: "never" });
  return (
    <div style={{ fontSize: 13, marginTop: 6 }}>
      <Progress value={done} of={plan.amount} />
      Plan this month: {f(plan.amount)} extra · {plan.closed ? "done" : left > 0 ? `${f(done)} paid, ${f(left)} to go` : "all paid"}
      {!plan.closed && <button className="btn small" style={{ marginLeft: 8, height: 30 }} onClick={() => store.write([{ entity: "month_plan", record: { id: plan.id, closed: true } }])}>Done for this month</button>}
    </div>
  );
}

function OwedRow({ item: o, entries, plan, need, today, open }: { item: Owed; entries: Entry[]; plan?: MonthPlan; need: number; today: string; open: (s: Sheet) => void }) {
  const money = useMoney();
  const accounts = useAll("account");
  const f = (v: number) => money(v, o.currency, { minor: "never" });
  const month = today.slice(0, 7);
  const paid = paidInMonth(entries, "owed", o.id, month);
  const mustLeft = owedMustLeft(o, entries, month);
  const dueDate = o.due_day ? dayInMonth(today, o.due_day) : null;
  // Last instalment: counted on from the last month already covered (this one if paid, the paid-ahead month if any).
  const coveredTo = o.paid_until && o.paid_until >= today ? o.paid_until : mustLeft === 0 ? today : addMonths(today, -1);
  const lastMonth = o.kind === "emi" && o.months_left ? addMonths(coveredTo, o.months_left) : null;
  const set = (fields: Partial<Owed>) => store.write([{ entity: "owed", record: { id: o.id, ...fields } }]);
  return (
    <Row
      dim={!o.active}
      title={<>{o.name}{!o.active && <span className="quiet"> · closed</span>}</>}
      meta={[
        o.kind === "emi" ? `EMI ${f(o.must_amount)} / month` : o.must_amount > 0 ? `No fixed end · must pay ${f(o.must_amount)} / month` : "No fixed end",
        o.due_day ? `due the ${ordinal(o.due_day)}` : null,
        o.kind === "emi" && o.months_left ? `${o.months_left} ${o.months_left === 1 ? "month" : "months"} left` : null,
        lastMonth ? `ends ${monthYear(lastMonth)}` : null,
        o.paid_until ? `paid ahead till ${monthYear(o.paid_until)}` : null,
        nameOf(accounts, o.account_id) || null,
      ].filter(Boolean).join(" · ")}
      right={<>
        <div className="mono">{f(o.left)} <span className="quiet" style={{ fontSize: 12 }}>left</span></div>
        {need > 0 && <div className="quiet" style={{ fontSize: 12 }}>{f(need)} by month end</div>}
      </>}
      below={o.active && <>
        <div className="quiet" style={{ fontSize: 13, marginTop: 6 }}>
          {o.left <= 0 ? "Paid off. Close it when you're ready."
            : mustLeft > 0 ? `${f(mustLeft)} to pay this month${dueDate ? `, due ${shortDate(dueDate)} (${when(dueDate, today)})` : ""}${paid ? ` · ${f(paid)} paid` : ""}`
            : paid > 0 ? `${f(paid)} paid this month` : "Nothing forced this month"}
          {o.usual_amount ? ` · you usually pay ${f(o.usual_amount)}` : ""}
        </div>
        <PlanLine plan={plan} entries={entries} />
      </>}
      quick={o.active && mustLeft > 0 ? <button className="btn small primary" onClick={() => open({ t: "pay", item: o })}>Pay</button> : undefined}
      actions={o.active ? <>
        {mustLeft <= 0 && o.left > 0 && <button className="btn small primary" onClick={() => open({ t: "pay", item: o })}>Pay</button>}
        <button className="btn small" onClick={() => open({ t: "owed", item: o })}>Edit</button>
        <button className="btn small" onClick={() => confirm(`Close ${o.name}? It stops being counted.`) && set({ active: false })}>Close</button>
        <button className="btn small" onClick={() => open({ t: "history", kind: "owed", id: o.id, name: o.name })}>History</button>
      </> : <>
        <button className="btn small" onClick={() => set({ active: true })}>Reopen</button>
        <button className="btn small" onClick={() => open({ t: "history", kind: "owed", id: o.id, name: o.name })}>History</button>
      </>}
    />
  );
}

function InvestRow({ item: v, entries, plan, need, today, open }: { item: Investment; entries: Entry[]; plan?: MonthPlan; need: number; today: string; open: (s: Sheet) => void }) {
  const money = useMoney();
  const accounts = useAll("account");
  const f = (x: number) => money(x, v.currency, { minor: "never" });
  const month = today.slice(0, 7);
  const paid = paidInMonth(entries, "investment", v.id, month);
  const mustLeft = investmentMustLeft(v, entries, month);
  const gain = v.worth != null ? v.worth - v.put_in : null;
  const set = (fields: Partial<Investment>) => store.write([{ entity: "investment", record: { id: v.id, ...fields } }]);
  return (
    <Row
      dim={!v.active}
      title={<>{v.name}{!v.active && <span className="quiet"> · stopped</span>}</>}
      meta={[v.mode === "fixed" ? `Fixed ${f(v.amount)} every month${v.day ? ` on the ${ordinal(v.day)}` : ""}` : `When I choose · usually ${f(v.amount)}`, v.paid_until ? `paid ahead till ${monthYear(v.paid_until)}` : null, nameOf(accounts, v.account_id) || null].filter(Boolean).join(" · ")}
      right={<>
        <div className="mono">{f(v.put_in)} <span className="quiet" style={{ fontSize: 12 }}>put in</span></div>
        {v.worth != null && <div className="mono" style={{ fontSize: 13 }}>worth {f(v.worth)}{gain ? <span className="quiet"> ({gain > 0 ? "+" : "−"}{f(Math.abs(gain))})</span> : null}</div>}
        {need > 0 && <div className="quiet" style={{ fontSize: 12 }}>{f(need)} by month end</div>}
      </>}
      below={v.active && <>
        <div className="quiet" style={{ fontSize: 13, marginTop: 6 }}>
          {mustLeft > 0 ? `${f(mustLeft)} to put in this month${v.day ? `, ${shortDate(dayInMonth(today, v.day))}` : ""}` : paid > 0 ? `${f(paid)} put in this month` : "Nothing put in this month"}
          {v.worth_on ? ` · worth checked ${shortDate(v.worth_on)}` : ""}
        </div>
        <PlanLine plan={plan} entries={entries} />
      </>}
      quick={v.active && mustLeft > 0 ? <button className="btn small primary" onClick={() => open({ t: "putin", item: v })}>Put in</button> : undefined}
      actions={v.active ? <>
        {mustLeft <= 0 && <button className="btn small primary" onClick={() => open({ t: "putin", item: v })}>Put in</button>}
        <button className="btn small" onClick={() => open({ t: "worth", item: v })}>Update worth</button>
        <button className="btn small" onClick={() => open({ t: "takeout", item: v })}>Take money out</button>
        <button className="btn small" onClick={() => open({ t: "investment", item: v })}>Edit</button>
        <button className="btn small" onClick={() => set({ active: false })}>Stop</button>
        <button className="btn small" onClick={() => open({ t: "history", kind: "investment", id: v.id, name: v.name })}>History</button>
      </> : <>
        <button className="btn small" onClick={() => set({ active: true })}>Resume</button>
        <button className="btn small" onClick={() => open({ t: "history", kind: "investment", id: v.id, name: v.name })}>History</button>
      </>}
    />
  );
}

function NewSheet({ onPick, onClose }: { onPick: (t: "lineup" | "owed" | "investment") => void; onClose: () => void }) {
  const choice = (t: "lineup" | "owed" | "investment", title: string, hint: string) => (
    <button className="card" onClick={() => onPick(t)} style={{ display: "block", width: "100%", textAlign: "left", cursor: "pointer", padding: 20, marginBottom: 12, color: "var(--ink)" }}>
      <div className="serif" style={{ fontSize: 26 }}>{title}</div>
      <div className="quiet" style={{ fontSize: 14 }}>{hint}</div>
    </button>
  );
  return (
    <Modal title="What is it?" onClose={onClose}>
      {choice("lineup", "Comes round again", "Subscriptions, prepaid plans, things that run out, yearly bills")}
      {choice("owed", "I owe it", "A loan, an EMI, a card EMI")}
      {choice("investment", "I'm investing", "A SIP, a mutual fund, an FD, gold")}
    </Modal>
  );
}

function AccountSelect({ value, onChange, empty }: { value: string; onChange: (v: string) => void; empty?: string }) {
  const accounts = useAll("account").filter((a) => !a.archived).sort((a, b) => a.sort - b.sort);
  return (
    <select className="input" value={value} onChange={(e) => onChange(e.target.value)}>
      {empty !== undefined && <option value="">{empty}</option>}
      {accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
    </select>
  );
}

function LineupForm({ item, onDone }: { item: LineupItem | null; onDone: () => void }) {
  const settings = useSettings()!;
  const money = useMoney();
  const categories = useAll("category").filter((c) => !c.archived && c.direction === "expense");
  const today = localToday();
  const [name, setName] = useState(item?.name ?? "");
  const [kind, setKind] = useState<LineupItem["kind"]>(item?.kind ?? "auto");
  const [currency, setCurrency] = useState(item?.currency ?? settings.base_currency);
  const [amount, setAmount] = useState(toText(item?.usual_amount, currency));
  const [extra, setExtra] = useState("");
  const [extraWhat, setExtraWhat] = useState("GST/fees");
  const [days, setDays] = useState(String(item?.usual_days ?? 30));
  const [endsOn, setEndsOn] = useState(item?.ends_on ?? addDays(today, 30));
  const [account, setAccount] = useState(item?.account_id ?? settings.default_account_id ?? "");
  const [category, setCategory] = useState(item?.category_id ?? "");
  const [match, setMatch] = useState(item?.match ?? "");
  const [remind, setRemind] = useState(String(item?.remind_days ?? 3));
  const [opts, setOpts] = useState<Option[]>(item ? optionsOf(item) : []);
  const [error, setError] = useState<string | null>(null);
  const price = parseAmount(amount.trim(), currency) ?? 0;
  const plus = parseAmount(extra.trim(), currency) ?? 0;
  const total = price + plus;
  const d = Math.max(1, Number(days) || 30);
  const save = async () => {
    if (!name.trim()) return setError("Give it a name.");
    if (!total && kind !== "runs_out") return setError("Add what it costs.");
    const started = item && item.started_on < endsOn ? item.started_on : addDays(endsOn, -d);
    const note = plus ? `${money(price, currency)} + ${money(plus, currency)} ${extraWhat.trim()}`.trim() : (item?.note ?? null);
    await store.write([{
      entity: "lineup_item",
      record: {
        id: item?.id ?? newId(), name: name.trim(), kind, ends_on: endsOn, started_on: started, usual_amount: total, usual_days: d, currency,
        options: opts.filter((o) => o.days > 0).length ? JSON.stringify(opts.filter((o) => o.days > 0)) : null,
        match: match.trim().toLowerCase() || name.trim().toLowerCase(), account_id: account || null, category_id: category || null,
        remind_days: Math.max(0, Number(remind) || 0), set_aside: item?.set_aside ?? 0, active: item?.active ?? true, note,
      },
    }]);
    onDone();
  };
  return (
    <Modal title={item ? item.name : "Comes round again"} onClose={onDone}>
      {error && <p className="error">{error}</p>}
      <Field label="Name"><input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus placeholder={kind === "runs_out" ? "Sunscreen" : kind === "prepaid" ? "Jio prepaid" : "Netflix"} /></Field>
      <div className="field">
        <span className="label">Kind</span>
        <div className="seg" role="group" style={{ flexWrap: "wrap" }}>
          {(Object.keys(KIND) as LineupItem["kind"][]).map((k) => <button key={k} aria-pressed={kind === k} onClick={() => setKind(k)}>{KIND[k]}</button>)}
        </div>
        <span className="quiet" style={{ fontSize: 13 }}>{KIND_HINT[kind]}</span>
      </div>
      <div className="form-grid">
        <Field label={kind === "runs_out" ? "Usually costs (a guess is fine)" : "Costs"}><input className="input mono" value={amount} onChange={(e) => setAmount(e.target.value)} placeholder="400" /></Field>
        <Field label="Plus extra charges (optional)"><input className="input mono" value={extra} onChange={(e) => setExtra(e.target.value)} placeholder="17" /></Field>
        {plus > 0 && <Field label="The extra is"><input className="input" value={extraWhat} onChange={(e) => setExtraWhat(e.target.value)} /></Field>}
      </div>
      {plus > 0 && <p className="quiet" style={{ marginTop: -8 }}>Counted as <span className="mono">{money(total, currency)}</span> each time.</p>}
      <div className="field">
        <span className="label">{kind === "runs_out" ? "Lasts about (days)" : "Every (days)"}</span>
        <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
          <input className="input mono" style={{ width: 90 }} value={days} onChange={(e) => setDays(e.target.value.replace(/\D/g, ""))} />
          {[[30, "a month"], [84, "84 days"], [90, "3 months"], [365, "a year"]].map(([n, l]) => (
            <button key={n} className="btn small" aria-pressed={d === n} style={d === n ? { background: "var(--ink)", color: "var(--bg)" } : undefined} onClick={() => setDays(String(n))}>{l}</button>
          ))}
        </div>
      </div>
      <div className="form-grid">
        <Field label={DATE_LABEL[kind]}><input className="input" type="date" value={endsOn} onChange={(e) => setEndsOn(e.target.value)} /></Field>
        <Field label={kind === "auto" ? "Charged to" : "Usually paid from"}><AccountSelect value={account} onChange={setAccount} empty="—" /></Field>
        <Field label="Category (optional)">
          <select className="input" value={category} onChange={(e) => setCategory(e.target.value)}><option value="">—</option>{categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select>
        </Field>
        <Field label="Remind days before"><input className="input mono" value={remind} onChange={(e) => setRemind(e.target.value.replace(/\D/g, ""))} /></Field>
        <Field label="Words in its payments"><input className="input" value={match} onChange={(e) => setMatch(e.target.value)} placeholder={name.trim().toLowerCase() || "netflix"} /></Field>
        <Field label="Currency"><select className="input" value={currency} onChange={(e) => setCurrency(e.target.value)}>{KNOWN_CURRENCIES.map((c) => <option key={c}>{c}</option>)}</select></Field>
      </div>
      {kind === "prepaid" && (
        <details style={{ marginBottom: 16 }}>
          <summary className="label" style={{ cursor: "pointer" }}>Other plans you could pick ({opts.length})</summary>
          {opts.map((o, k) => (
            <div key={k} style={{ display: "flex", gap: 6, margin: "6px 0" }}>
              <input className="input" style={{ flex: 2 }} value={o.label} placeholder="1 year" onChange={(e) => setOpts(opts.map((x, j) => (j === k ? { ...x, label: e.target.value } : x)))} />
              <input className="input mono" style={{ width: 90 }} value={o.days || ""} placeholder="days" onChange={(e) => setOpts(opts.map((x, j) => (j === k ? { ...x, days: Number(e.target.value.replace(/\D/g, "")) } : x)))} />
              <input className="input mono" style={{ width: 110 }} value={toText(o.amount, currency)} placeholder="price" onChange={(e) => setOpts(opts.map((x, j) => (j === k ? { ...x, amount: parseAmount(e.target.value, currency) ?? 0 } : x)))} />
              <button className="btn small" onClick={() => setOpts(opts.filter((_, j) => j !== k))} aria-label="Remove">×</button>
            </div>
          ))}
          <button className="btn small" style={{ marginTop: 6 }} onClick={() => setOpts([...opts, { label: "", days: 0, amount: 0 }])}>Add a plan</button>
        </details>
      )}
      {total > 0 && <p className="quiet">That's about <span className="mono">{money(costPerMonth({ usual_amount: total, usual_days: d }), currency, { minor: "never" })}</span> a month.</p>}
      <div style={{ display: "flex", gap: 10 }}>
        <button className="btn primary" onClick={save}>Save</button>
        {item && <button className="btn" onClick={async () => { if (confirm(`Delete ${item.name}? Its payments stay in the ledger.`)) { await store.remove("lineup_item", item.id); onDone(); } }}>Delete</button>}
      </div>
    </Modal>
  );
}

export function OwedForm({ item, onDone }: { item: Owed | null; onDone: () => void }) {
  const settings = useSettings()!;
  const money = useMoney();
  const today = localToday();
  const cur = item?.currency ?? settings.base_currency;
  const [name, setName] = useState(item?.name ?? "");
  const [kind, setKind] = useState<Owed["kind"]>(item?.kind ?? "emi");
  const [monthly, setMonthly] = useState(toText(item?.must_amount, cur));
  const [months, setMonths] = useState(item?.months_left ? String(item.months_left) : "");
  const [leftText, setLeftText] = useState(toText(item?.left, cur));
  const [dueDay, setDueDay] = useState(item?.due_day ? String(item.due_day) : "");
  const [usual, setUsual] = useState(toText(item?.usual_amount, cur));
  const [account, setAccount] = useState(item?.account_id ?? "");
  const [remind, setRemind] = useState(String(item?.remind_days ?? 3));
  const [error, setError] = useState<string | null>(null);
  const must = parseAmount(monthly.trim(), cur) ?? 0;
  const n = Number(months) || 0;
  const emiTotal = emiLeft(must, n);
  const save = async () => {
    if (!name.trim()) return setError("Give it a name.");
    const day = Number(dueDay) >= 1 && Number(dueDay) <= 31 ? Number(dueDay) : null;
    let left: number;
    if (kind === "emi") {
      if (!must || !n) return setError("Add the monthly EMI and how many months are left.");
      // Keep what's left (extra payments included) unless the EMI or the months changed, or it was typed in.
      const typedLeft = item && item.kind === "emi" && leftText !== toText(item.left, cur) ? parseAmount(leftText.trim(), cur) : null;
      left = typedLeft ?? (item && item.kind === "emi" && item.must_amount === must && item.months_left === n ? item.left : emiTotal);
    } else {
      const l = parseAmount(leftText.trim(), cur);
      if (l === null) return setError("Add how much is left now.");
      left = l;
    }
    await store.write([{
      entity: "owed",
      record: {
        id: item?.id ?? newId(), name: name.trim(), kind, left, must_amount: must, due_day: day, months_left: kind === "emi" ? n : null,
        usual_amount: parseAmount(usual.trim(), cur), currency: cur, account_id: account || null, remind_days: Math.max(0, Number(remind) || 0),
        active: item?.active ?? true, note: item?.note ?? null,
      },
    }]);
    onDone();
  };
  return (
    <Modal title={item ? item.name : "I owe it"} onClose={onDone}>
      {error && <p className="error">{error}</p>}
      <Field label="Name"><input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus placeholder={kind === "emi" ? "Phone EMI" : "Education loan"} /></Field>
      <div className="field">
        <span className="label">Kind</span>
        <div className="seg" role="group">
          <button aria-pressed={kind === "emi"} onClick={() => setKind("emi")}>EMI</button>
          <button aria-pressed={kind === "open"} onClick={() => setKind("open")}>No fixed end</button>
        </div>
        <span className="quiet" style={{ fontSize: 13 }}>{kind === "emi" ? "The same amount every month for a known number of months." : "A loan where you tell Tabula what's left after each payment."}</span>
      </div>
      <div className="form-grid">
        {kind === "emi" ? (
          <>
            <Field label="Every month"><input className="input mono" value={monthly} onChange={(e) => setMonthly(e.target.value)} placeholder="2500" /></Field>
            <Field label="Months left"><input className="input mono" value={months} onChange={(e) => setMonths(e.target.value.replace(/\D/g, ""))} placeholder="10" /></Field>
            {item?.kind === "emi" && <Field label="Left now (as the lender says)"><input className="input mono" value={leftText} onChange={(e) => setLeftText(e.target.value)} /></Field>}
          </>
        ) : (
          <>
            <Field label="Left now"><input className="input mono" value={leftText} onChange={(e) => setLeftText(e.target.value)} placeholder="450000" /></Field>
            <Field label="Must pay each month (0 if nothing)"><input className="input mono" value={monthly} onChange={(e) => setMonthly(e.target.value)} placeholder="0" /></Field>
          </>
        )}
      </div>
      {kind === "emi" && must > 0 && n > 0 && (
        <p style={{ marginTop: -6 }}><span className="mono">{money(emiTotal, cur, { minor: "never" })}</span> left, ends {monthYear(addMonths(today, n - 1))}.</p>
      )}
      <div className="form-grid">
        <Field label="Due on day"><input className="input mono" value={dueDay} onChange={(e) => setDueDay(e.target.value.replace(/\D/g, ""))} placeholder="5" /></Field>
        <Field label="Paid from, or the card it's on"><AccountSelect value={account} onChange={setAccount} empty="—" /></Field>
        <Field label="Usually I pay a month (optional)"><input className="input mono" value={usual} onChange={(e) => setUsual(e.target.value)} placeholder={toText(must, cur) || "10000"} /></Field>
        <Field label="Remind days before"><input className="input mono" value={remind} onChange={(e) => setRemind(e.target.value.replace(/\D/g, ""))} /></Field>
      </div>
      <p className="quiet" style={{ fontSize: 13, marginTop: 0 }}>The must-pay part is held back from Free to spend each month. Anything you choose to pay on top goes in "Plan this month".</p>
      <div style={{ display: "flex", gap: 10 }}>
        <button className="btn primary" onClick={save}>Save</button>
        {item && <button className="btn" onClick={async () => { if (confirm(`Delete ${item.name}? Its payments stay in the ledger.`)) { await store.remove("owed", item.id); onDone(); } }}>Delete</button>}
      </div>
    </Modal>
  );
}

function InvestForm({ item, onDone }: { item: Investment | null; onDone: () => void }) {
  const settings = useSettings()!;
  const today = localToday();
  const cur = item?.currency ?? settings.base_currency;
  const [name, setName] = useState(item?.name ?? "");
  const [mode, setMode] = useState<Investment["mode"]>(item?.mode ?? "fixed");
  const [amount, setAmount] = useState(toText(item?.amount, cur));
  const [day, setDay] = useState(item?.day ? String(item.day) : "");
  const [account, setAccount] = useState(item?.account_id ?? settings.default_account_id ?? "");
  const [putIn, setPutIn] = useState(toText(item?.put_in, cur));
  const [worth, setWorth] = useState(toText(item?.worth, cur));
  const [error, setError] = useState<string | null>(null);
  const save = async () => {
    if (!name.trim()) return setError("Give it a name.");
    const a = parseAmount(amount.trim(), cur) ?? 0;
    if (mode === "fixed" && !a) return setError("Add the monthly amount.");
    const w = worth.trim() ? parseAmount(worth.trim(), cur) : null;
    const d = Number(day) >= 1 && Number(day) <= 31 ? Number(day) : null;
    await store.write([{
      entity: "investment",
      record: {
        id: item?.id ?? newId(), name: name.trim(), mode, amount: a, day: mode === "fixed" ? d : null, currency: cur, account_id: account || null,
        put_in: parseAmount(putIn.trim(), cur) ?? 0, worth: w, worth_on: w === null ? null : w !== item?.worth ? today : (item?.worth_on ?? today),
        remind_days: item?.remind_days ?? 2, active: item?.active ?? true, note: item?.note ?? null,
      },
    }]);
    onDone();
  };
  return (
    <Modal title={item ? item.name : "I'm investing"} onClose={onDone}>
      {error && <p className="error">{error}</p>}
      <Field label="Name"><input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus placeholder="Index fund SIP" /></Field>
      <div className="field">
        <span className="label">How</span>
        <div className="seg" role="group">
          <button aria-pressed={mode === "fixed"} onClick={() => setMode("fixed")}>Fixed every month</button>
          <button aria-pressed={mode === "choice"} onClick={() => setMode("choice")}>When I choose</button>
        </div>
        <span className="quiet" style={{ fontSize: 13 }}>{mode === "fixed" ? "Like a SIP: held back from Free to spend every month." : "Only held back when you put it in this month's plan."}</span>
      </div>
      <div className="form-grid">
        <Field label={mode === "fixed" ? "Every month" : "Usually"}><input className="input mono" value={amount} onChange={(e) => setAmount(e.target.value)} placeholder="5000" /></Field>
        {mode === "fixed" && <Field label="On day"><input className="input mono" value={day} onChange={(e) => setDay(e.target.value.replace(/\D/g, ""))} placeholder="10" /></Field>}
        <Field label="From account"><AccountSelect value={account} onChange={setAccount} empty="—" /></Field>
        <Field label="Put in so far (optional)"><input className="input mono" value={putIn} onChange={(e) => setPutIn(e.target.value)} placeholder="0" /></Field>
        <Field label="Worth now (optional)"><input className="input mono" value={worth} onChange={(e) => setWorth(e.target.value)} /></Field>
      </div>
      <div style={{ display: "flex", gap: 10 }}>
        <button className="btn primary" onClick={save}>Save</button>
        {item && <button className="btn" onClick={async () => { if (confirm(`Delete ${item.name}? Its payments stay in the ledger.`)) { await store.remove("investment", item.id); onDone(); } }}>Delete</button>}
      </div>
    </Modal>
  );
}

/** Paid / Renew / Ran out: writes the payment (or counts an existing one) and starts the next period. */
function RenewForm({ item, entry, onDone }: { item: LineupItem; entry?: Entry; onDone: () => void }) {
  const settings = useSettings()!;
  const money = useMoney();
  const entries = useAll("entry");
  const today = localToday();
  const learned = item.kind === "runs_out" ? learnedInterval(item, entries) : null;
  const usualDays = item.kind === "runs_out" && learned ? learned : item.usual_days;
  const plans = [{ label: "Usual", days: item.usual_days, amount: item.usual_amount }, ...optionsOf(item)];
  const [amount, setAmount] = useState(toText(entry?.amount ?? item.usual_amount, item.currency));
  const [by, setBy] = useState<"days" | "till">("days");
  const [days, setDays] = useState(String(usualDays));
  const [on, setOn] = useState(entry?.date ?? today);
  const [till, setTill] = useState(addDays(item.ends_on > (entry?.date ?? today) ? item.ends_on : (entry?.date ?? today), usualDays));
  const [account, setAccount] = useState(entry?.account_id ?? item.account_id ?? settings.default_account_id ?? "");
  const [cycles, setCycles] = useState(1);
  const [makeUsual, setMakeUsual] = useState(false);
  // Chips prefill the amount only until it's typed by hand.
  const [typed, setTyped] = useState(false);
  const v = parseAmount(amount.trim(), item.currency) ?? 0;
  const d = by === "days" ? Math.max(1, Number(days) || 1) : Math.max(1, daysBetween(on, till));
  const choice = by === "till" ? { till, newPrice: makeUsual && cycles === 1 } : { days: d, newPrice: makeUsual && cycles === 1 };
  const next = lineupRenewal(item, on, v, choice);
  const differs = cycles === 1 && v > 0 && (v !== item.usual_amount || d !== item.usual_days);
  const verb = item.kind === "runs_out" ? "Bought" : item.kind === "auto" ? "Paid" : "Renew";
  const pickCycles = (n: number) => {
    setCycles(n);
    setBy("days");
    setDays(String(item.usual_days * n));
    if (!entry && !typed) setAmount(toText(item.usual_amount * n, item.currency));
  };
  const save = async () => {
    if (entry) {
      const { changes } = linkEffects("lineup", item.id, v, on, choice);
      await store.write([{ entity: "entry", record: { id: entry.id, for_kind: "lineup", for_id: item.id } }, ...changes]);
    } else {
      if (!v) return;
      if (!account) return alert("Choose the account it was paid from.");
      await payTowards({ kind: "lineup", id: item.id, amount: v, currency: item.currency, accountId: account, date: on, note: item.name, categoryId: item.category_id ?? null, choice });
    }
    onDone();
  };
  return (
    <Modal title={`${verb} ${item.name}`} onClose={onDone}>
      {entry && <p>Counting the {money(entry.amount, entry.currency)} paid on {shortDate(entry.date)} as this renewal.</p>}
      {plans.length > 1 && (
        <div style={{ display: "flex", gap: 6, flexWrap: "wrap", marginBottom: 14 }}>
          {plans.map((o) => (
            <button key={o.label + o.days + o.amount} className="chip solid" style={{ cursor: "pointer" }}
              onClick={() => { setCycles(1); setBy("days"); setDays(String(o.days)); if (!entry && !typed) setAmount(toText(o.amount, item.currency)); }}>
              {o.label}: {money(o.amount, item.currency, { minor: "never" })} for {o.days} days ({money(costPerMonth({ usual_amount: o.amount, usual_days: o.days }), item.currency, { minor: "never" })}/month)
            </button>
          ))}
        </div>
      )}
      <div className="form-grid">
        <Field label="Paid"><input className="input mono" value={amount} onChange={(e) => { setAmount(e.target.value); setTyped(true); }} disabled={Boolean(entry)} autoFocus /></Field>
        <Field label="On"><input className="input" type="date" value={on} onChange={(e) => setOn(e.target.value)} disabled={Boolean(entry)} /></Field>
        {!entry && <Field label="From"><AccountSelect value={account} onChange={setAccount} empty="Choose" /></Field>}
      </div>
      <div className="field">
        <div className="seg" role="group" style={{ marginBottom: 8 }}>
          <button aria-pressed={by === "days"} onClick={() => setBy("days")}>{item.kind === "runs_out" ? "Lasts (days)" : "Days"}</button>
          <button aria-pressed={by === "till"} onClick={() => { setBy("till"); setCycles(1); }}>Valid till</button>
        </div>
        {by === "days"
          ? <input className="input mono" style={{ width: 120 }} value={days} onChange={(e) => { setDays(e.target.value.replace(/\D/g, "")); setCycles(1); }} aria-label="Days" />
          : <input className="input" type="date" value={till} onChange={(e) => setTill(e.target.value)} aria-label="Valid till" />}
      </div>
      {!entry && item.kind !== "runs_out" && (
        <div className="field">
          <span className="label">Pay for more cycles</span>
          <div className="seg" role="group">
            {[1, 2, 3, 12].map((n) => <button key={n} aria-pressed={cycles === n} onClick={() => pickCycles(n)}>{n === 1 ? "Once" : `×${n}`}</button>)}
          </div>
        </div>
      )}
      {learned && <p className="quiet" style={{ marginTop: -6 }}>You usually buy it every {learned} days.</p>}
      {differs && (
        <div className="card" style={{ padding: 14, marginBottom: 16 }}>
          <p style={{ margin: "0 0 8px" }}>Usually {money(item.usual_amount, item.currency)} for {item.usual_days} days. Make {money(v, item.currency)} for {d} days your usual plan?</p>
          <div className="seg" role="group">
            <button aria-pressed={makeUsual} onClick={() => setMakeUsual(true)}>Yes, from now on</button>
            <button aria-pressed={!makeUsual} onClick={() => setMakeUsual(false)}>Just this once</button>
          </div>
        </div>
      )}
      <p>Now runs until <strong>{shortDate(next.ends_on!)}</strong>{by === "days" && item.ends_on > on ? " (added on to the current end date, nothing lost)" : ""}.</p>
      <button className="btn primary" onClick={save}>Save</button>
    </Modal>
  );
}

function EndDateForm({ item, onDone }: { item: LineupItem; onDone: () => void }) {
  const [date, setDate] = useState(item.ends_on);
  return (
    <Modal title={`When does ${item.name} end?`} onClose={onDone}>
      <p className="quiet" style={{ marginTop: 0 }}>Lasting longer spreads the same cost over more days; ending sooner holds more back now.</p>
      <Field label={DATE_LABEL[item.kind]}><input className="input" type="date" value={date} onChange={(e) => setDate(e.target.value)} autoFocus /></Field>
      <button className="btn primary" onClick={async () => {
        if (!date) return;
        const started = item.started_on < date ? item.started_on : addDays(date, -Math.max(1, item.usual_days));
        await store.write([{ entity: "lineup_item", record: { id: item.id, ends_on: date, started_on: started } }]);
        onDone();
      }}>Save</button>
    </Modal>
  );
}

/** Covers 1 / 2 / 3 / 12 instalments: paying ahead is the same form as paying this month. */
function Covers({ value, onChange, label }: { value: number; onChange: (n: number) => void; label: string }) {
  return (
    <div className="field">
      <span className="label">{label}</span>
      <div className="seg" role="group">
        {[1, 2, 3, 12].map((n) => <button key={n} aria-pressed={value === n} onClick={() => onChange(n)}>{n}</button>)}
      </div>
    </div>
  );
}

function PayOwedForm({ item: o, onDone }: { item: Owed; onDone: () => void }) {
  const settings = useSettings()!;
  const money = useMoney();
  const entries = useAll("entry");
  const plans = useAll("month_plan");
  const owed = useAll("owed");
  const investments = useAll("investment");
  const today = localToday();
  const month = today.slice(0, 7);
  const mustLeft = owedMustLeft(o, entries, month);
  const plan = plans.find((p) => p.month === month && p.target_kind === "owed" && p.target_id === o.id);
  const extra = plan ? planLeft(plan, entries, owed, investments) : 0;
  const one = mustLeft || o.must_amount || o.usual_amount || 0;
  const [covers, setCovers] = useState(1);
  const [amount, setAmount] = useState(toText(one + extra, o.currency));
  const [typed, setTyped] = useState(false);
  const [account, setAccount] = useState(o.account_id ?? settings.default_account_id ?? "");
  const [on, setOn] = useState(today);
  const [leftNow, setLeftNow] = useState("");
  const v = parseAmount(amount.trim(), o.currency) ?? 0;
  const ln = leftNow.trim() ? parseAmount(leftNow.trim(), o.currency) : null;
  const choice = { leftNow: ln, covers };
  const { changes, interest } = linkEffects("owed", o.id, v, on, choice);
  const after = (changes[0]?.record ?? {}) as Partial<Owed>;
  const f = (x: number) => money(x, o.currency);
  const pickCovers = (n: number) => {
    setCovers(n);
    if (o.must_amount > 0 && !typed) setAmount(toText(n === 1 ? one + extra : o.must_amount * n, o.currency));
  };
  const above = o.must_amount > 0 ? v - o.must_amount * covers : 0;
  return (
    <Modal title={`Pay ${o.name}`} onClose={onDone}>
      <div className="form-grid">
        <Field label="Paying"><input className="input mono" value={amount} onChange={(e) => { setAmount(e.target.value); setTyped(true); }} autoFocus /></Field>
        <Field label="From"><AccountSelect value={account} onChange={setAccount} empty="Choose" /></Field>
        <Field label="On"><input className="input" type="date" value={on} onChange={(e) => setOn(e.target.value)} /></Field>
      </div>
      {o.must_amount > 0 && <Covers value={covers} onChange={pickCovers} label={o.kind === "emi" ? "Covers EMIs" : "Covers months"} />}
      {(mustLeft > 0 || extra > 0) && covers === 1 && <p className="quiet" style={{ marginTop: -6 }}>{mustLeft > 0 ? `${f(mustLeft)} must be paid this month` : ""}{mustLeft > 0 && extra > 0 ? " · " : ""}{extra > 0 ? `${f(extra)} extra planned` : ""}.</p>}
      {above > 0 && <p className="quiet" style={{ marginTop: -6 }}>{f(above)} of it is extra, on top of {covers === 1 ? "the EMI" : `${covers} EMIs`}.</p>}
      {o.kind === "open" && (
        <Field label={`How much is left now? (optional, was ${f(o.left)})`}>
          <input className="input mono" value={leftNow} onChange={(e) => setLeftNow(e.target.value)} placeholder={toText(Math.max(0, o.left - v), o.currency)} />
        </Field>
      )}
      {v > 0 && (
        <p>
          Left after this: <span className="mono">{f(after.left ?? o.left)}</span>
          {o.kind === "emi" && after.months_left != null ? <> · {after.months_left} {after.months_left === 1 ? "EMI" : "EMIs"} to go</> : null}
          {after.paid_until ? <> · nothing due till after {shortDate(after.paid_until)}</> : null}
          {interest ? <> · <span className="mono">{f(interest)}</span> was interest</> : null}.
        </p>
      )}
      <button className="btn primary" onClick={async () => {
        if (!v) return;
        if (!account) return alert("Choose the account it was paid from.");
        await payTowards({ kind: "owed", id: o.id, amount: v, currency: o.currency, accountId: account, date: on, note: o.name, choice });
        onDone();
      }}>Save</button>
    </Modal>
  );
}

function PutInForm({ item: v, onDone }: { item: Investment; onDone: () => void }) {
  const settings = useSettings()!;
  const money = useMoney();
  const entries = useAll("entry");
  const plans = useAll("month_plan");
  const owed = useAll("owed");
  const investments = useAll("investment");
  const today = localToday();
  const month = today.slice(0, 7);
  const plan = plans.find((p) => p.month === month && p.target_kind === "investment" && p.target_id === v.id);
  const one = investmentMustLeft(v, entries, month) + (plan ? planLeft(plan, entries, owed, investments) : 0) || v.amount;
  const [covers, setCovers] = useState(1);
  const [amount, setAmount] = useState(toText(one, v.currency));
  const [typed, setTyped] = useState(false);
  const [account, setAccount] = useState(v.account_id ?? settings.default_account_id ?? "");
  const [on, setOn] = useState(today);
  const a = parseAmount(amount.trim(), v.currency) ?? 0;
  const { changes } = linkEffects("investment", v.id, a, on, { covers });
  const until = (changes[0]?.record as Partial<Investment> | undefined)?.paid_until;
  return (
    <Modal title={`Put into ${v.name}`} onClose={onDone}>
      <div className="form-grid">
        <Field label="Amount"><input className="input mono" value={amount} onChange={(e) => { setAmount(e.target.value); setTyped(true); }} autoFocus /></Field>
        <Field label="From"><AccountSelect value={account} onChange={setAccount} empty="Choose" /></Field>
        <Field label="On"><input className="input" type="date" value={on} onChange={(e) => setOn(e.target.value)} /></Field>
      </div>
      {v.mode === "fixed" && <Covers value={covers} onChange={(n) => { setCovers(n); if (!typed) setAmount(toText(n === 1 ? one : v.amount * n, v.currency)); }} label="Covers months" />}
      {until && <p>Nothing due till after {shortDate(until)}. Put in so far becomes <span className="mono">{money(v.put_in + a, v.currency, { minor: "never" })}</span>.</p>}
      <button className="btn primary" onClick={async () => {
        if (!a) return;
        if (!account) return alert("Choose the account it came from.");
        await payTowards({ kind: "investment", id: v.id, amount: a, currency: v.currency, accountId: account, date: on, note: v.name, choice: { covers } });
        onDone();
      }}>Save</button>
    </Modal>
  );
}

/** Money out of an investment into an account: an income entry linked to it; put in (and worth) go down. */
function TakeOutForm({ item: v, onDone }: { item: Investment; onDone: () => void }) {
  const settings = useSettings()!;
  const money = useMoney();
  const [amount, setAmount] = useState("");
  const [account, setAccount] = useState(v.account_id ?? settings.default_account_id ?? "");
  const [on, setOn] = useState(localToday());
  const a = parseAmount(amount.trim(), v.currency) ?? 0;
  return (
    <Modal title={`Take money out of ${v.name}`} onClose={onDone}>
      <p className="quiet" style={{ marginTop: 0 }}>It isn't income: it comes back out of what you built.</p>
      <div className="form-grid">
        <Field label="Amount"><input className="input mono" value={amount} onChange={(e) => setAmount(e.target.value)} autoFocus /></Field>
        <Field label="Into"><AccountSelect value={account} onChange={setAccount} empty="Choose" /></Field>
        <Field label="On"><input className="input" type="date" value={on} onChange={(e) => setOn(e.target.value)} /></Field>
      </div>
      {a > 0 && (
        <p>Put in becomes <span className="mono">{money(Math.max(0, v.put_in - a), v.currency, { minor: "never" })}</span>
          {v.worth != null ? <>, worth about <span className="mono">{money(Math.max(0, v.worth - a), v.currency, { minor: "never" })}</span></> : null}.</p>
      )}
      <button className="btn primary" onClick={async () => {
        if (!a) return;
        if (!account) return alert("Choose the account it went into.");
        await payTowards({ kind: "investment", incoming: true, id: v.id, amount: a, currency: v.currency, accountId: account, date: on, note: `${v.name}: taken out` });
        onDone();
      }}>Save</button>
    </Modal>
  );
}

export function WorthForm({ item: v, onDone }: { item: Investment; onDone: () => void }) {
  const [worth, setWorth] = useState(toText(v.worth, v.currency));
  const [on, setOn] = useState(localToday());
  return (
    <Modal title={`What is ${v.name} worth?`} onClose={onDone}>
      <div className="form-grid">
        <Field label="Worth"><input className="input mono" value={worth} onChange={(e) => setWorth(e.target.value)} autoFocus /></Field>
        <Field label="As of"><input className="input" type="date" value={on} onChange={(e) => setOn(e.target.value)} /></Field>
      </div>
      <button className="btn primary" onClick={async () => {
        const w = parseAmount(worth.trim(), v.currency);
        await store.write([{ entity: "investment", record: { id: v.id, worth: w, worth_on: w === null ? null : on } }]);
        onDone();
      }}>Save</button>
    </Modal>
  );
}

function History({ kind, id, name, onDone }: { kind: ForKind; id: string; name: string; onDone: () => void }) {
  const entries = useAll("entry");
  const settings = useSettings()!;
  const money = useMoney();
  const list = entries.filter((e) => e.for_kind === kind && e.for_id === id).sort((a, b) => (a.date < b.date ? 1 : -1));
  // Money taken out (income) counts against what was paid in.
  const total = list.reduce((s, e) => s + (e.kind === "income" || e.kind === "refund" ? -e.base_amount : e.base_amount), 0);
  const interest = list.reduce((s, e) => s + (e.interest ?? 0), 0);
  return (
    <Modal title={`${name}: history`} onClose={onDone}>
      <p style={{ marginTop: 0 }}>
        {list.length} {list.length === 1 ? "payment" : "payments"}, <span className="mono">{money(total, settings.base_currency, { minor: "never" })}</span> in all
        {interest ? <>, <span className="mono">{money(interest, settings.base_currency, { minor: "never" })}</span> of it interest</> : null}.
      </p>
      <div className="rows">
        {list.map((e) => <EntryRow key={e.id} e={e} />)}
        {list.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>Nothing yet. Payments linked to it show up here.</p>}
      </div>
    </Modal>
  );
}

/** "This month I'll put ₹52,000 extra into the education loan": month_plan records, held back until paid or done. */
export function PlanSheet({ onDone }: { onDone: () => void }) {
  const settings = useSettings()!;
  const money = useMoney();
  const owed = useAll("owed").filter((o) => o.active && o.left > 0).sort(byName);
  const investments = useAll("investment").filter((i) => i.active).sort(byName);
  const plans = useAll("month_plan");
  const entries = useAll("entry");
  const allOwed = useAll("owed");
  const allInv = useAll("investment");
  const today = localToday();
  const month = today.slice(0, 7);
  const prev = addMonths(`${month}-01`, -1).slice(0, 7);
  const base = settings.base_currency;
  const f = (v: number) => money(v, base, { minor: "never" });
  const rows = [
    ...owed.map((o) => ({ kind: "owed" as const, id: o.id, name: o.name, cur: o.currency, hint: o.must_amount ? `on top of the ${f(o.must_amount)} EMI` : "this month", usual: Math.max(0, (o.usual_amount ?? 0) - o.must_amount) })),
    ...investments.map((v) => ({ kind: "investment" as const, id: v.id, name: v.name, cur: v.currency, hint: v.mode === "fixed" ? `on top of the fixed ${f(v.amount)}` : "this month", usual: v.mode === "fixed" ? 0 : v.amount })),
  ];
  const planOf = (m: string, kind: string, id: string) => plans.find((p) => p.month === m && p.target_kind === kind && p.target_id === id);
  const [values, setValues] = useState<Record<string, string>>(() => Object.fromEntries(rows.map((r) => {
    const v = planOf(month, r.kind, r.id)?.amount ?? planOf(prev, r.kind, r.id)?.amount ?? r.usual;
    return [r.id, toText(v, r.cur)];
  })));
  const total = rows.reduce((s, r) => s + (parseAmount((values[r.id] ?? "").trim(), r.cur) ?? 0), 0);
  const save = async () => {
    const changes: Parameters<typeof store.write>[0] = [];
    for (const r of rows) {
      const amount = parseAmount((values[r.id] ?? "").trim(), r.cur) ?? 0;
      const existing = planOf(month, r.kind, r.id);
      if (amount > 0) changes.push({ entity: "month_plan", record: { id: existing?.id ?? newId(), month, target_kind: r.kind, target_id: r.id, amount, closed: existing?.closed ?? false } });
      else if (existing) changes.push({ entity: "month_plan", record: { id: existing.id, deleted: true } });
    }
    if (changes.length) await store.write(changes);
    onDone();
  };
  return (
    <Modal title={`Plan ${monthName(Number(month.slice(5)))}`} onClose={onDone}>
      <p className="quiet" style={{ marginTop: 0 }}>What you choose to put in this month, beyond what's forced. It's held back from Free to spend until you pay it or say it's done.</p>
      {rows.map((r) => {
        const p = planOf(month, r.kind, r.id);
        const left = p ? planLeft(p, entries, allOwed, allInv) : 0;
        return (
          <div key={r.id} style={{ borderBottom: "1px solid var(--rule)", padding: "12px 0" }}>
            <div style={{ display: "flex", justifyContent: "space-between", gap: 10, alignItems: "center" }}>
              <div>
                <div className="name">{r.name}</div>
                <div className="quiet" style={{ fontSize: 12 }}>{r.kind === "owed" ? "I owe" : "Investing"} · {r.hint}</div>
              </div>
              <input className="input mono" style={{ width: 130, height: 40 }} value={values[r.id] ?? ""} placeholder="0" onChange={(e) => setValues((x) => ({ ...x, [r.id]: e.target.value }))} aria-label={`${r.name} this month`} />
            </div>
            {p && (
              <div style={{ fontSize: 13, marginTop: 6 }}>
                <Progress value={p.amount - left} of={p.amount} />
                {p.closed ? "Done for this month" : left > 0 ? `${f(p.amount - left)} of ${f(p.amount)} paid` : "All paid"}
                {!p.closed && <button className="btn small" style={{ marginLeft: 8, height: 30 }} onClick={() => store.write([{ entity: "month_plan", record: { id: p.id, closed: true } }])}>Done for this month</button>}
                {p.closed && <button className="btn small" style={{ marginLeft: 8, height: 30 }} onClick={() => store.write([{ entity: "month_plan", record: { id: p.id, closed: false } }])}>Reopen</button>}
              </div>
            )}
          </div>
        );
      })}
      {rows.length === 0 && <p className="quiet">Add a loan or an investment first.</p>}
      <p>Planned this month: <span className="mono">{f(total)}</span></p>
      <button className="btn primary" onClick={save}>Save plan</button>
    </Modal>
  );
}
