// Trips and occasions: ticket stubs, trip mode, reconciliation across currencies, the trip receipt.

import { useMemo, useState } from "react";
import { Link, useParams } from "wouter";
import type { Event } from "@tabula/schema";
import { KNOWN_CURRENCIES, TRIP_EXCLUDED_KINDS, daysBetween, localToday, newId, parseAmount, rateFromAmounts, tripSummary } from "@tabula/shared";
import { store, useAll, useSettings } from "../store.ts";
import { shortDate, useMoney } from "../format.ts";
import { EntryRow } from "../EntryRow.tsx";
import { Field, Modal, Section } from "../ui.tsx";
import { nameOf } from "../plan.ts";
import { copySettleUp } from "../settle.ts";

const COLOURS = ["#2F3E6B", "#8A2E2A", "#1F3A2E", "#B7862E", "#5A3B66"];

export function Trips() {
  const events = useAll("event").filter((e) => !e.archived).sort((a, b) => (a.start < b.start ? 1 : -1));
  const entries = useAll("entry");
  const settings = useSettings()!;
  const money = useMoney();
  const [form, setForm] = useState<Event | "new" | null>(null);
  return (
    <>
      <div style={{ display: "flex", alignItems: "baseline", justifyContent: "space-between", gap: 12, flexWrap: "wrap" }}>
        <h1 className="title">Trips</h1>
        <button className="btn small primary" onClick={() => setForm("new")}>New trip</button>
      </div>
      {settings.active_event_id && (
        <p className="sentence" style={{ fontSize: 22 }}>Trip mode is on for {nameOf(events, settings.active_event_id)}: new entries go there.</p>
      )}
      <div style={{ display: "flex", flexDirection: "column", gap: 14, marginTop: 20 }}>
        {events.length === 0 && <div className="empty">Make a trip to split costs, track a budget, and share a receipt at the end.</div>}
        {events.map((ev) => {
          const total = entries.filter((e) => e.event_id === ev.id && (e.kind === "expense" || e.kind === "emi")).reduce((a, e) => a + e.base_amount, 0);
          const day = ev.end && localToday() >= ev.start && localToday() <= ev.end ? daysBetween(ev.start, localToday()) + 1 : null;
          return (
            <Link key={ev.id} href={`/trips/${ev.id}`} className="ticket" style={{ textDecoration: "none", color: "var(--ink)", borderLeft: `6px solid ${ev.colour}` }}>
              <div style={{ display: "flex", justifyContent: "space-between", gap: 12, paddingRight: 110 }}>
                <div>
                  <div className="serif" style={{ fontSize: 28 }}>{ev.name}</div>
                  <div className="meta label">{shortDate(ev.start)}{ev.end ? ` – ${shortDate(ev.end)}` : ""}{day ? ` · day ${day}` : ""}{ev.settled ? " · settled" : ""}{settings.active_event_id === ev.id ? " · trip on" : ""}</div>
                </div>
                <div className="mono" style={{ textAlign: "right" }}>
                  {money(total, settings.base_currency, { minor: "never" })}
                  {ev.budget ? <div className="quiet" style={{ fontSize: 12 }}>of {money(ev.budget, ev.currency, { minor: "never" })}</div> : null}
                </div>
              </div>
              <div className="mono quiet" style={{ position: "absolute", right: 18, top: 22, fontSize: 13 }}>{ev.currency}</div>
            </Link>
          );
        })}
      </div>
      {form && <EventForm ev={form === "new" ? null : form} onDone={() => setForm(null)} />}
    </>
  );
}

