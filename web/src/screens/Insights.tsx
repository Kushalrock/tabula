// Insights: the month report (In, Gone, Debt down, Built, Lent), suggestions, month or year by category,
// tag and person.
// Computed without AI; the assistant (if on) only explains.

import { useMemo, useState } from "react";
import { balances, fyStart, isSpending, isTowardsFuture, insights, localToday, monthEnd, monthReport, monthStart } from "@tabula/shared";
import { useAll, useSettings } from "../store.ts";
import { monthName, useMoney } from "../format.ts";
import { Modal, Section, TwoSidedBars } from "../ui.tsx";
import { EntryRow } from "../EntryRow.tsx";
import { nameOf, useFreeData, usePlanData } from "../plan.ts";

export function Insights() {
  const d = usePlanData();
  const settings = useSettings()!;
  const categories = useAll("category");
  const fd = useFreeData();
  const people = useAll("person");
  const ious = useAll("iou");
  const money = useMoney();
  const today = localToday();
  const [period, setPeriod] = useState<"month" | "year">("month");
  // A category opened to see what's in it ("" = uncategorised).
  const [drill, setDrill] = useState<string | null>(null);
  const from = period === "month" ? monthStart(today) : fyStart(today, settings.fy_start_month);
  const to = period === "month" ? monthEnd(today) : today;
  const ins = useMemo(() => (d ? insights(d, from, to, today) : null), [d, from, to, today]);
  const report = useMemo(() => (fd ? monthReport(fd, today.slice(0, 7), today) : null), [fd, today]);
  const friendBal = useMemo(() => (d ? balances(d.entries, d.shares, ious) : new Map()), [d, ious]);
  if (!d || !ins || !report) return null;
  const base = settings.base_currency;
  const f = (v: number) => money(v, base, { minor: "never" });
  const cheapest = ins.months.filter((m) => m.spent > 0).sort((a, b) => a.spent - b.spent).slice(0, 3);

  return (
    <>
      <h1 className="title">Insights</h1>
      <div className="seg" role="group" style={{ marginBottom: 16 }}>
        <button aria-pressed={period === "month"} onClick={() => setPeriod("month")}>This month</button>
        <button aria-pressed={period === "year"} onClick={() => setPeriod("year")}>This financial year</button>
      </div>
      <p className="sentence">
        <span className="mono">{f(ins.spent)}</span> spent {period === "month" ? "this month" : "this year"}, <span className="mono">{f(ins.earned)}</span> came in.
        {ins.aboveUsual.length > 0 && <> {ins.aboveUsual.map((c) => nameOf(categories, c.id, "Other").toLowerCase()).join(" and ")} {ins.aboveUsual.length === 1 ? "is" : "are"} running above usual.</>}
      </p>
      {period === "month" ? (
        <div style={{ display: "flex", gap: 20, flexWrap: "wrap" }}>
          {[["In", report.in], ["Gone", report.gone], ["Debt down", report.debtDown], ["Built", report.built], ["Lent", report.lent]].map(([l, v]) => (
            <div key={l as string} className="stat"><div className="label">{l as string}</div><div className="big">{f(v as number)}</div></div>
          ))}
        </div>
      ) : (
        <div style={{ display: "flex", gap: 20, flexWrap: "wrap" }}>
          {[["Came in", ins.earned], ["Spent", ins.spent], ["Kept", ins.kept]].map(([l, v]) => (
            <div key={l as string} className="stat"><div className="label">{l as string}</div><div className="big">{f(v as number)}</div></div>
          ))}
        </div>
      )}
      {period === "month" && (
        <p className="quiet" style={{ fontSize: 13 }}>
          Gone = everyday spending {f(report.goneDaily)} + Lineup's share {f(report.goneLineup)} + loan interest {f(report.interest)}. Transfers between your accounts ({f(report.transfers)}) are never spending.
        </p>
      )}

      <Section title="Suggestions">
        {ins.aboveUsual.map((c) => (
          <p key={c.id}>
            <button className="btn small" style={{ height: "auto", padding: "2px 10px" }} onClick={() => setDrill(c.id)}>{nameOf(categories, c.id, "Uncategorised")}</button>: <span className="mono">{f(c.total)}</span> against a usual <span className="mono">{f(c.usual)}</span>.
          </p>
        ))}
        {cheapest.length > 0 && period === "year" && <p>Cheapest months: {cheapest.map((m) => `${monthName(Number(m.month.slice(5)))} (${f(m.spent)})`).join(", ")}.</p>}
        {!ins.aboveUsual.length && <p className="quiet">Nothing stands out.</p>}
      </Section>

      {period === "year" && (
        <Section title="Month by month">
          <TwoSidedBars data={ins.months.map((m) => ({ label: m.month, in: m.earned, out: m.spent, mark: m.month > today.slice(0, 7) }))} money={f} />
        </Section>
      )}

      {ins.lineup.items.length > 0 && (
        <Section title="What your lineup really costs">
          <p className="quiet" style={{ margin: "10px 0" }}>Spread over the time each one lasts, not when it's paid. {f(ins.lineup.total)} accrues this month.</p>
          {ins.lineup.items.map((r) => (
            <div key={r.id} className="row" style={{ gridTemplateColumns: "1fr auto auto" }}>
              <div><div className="name">{r.name}</div><div className="meta">{r.daysLeft >= 0 ? `ends in ${r.daysLeft} days` : "ended"}</div></div>
              <span className="quiet mono" style={{ fontSize: 13 }}>{f(r.perMonth)}/month</span>
              <span className="amt">{f(r.month)}</span>
            </div>
          ))}
        </Section>
      )}

      <div className="grid2">
        <Section title="By category">
          {ins.categories.map((c) => (
            <div key={c.id} className="row" role="button" tabIndex={0} style={{ gridTemplateColumns: "1fr auto", cursor: "pointer" }}
              onClick={() => setDrill(c.id)} onKeyDown={(e) => e.key === "Enter" && setDrill(c.id)}>
              <div><div className="name">{nameOf(categories, c.id, "Uncategorised")}</div>{c.usual > 0 && <div className="meta">usual {f(c.usual)}</div>}</div>
              <span className="amt">{f(c.total)}</span>
            </div>
          ))}
        </Section>
        <Section title="By tag">
          {[...ins.byTag].map(([t, v]) => <div key={t} className="row" style={{ gridTemplateColumns: "1fr auto" }}><span className="name">#{t}</span><span className="amt">{f(v)}</span></div>)}
          {ins.byTag.size === 0 && <p className="quiet">No tagged spending.</p>}
        </Section>
      </div>
      <div className="grid2">
        <Section title="With friends">
          {[...friendBal].map(([id, v]) => <div key={id} className="row" style={{ gridTemplateColumns: "1fr auto" }}><span className="name">{nameOf(people, id, "Someone")}</span><span className={`amt${v > 0 ? " in" : ""}`}>{money(v, base, { sign: "in" })}</span></div>)}
          {friendBal.size === 0 && <p className="quiet">All settled.</p>}
        </Section>
      </div>
      {drill !== null && (() => {
        const list = d.entries
          .filter((e) => !e.deleted && e.date >= from && e.date <= to && isSpending(e) && !isTowardsFuture(e) && (e.category_id ?? "") === drill)
          .sort((a, b) => (a.date < b.date ? 1 : -1));
        const line = ins.categories.find((c) => c.id === drill);
        return (
          <Modal title={nameOf(categories, drill, "Uncategorised")} onClose={() => setDrill(null)}>
            <p style={{ marginTop: 0 }}>
              <span className="mono">{f(line?.total ?? 0)}</span> {period === "month" ? "this month" : "this year"} across {list.length} {list.length === 1 ? "entry" : "entries"}
              {line?.usual ? <> · usual <span className="mono">{f(line.usual)}</span></> : null}. Your share only, where split.
            </p>
            <div className="rows">{list.map((e) => <EntryRow key={e.id} e={e} />)}</div>
          </Modal>
        );
      })()}
    </>
  );
}