function EventForm({ ev, onDone }: { ev: Event | null; onDone: () => void }) {
  const settings = useSettings()!;
  const people = useAll("person").filter((p) => !p.archived);
  const [name, setName] = useState(ev?.name ?? "");
  const [kind, setKind] = useState<Event["kind"]>(ev?.kind ?? "trip");
  const [start, setStart] = useState(ev?.start ?? localToday());
  const [end, setEnd] = useState(ev?.end ?? "");
  const [currency, setCurrency] = useState(ev?.currency ?? settings.base_currency);
  const [budget, setBudget] = useState(ev?.budget ? String(ev.budget / 100) : "");
  const [members, setMembers] = useState<string[]>(ev?.member_ids ?? []);
  const [tripRate, setTripRate] = useState(ev?.trip_rate ?? "");
  const [tripOn, setTripOn] = useState(!ev);
  const save = async () => {
    if (!name.trim()) return;
    const id = ev?.id ?? newId();
    await store.write([
      {
        entity: "event",
        record: {
          id, name: name.trim(), kind, start, end: end || null, currency, budget: parseAmount(budget, currency), member_ids: members,
          trip_rate: tripRate || null, colour: ev?.colour ?? COLOURS[Math.floor(Math.random() * COLOURS.length)]!, settled: ev?.settled ?? false, archived: false,
        },
      },
      ...(tripOn && !ev ? [{ entity: "settings" as const, record: { id: "main", active_event_id: id } }] : []),
    ]);
    onDone();
  };
  return (
    <Modal title={ev ? "Edit trip" : "New trip"} onClose={onDone}>
      <div className="form-grid">
        <Field label="Name"><input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus placeholder="Goa" /></Field>
        <Field label="Kind">
          <select className="input" value={kind} onChange={(e) => setKind(e.target.value as Event["kind"])}><option value="trip">Trip</option><option value="occasion">Occasion</option></select>
        </Field>
        <Field label="Starts"><input className="input" type="date" value={start} onChange={(e) => setStart(e.target.value)} /></Field>
        <Field label="Ends"><input className="input" type="date" value={end} onChange={(e) => setEnd(e.target.value)} /></Field>
        <Field label="Currency"><select className="input" value={currency} onChange={(e) => setCurrency(e.target.value)}>{KNOWN_CURRENCIES.map((c) => <option key={c}>{c}</option>)}</select></Field>
        <Field label="Budget"><input className="input mono" value={budget} onChange={(e) => setBudget(e.target.value)} /></Field>
        {currency !== settings.base_currency && (
          <Field label={`Agreed rate (1 ${currency} in ${settings.base_currency})`}><input className="input mono" value={tripRate} onChange={(e) => setTripRate(e.target.value)} /></Field>
        )}
      </div>
      <div className="field">
        <span className="label">Who's coming</span>
        <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
          {people.map((p) => (
            <button key={p.id} className={`chip ${members.includes(p.id) ? "solid" : "dashed"}`} style={{ cursor: "pointer", background: members.includes(p.id) ? undefined : "none" }}
              onClick={() => setMembers((m) => (m.includes(p.id) ? m.filter((x) => x !== p.id) : [...m, p.id]))}>{p.name}</button>
          ))}
          {people.length === 0 && <span className="quiet">Add friends first on the Friends page.</span>}
        </div>
      </div>
      {!ev && <label style={{ display: "flex", gap: 8, margin: "0 0 14px" }}><input type="checkbox" className="check" checked={tripOn} onChange={(e) => setTripOn(e.target.checked)} /> Turn trip mode on</label>}
      <button className="btn primary" onClick={save}>Save</button>
    </Modal>
  );
}

export function TripDetail() {
  const { id } = useParams<{ id: string }>();
  const ev = useAll("event").find((e) => e.id === id);
  const entries = useAll("entry");
  const shares = useAll("share");
  const people = useAll("person");
  const categories = useAll("category");
  const accounts = useAll("account");
  const settings = useSettings()!;
  const money = useMoney();
  const base = settings.base_currency;
  const [receipt, setReceipt] = useState(false);
  const [edit, setEdit] = useState(false);
  const sum = useMemo(() => (ev ? tripSummary(ev, entries, shares, people, categories) : null), [ev, entries, shares, people, categories]);
  if (!ev || !sum) return <p>Not found. <Link href="/trips">Trips</Link></p>;
  const list = entries.filter((e) => e.event_id === ev.id).sort((a, b) => (a.date < b.date ? 1 : -1));
  const tripOn = settings.active_event_id === ev.id;

  // Your rate: foreign cash bought (transfers into a foreign-cash account during the trip) vs what it cost.
  const fxBuys = entries.filter((e) => e.kind === "transfer" && e.event_id === ev.id && e.to_amount && accounts.find((a) => a.id === e.to_account_id)?.currency === ev.currency);
  const paidBase = fxBuys.reduce((a, e) => a + e.base_amount, 0);
  const gotForeign = fxBuys.reduce((a, e) => a + (e.to_amount ?? 0), 0);
  const yourRate = gotForeign ? rateFromAmounts(gotForeign, ev.currency, paidBase, base, 4) : null;
  const byCurrency = new Map<string, { amount: number; base: number; fees: number }>();
  for (const e of list) {
    if (TRIP_EXCLUDED_KINDS.has(e.kind)) continue;
    const c = byCurrency.get(e.currency) ?? { amount: 0, base: 0, fees: 0 };
    c.amount += e.amount;
    c.base += e.base_amount;
    c.fees += e.fee ?? 0;
    byCurrency.set(e.currency, c);
  }

  const settleAll = async () => {
    const changes = sum.payments
      .filter((p) => p.from === "me" || p.to === "me")
      .map((p) => ({
        entity: "iou" as const,
        record: { id: newId(), person_id: p.from === "me" ? p.to : p.from, kind: p.from === "me" ? "settle_paid" : "settle_received", amount: p.amount, currency: base, date: localToday(), note: `${ev.name} settle up`, account_id: null, event_id: ev.id },
      }));
    await store.write([...changes, { entity: "event", record: { id: ev.id, settled: true } }]);
  };

  return (
    <>
      <Link href="/trips">← Trips</Link>
      <div style={{ display: "flex", alignItems: "baseline", justifyContent: "space-between", gap: 12, flexWrap: "wrap" }}>
        <h1 className="title">{ev.name}</h1>
        <div style={{ display: "flex", gap: 8, flexWrap: "wrap" }}>
          <button className="btn small" onClick={() => store.write([{ entity: "settings", record: { id: "main", active_event_id: tripOn ? null : ev.id } }])}>{tripOn ? "End trip mode" : "Turn trip mode on"}</button>
          <button className="btn small" onClick={() => setEdit(true)}>Edit</button>
          <button className="btn small primary" onClick={() => setReceipt(true)}>Trip receipt</button>
        </div>
      </div>
      <p className="sentence" style={{ fontSize: 24 }}>
        The trip cost <span className="mono">{money(sum.total, base, { minor: "never" })}</span> over {sum.days} {sum.days === 1 ? "day" : "days"}; your part was <span className="mono">{money(sum.mine, base, { minor: "never" })}</span>.
        {sum.budget ? <> Budget <span className="mono">{money(sum.budget, ev.currency, { minor: "never" })}</span>.</> : null}
      </p>
      {sum.budget ? <div className="bar" style={{ maxWidth: 480 }}><span style={{ width: `${Math.min(100, (sum.total / sum.budget) * 100)}%` }} /></div> : null}

      <div className="grid2">
        <Section title="Balances" action={sum.payments.length > 0 && !ev.settled ? (
          <div style={{ display: "flex", gap: 6 }}>
            <button className="btn small" onClick={() => copySettleUp(ev.name, sum.payments, people, base)}>Copy settle-up</button>
            <button className="btn small primary" onClick={settleAll}>Mark settled</button>
          </div>
        ) : undefined}>
          {sum.perPerson.map((p) => (
            <div key={p.id} className="row" style={{ gridTemplateColumns: "1fr auto" }}>
              <div><div className="name">{p.name}</div><div className="meta">paid {money(p.paid, base)} · share {money(p.owed, base)}</div></div>
              <span className={`amt${p.net > 0 ? " in" : ""}`}>{money(p.net, base, { sign: "in" })}</span>
            </div>
          ))}
          {sum.payments.map((p, i) => (
            <p key={i} style={{ margin: "10px 0 0" }}>{p.from === "me" ? "You" : nameOf(people, p.from)} pay {p.to === "me" ? "you" : nameOf(people, p.to)} <span className="mono">{money(p.amount, base)}</span></p>
          ))}
          {ev.settled && <p className="quiet">Settled.</p>}
        </Section>
        <Section title="Where it went">
          {sum.byCategory.map((c) => (
            <div key={c.id} className="row" style={{ gridTemplateColumns: "1fr auto" }}>
              <div className="name">{nameOf(categories, c.id, "Uncategorised")}</div><span className="amt">{money(c.total, base, { minor: "never" })}</span>
            </div>
          ))}
        </Section>
      </div>

      <Section title="Currencies">
        {[...byCurrency].map(([cur, v]) => (
          <div key={cur} className="row" style={{ gridTemplateColumns: "80px 1fr auto" }}>
            <span className="date">{cur}</span>
            <div><div className="name">{money(v.amount, cur)}</div>{v.fees > 0 && <div className="meta">markup and fees {money(v.fees, base)}</div>}</div>
            <span className="amt">{money(v.base, base)}</span>
          </div>
        ))}
        {yourRate && <p style={{ margin: "12px 0 0" }}>Your rate: 1 {ev.currency} = <span className="mono">{yourRate} {base}</span> (what you actually paid for cash).</p>}
        {ev.trip_rate && <p style={{ margin: "6px 0 0" }}>Agreed rate for settling: 1 {ev.currency} = <span className="mono">{ev.trip_rate} {base}</span>.</p>}
      </Section>

      {sum.review.length > 0 && (
        <Section title="Not part of this trip?">
          {sum.review.map((e) => (
            <div key={e.id} style={{ display: "flex", gap: 8, alignItems: "center" }}>
              <div style={{ flex: 1 }}><EntryRow e={e} /></div>
              <button className="btn small" onClick={() => store.write([{ entity: "entry", record: { id: e.id, event_id: null } }])}>Take out</button>
            </div>
          ))}
        </Section>
      )}

      <Section title="Entries">{list.map((e) => <EntryRow key={e.id} e={e} />)}</Section>
      {receipt && <TripReceipt ev={ev} onClose={() => setReceipt(false)} />}
      {edit && <EventForm ev={ev} onDone={() => setEdit(false)} />}
    </>
  );
}

function TripReceipt({ ev, onClose }: { ev: Event; onClose: () => void }) {
  const entries = useAll("entry");
  const shares = useAll("share");
  const people = useAll("person");
  const categories = useAll("category");
  const accounts = useAll("account");
  const settings = useSettings()!;
  const money = useMoney();
  const base = settings.base_currency;
  const [everyLine, setEveryLine] = useState(false);
  const [leaveOut, setLeaveOut] = useState(false);
  const [hideAccounts, setHideAccounts] = useState(false);
  const [finePrint, setFinePrint] = useState(true);
  const sum = tripSummary(ev, entries, shares, people, categories, { leaveOutPersonal: leaveOut });
  const lines = entries.filter((e) => e.event_id === ev.id && (e.kind === "expense" || e.kind === "emi") && !(leaveOut && e.just_me)).sort((a, b) => (a.date < b.date ? -1 : 1));
  return (
    <Modal title="Trip receipt" onClose={onClose}>
      <div style={{ display: "flex", gap: 14, flexWrap: "wrap", marginBottom: 16 }}>
        <div className="seg" role="group"><button aria-pressed={!everyLine} onClick={() => setEveryLine(false)}>By day</button><button aria-pressed={everyLine} onClick={() => setEveryLine(true)}>Every line</button></div>
        {[["Leave out my personal expenses", leaveOut, setLeaveOut], ["Hide my cards and accounts", hideAccounts, setHideAccounts], ["Include the fine print", finePrint, setFinePrint]].map(([l, v, s]) => (
          <label key={l as string} style={{ display: "flex", gap: 6, alignItems: "center", fontSize: 13 }}>
            <input type="checkbox" className="check" checked={v as boolean} onChange={(e) => (s as (b: boolean) => void)(e.target.checked)} />{l as string}
          </label>
        ))}
      </div>
      <div className="receipt" id="trip-receipt">
        <div style={{ textAlign: "center", fontFamily: "var(--font-serif)", fontSize: 28 }}>{ev.name}</div>
        <div style={{ textAlign: "center", fontSize: 12 }}>{shortDate(ev.start)}{ev.end ? ` – ${shortDate(ev.end)}` : ""} · {sum.perPerson.length} people</div>
        <div className="dash" />
        {(everyLine ? lines.map((e) => ({ k: e.id, l: `${shortDate(e.date)} ${e.merchant ?? e.note}`.slice(0, 26) + (hideAccounts ? "" : ` · ${nameOf(accounts, e.account_id)}`.slice(0, 12)), v: e.base_amount }))
          : sum.byDay.map((d) => ({ k: d.date, l: `${shortDate(d.date)} · ${d.count} items`, v: d.total }))).map((r) => (
          <div key={r.k} style={{ display: "flex", justifyContent: "space-between", gap: 10, fontSize: 13 }}><span>{r.l}</span><span>{money(r.v, base, { minor: "never" })}</span></div>
        ))}
        <div className="dash" />
        <div style={{ display: "flex", justifyContent: "space-between", fontWeight: 600 }}><span>TOTAL</span><span>{money(sum.total, base, { minor: "never" })}</span></div>
        {sum.perPerson.map((p) => <div key={p.id} style={{ display: "flex", justifyContent: "space-between", fontSize: 12 }}><span>{p.name}</span><span>{money(p.owed, base, { minor: "never" })}</span></div>)}
        {finePrint && (
          <>
            <div className="dash" />
            <div style={{ fontSize: 11, lineHeight: 1.6 }}>
              {sum.finePrint.priciestDay && <div>Priciest day: {shortDate(sum.finePrint.priciestDay.date)}, {money(sum.finePrint.priciestDay.total, base, { minor: "never" })}</div>}
              <div>Dinners out: {sum.finePrint.dinners}</div>
              {sum.finePrint.cheapestTreat && <div>Cheapest treat: {sum.finePrint.cheapestTreat.merchant ?? sum.finePrint.cheapestTreat.note}, {money(sum.finePrint.cheapestTreat.base_amount, base)}</div>}
              <div>Per person per day: {money(sum.finePrint.perPersonPerDay, base, { minor: "never" })}</div>
            </div>
          </>
        )}
        {ev.settled && <div className="stamp"><div style={{ fontSize: 10, letterSpacing: 2 }}>TABULA</div><div style={{ fontSize: 22 }}>Settled</div><div style={{ fontSize: 10 }}>{shortDate(localToday())}</div></div>}
        <svg viewBox="0 0 100 4" preserveAspectRatio="none" style={{ position: "absolute", left: 0, bottom: -4, width: "100%", height: 8 }} aria-hidden="true">
          <path d={`M0,0 ${Array.from({ length: 25 }, (_, i) => `L${i * 4 + 2},4 L${i * 4 + 4},0`).join(" ")} Z`} fill="#FBF7EE" />
        </svg>
      </div>
      <p className="quiet" style={{ marginTop: 20 }}>Print or save as PDF from your browser.</p>
      <button className="btn primary" onClick={() => window.print()}>Print / Save PDF</button>
    </Modal>
  );
}
