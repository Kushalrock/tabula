// Guided setup for newcomers. First "What do you want Tabula for?": everything (Free to spend) or just trips and
// splitting with friends. Every step can be skipped or gone back to; each step saves when you move on, so
// closing the tab half way loses nothing. Rows are prefilled so there is little to type.

import { useState, type ReactNode } from "react";
import { KNOWN_CURRENCIES, addDays, emiLeft, formatMoney, localToday, newId, parseAmount, type Grouping } from "@tabula/shared";
import type { EntityName } from "@tabula/schema";
import { store, useAll, useSettings } from "../store.ts";

type Mode = "full" | "splits";
type Step = "mode" | "currency" | "accounts" | "income" | "lineup" | "owed" | "invest" | "friends" | "trip" | "done";
const STEPS: Record<Mode, Step[]> = {
  full: ["mode", "currency", "accounts", "income", "lineup", "owed", "invest", "done"],
  splits: ["mode", "currency", "friends", "trip", "done"],
};

interface AccountRow { id: string; name: string; kind: "bank" | "cash" | "upi_wallet" | "credit_card"; balance: string; min: string; limit: string; billDay: string; dueDay: string }
interface IncomeRow { id: string; name: string; amount: string; day: string }
interface LineupRow { id: string; name: string; kind: "auto" | "prepaid" | "runs_out" | "bill"; amount: string; days: number; next: string }
interface OwedRow { id: string; name: string; kind: "emi" | "open"; monthly: string; months: string; left: string; day: string }
interface InvestRow { id: string; name: string; amount: string; day: string }
interface FriendRow { id: string; name: string; email: string }

/** Quick picks: tap to add; prices are a starting point (INR only). */
const PICKS: { name: string; kind: LineupRow["kind"]; inr: number; days: number }[] = [
  { name: "Netflix", kind: "auto", inr: 649, days: 30 },
  { name: "Spotify", kind: "auto", inr: 139, days: 30 },
  { name: "YouTube Premium", kind: "auto", inr: 149, days: 30 },
  { name: "Amazon Prime", kind: "auto", inr: 1499, days: 365 },
  { name: "Phone recharge", kind: "prepaid", inr: 859, days: 84 },
  { name: "Rent", kind: "bill", inr: 20000, days: 30 },
  { name: "Insurance", kind: "bill", inr: 15000, days: 365 },
  { name: "Skincare", kind: "runs_out", inr: 1200, days: 60 },
];
const KIND_WORD: Record<LineupRow["kind"], string> = { auto: "Charges itself", prepaid: "Prepaid", runs_out: "Runs out", bill: "Bill" };
const ACCOUNT_WORD: Record<AccountRow["kind"], string> = { bank: "Bank", cash: "Cash", upi_wallet: "Wallet", credit_card: "Card" };

const blankAccount = (name = "", kind: AccountRow["kind"] = "bank"): AccountRow => ({ id: newId(), name, kind, balance: "", min: "", limit: "", billDay: "", dueDay: "" });
const rowStyle = { borderBottom: "1px solid var(--rule)", padding: "8px 0", display: "flex", gap: 8, flexWrap: "wrap" as const, alignItems: "center" };

export function Onboarding() {
  const settings = useSettings();
  const people = useAll("person");
  const today = localToday();
  const [mode, setMode] = useState<Mode>(settings?.mode === "splits" ? "splits" : "full");
  const [step, setStep] = useState<Step>("mode");
  const [currency, setCurrency] = useState(settings?.base_currency ?? "");
  const [grouping, setGrouping] = useState<Grouping>((settings?.grouping as Grouping | undefined) ?? "international");
  const [accounts, setAccounts] = useState<AccountRow[]>([blankAccount("Cash", "cash"), blankAccount()]);
  const [income, setIncome] = useState<IncomeRow[]>([{ id: newId(), name: "", amount: "", day: "1" }]);
  const [lineup, setLineup] = useState<LineupRow[]>([]);
  const [owed, setOwed] = useState<OwedRow[]>([]);
  const [invest, setInvest] = useState<InvestRow[]>([]);
  const [friends, setFriends] = useState<FriendRow[]>([{ id: newId(), name: "", email: "" }, { id: newId(), name: "", email: "" }]);
  const [trip, setTrip] = useState({ id: newId(), name: "", start: today, end: "" });
  // Ids written per entity, so going back and removing a row deletes it again.
  const [written, setWritten] = useState<Partial<Record<EntityName, string[]>>>({});
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const steps = STEPS[mode];
  const at = steps.indexOf(step);
  const amt = (s: string) => (currency ? (parseAmount(s.trim(), currency) ?? 0) : 0);
  const day = (s: string) => (Number(s) >= 1 && Number(s) <= 31 ? Number(s) : null);
  const firstBank = accounts.find((a) => a.name.trim() && a.kind === "bank")?.id ?? accounts.find((a) => a.name.trim())?.id ?? null;
  const pickCurrency = (c: string) => {
    setCurrency(c);
    setGrouping(c === "INR" ? "indian" : "international");
  };

  /** Writes this step's rows and removes ones written before but since taken out. */
  const sync = async (entity: EntityName, records: Record<string, unknown>[]) => {
    const ids = records.map((r) => r.id as string);
    const gone = (written[entity] ?? []).filter((id) => !ids.includes(id));
    const changes = [...records.map((record) => ({ entity, record })), ...gone.map((id) => ({ entity, record: { id, deleted: true } }))];
    if (changes.length) await store.write(changes as Parameters<typeof store.write>[0]);
    setWritten((w) => ({ ...w, [entity]: ids }));
  };

  const saveStep = async (s: Step) => {
    if (s === "currency") {
      if (!currency) throw new Error("Choose your currency.");
      await store.write([{
        entity: "settings",
        record: { id: "main", base_currency: currency, grouping, fy_start_month: currency === "INR" ? 4 : 1, default_account_id: settings?.default_account_id ?? null, onboarded: false, mode },
      }]);
    }
    if (s === "accounts") {
      await sync("account", accounts.filter((a) => a.name.trim()).map((a, i) => {
        const bal = amt(a.balance.replace(/^-/, ""));
        const card = a.kind === "credit_card";
        return {
          id: a.id, name: a.name.trim(), nickname: a.name.trim().toLowerCase().split(/\s+/)[0], kind: a.kind, currency,
          opening_balance: card || a.balance.trim().startsWith("-") ? -bal : bal,
          colour: null, last4: null, archived: false, sort: i, min_balance: card ? null : amt(a.min) || null,
          credit_limit: card ? amt(a.limit) || null : null, bill_day: card ? day(a.billDay) : null, due_day: card ? day(a.dueDay) : null,
        };
      }));
    }
    if (s === "income") {
      await sync("source", income.filter((r) => r.name.trim() && amt(r.amount)).map((r) => ({
        id: r.id, name: r.name.trim(), direction: "income", expected: amt(r.amount), day: day(r.day) ?? 1, grace_days: 3, recurring: true,
        keywords: [r.name.trim().toLowerCase().split(/\s+/)[0]], archived: false,
      })));
    }
    if (s === "lineup") {
      await sync("lineup_item", lineup.filter((r) => r.name.trim()).map((r) => ({
        id: r.id, name: r.name.trim(), kind: r.kind, ends_on: r.next, started_on: addDays(r.next, -r.days), usual_amount: amt(r.amount), usual_days: r.days, currency,
        options: null, match: r.name.trim().toLowerCase(), account_id: firstBank, category_id: null, remind_days: 3, set_aside: 0, active: true, note: null,
      })));
    }
    if (s === "owed") {
      await sync("owed", owed.filter((r) => r.name.trim()).map((r) => {
        const monthly = amt(r.monthly);
        const months = Number(r.months) || 0;
        return {
          id: r.id, name: r.name.trim(), kind: r.kind, left: r.kind === "emi" ? emiLeft(monthly, months) : amt(r.left), must_amount: monthly, due_day: day(r.day),
          months_left: r.kind === "emi" ? months : null, usual_amount: null, currency, account_id: firstBank, remind_days: 3, active: true, note: null,
        };
      }));
    }
    if (s === "invest") {
      await sync("investment", invest.filter((r) => r.name.trim() && amt(r.amount)).map((r) => ({
        id: r.id, name: r.name.trim(), mode: "fixed", amount: amt(r.amount), day: day(r.day), currency, account_id: firstBank, put_in: 0, worth: null, worth_on: null,
        remind_days: 2, active: true, note: null,
      })));
    }
    if (s === "friends") {
      await sync("person", friends.filter((f) => f.name.trim()).map((f) => ({ id: f.id, name: f.name.trim(), email: f.email.trim().toLowerCase() || null, upi_id: null, archived: false })));
    }
    if (s === "trip") {
      const members = friends.filter((f) => f.name.trim()).map((f) => f.id);
      await sync("event", trip.name.trim() ? [{
        id: trip.id, name: trip.name.trim(), kind: "trip", start: trip.start, end: trip.end || null, budget: null, currency, member_ids: members,
        trip_rate: null, colour: "#2F3E6B", settled: false, archived: false,
      }] : []);
    }
  };

  const go = async (to: number, save: boolean) => {
    setError(null);
    setBusy(true);
    try {
      if (save) await saveStep(step);
      setStep(steps[Math.max(0, Math.min(steps.length - 1, to))]!);
    } catch (e) {
      setError(e instanceof Error ? e.message : "Could not save that.");
    } finally {
      setBusy(false);
    }
  };

  const finish = async () => {
    setBusy(true);
    const haveAccount = store.all("account").some((a) => !a.archived);
    const tripOn = mode === "splits" && (written.event ?? []).includes(trip.id) && trip.start <= today;
    await store.write([
      // Splits mode (or no accounts added): a Cash account is made quietly so entries have somewhere to sit.
      ...(haveAccount ? [] : [{ entity: "account" as const, record: { id: newId(), name: "Cash", nickname: "cash", kind: "cash" as const, currency, opening_balance: 0, colour: null, last4: null, archived: false, sort: 0 } }]),
      {
        entity: "settings",
        record: {
          id: "main", base_currency: currency, grouping, fy_start_month: currency === "INR" ? 4 : 1, onboarded: true, mode,
          default_account_id: settings?.default_account_id ?? null, active_event_id: tripOn ? trip.id : (settings?.active_event_id ?? null),
        },
      },
    ]);
    setBusy(false);
  };

  const money = (v: number) => (currency ? formatMoney(v, currency, { grouping, minor: "never" }) : String(v));
  const priced = (inr: number) => (currency === "INR" ? String(inr) : "");

  let body: ReactNode = null;
  let title = "";
  let hint = "";
  if (step === "mode") {
    title = "What do you want Tabula for?";
    hint = "You can switch later in Settings.";
    body = (
      <>
        {([["full", "Everything", "Know what's really free to spend: accounts, bills that come round, loans, investments."],
          ["splits", "Just trips and splitting with friends", "Who owes whom, and trips with one receipt at the end. Nothing else to set up."]] as const).map(([m, t, h]) => (
          <button key={m} className="card" onClick={() => { setMode(m); setStep("currency"); }}
            style={{ display: "block", width: "100%", textAlign: "left", cursor: "pointer", padding: 20, marginBottom: 12, color: "var(--ink)" }}>
            <div className="serif" style={{ fontSize: 26 }}>{t}</div>
            <div className="quiet" style={{ fontSize: 14 }}>{h}</div>
          </button>
        ))}
      </>
    );
  } else if (step === "currency") {
    title = "Your currency";
    hint = "Totals are shown in it. Other currencies keep their own amount and the rate used.";
    body = (
      <>
        <div style={{ display: "flex", gap: 8, flexWrap: "wrap", marginBottom: 12 }}>
          {["INR", "USD", "EUR", "GBP", "AED", "SGD"].map((c) => (
            <button key={c} className="btn" aria-pressed={currency === c} style={currency === c ? { background: "var(--ink)", color: "var(--bg)" } : undefined} onClick={() => pickCurrency(c)}>{c}</button>
          ))}
          <select className="input" value={currency} onChange={(e) => pickCurrency(e.target.value)} aria-label="Other currency">
            <option value="">Other…</option>{KNOWN_CURRENCIES.map((c) => <option key={c}>{c}</option>)}
          </select>
        </div>
        {currency && (
          <div className="seg" role="group" aria-label="Digit grouping">
            {(["indian", "international"] as const).map((g) => (
              <button key={g} aria-pressed={grouping === g} onClick={() => setGrouping(g)}><span className="mono">{formatMoney(125000000, currency, { grouping: g, bare: true })}</span></button>
            ))}
          </div>
        )}
      </>
    );
  } else if (step === "accounts") {
    title = "Where your money is";
    hint = "What each has right now. A bank minimum is money it wants kept; it's never counted as free.";
    const set = (id: string, f: Partial<AccountRow>) => setAccounts((l) => l.map((a) => (a.id === id ? { ...a, ...f } : a)));
    body = (
      <>
        {accounts.map((a) => (
          <div key={a.id} style={rowStyle}>
            <select className="input" style={{ width: 100 }} value={a.kind} onChange={(e) => set(a.id, { kind: e.target.value as AccountRow["kind"] })} aria-label="Kind">
              {(Object.keys(ACCOUNT_WORD) as AccountRow["kind"][]).map((k) => <option key={k} value={k}>{ACCOUNT_WORD[k]}</option>)}
            </select>
            <input className="input" style={{ flex: "2 1 150px" }} value={a.name} placeholder={a.kind === "credit_card" ? "HDFC card" : "HDFC Savings"} onChange={(e) => set(a.id, { name: e.target.value })} aria-label="Name" />
            <input className="input mono" style={{ flex: "1 1 100px" }} value={a.balance} placeholder={a.kind === "credit_card" ? "Owes now" : "Has now"} onChange={(e) => set(a.id, { balance: e.target.value })} aria-label="Balance now" />
            {a.kind === "credit_card" ? (
              <>
                <input className="input mono" style={{ width: 100 }} value={a.limit} placeholder="Limit" onChange={(e) => set(a.id, { limit: e.target.value })} aria-label="Limit" />
                <input className="input mono" style={{ width: 90 }} value={a.billDay} placeholder="Bill day" onChange={(e) => set(a.id, { billDay: e.target.value.replace(/\D/g, "") })} aria-label="Bill day" />
                <input className="input mono" style={{ width: 90 }} value={a.dueDay} placeholder="Due day" onChange={(e) => set(a.id, { dueDay: e.target.value.replace(/\D/g, "") })} aria-label="Due day" />
              </>
            ) : a.kind === "bank" ? (
              <input className="input mono" style={{ width: 110 }} value={a.min} placeholder="Minimum" onChange={(e) => set(a.id, { min: e.target.value })} aria-label="Minimum balance (optional)" />
            ) : null}
            <button className="btn small" aria-label="Remove" onClick={() => setAccounts((l) => l.filter((x) => x.id !== a.id))}>×</button>
          </div>
        ))}
        <div style={{ display: "flex", gap: 6, marginTop: 10, flexWrap: "wrap" }}>
          <button className="btn small" onClick={() => setAccounts((l) => [...l, blankAccount()])}>+ Bank</button>
          <button className="btn small" onClick={() => setAccounts((l) => [...l, blankAccount("", "credit_card")])}>+ Card</button>
          <button className="btn small" onClick={() => setAccounts((l) => [...l, blankAccount("", "upi_wallet")])}>+ Wallet</button>
        </div>
      </>
    );
  } else if (step === "income") {
    title = "Money that comes in every month";
    hint = "Salary, a retainer. It counts in Free to spend until its day; if it's late you're asked whether it arrived.";
    const set = (id: string, f: Partial<IncomeRow>) => setIncome((l) => l.map((r) => (r.id === id ? { ...r, ...f } : r)));
    body = (
      <>
        {income.map((r) => (
          <div key={r.id} style={rowStyle}>
            <input className="input" style={{ flex: "2 1 150px" }} value={r.name} placeholder="Salary" onChange={(e) => set(r.id, { name: e.target.value })} aria-label="Name" />
            <input className="input mono" style={{ flex: "1 1 110px" }} value={r.amount} placeholder="Amount" onChange={(e) => set(r.id, { amount: e.target.value })} aria-label="Amount" />
            <label style={{ display: "flex", alignItems: "center", gap: 6 }} className="quiet">on day
              <input className="input mono" style={{ width: 70 }} value={r.day} onChange={(e) => set(r.id, { day: e.target.value.replace(/\D/g, "") })} aria-label="Day of month" />
            </label>
          </div>
        ))}
        <button className="btn small" style={{ marginTop: 10 }} onClick={() => setIncome((l) => [...l, { id: newId(), name: "", amount: "", day: "1" }])}>+ Another</button>
      </>
    );
  } else if (step === "lineup") {
    title = "Things that come round again";
    hint = "Tap what you pay for. Fix the price and the next date if they're off; skip anything you're unsure of.";
    const set = (id: string, f: Partial<LineupRow>) => setLineup((l) => l.map((r) => (r.id === id ? { ...r, ...f } : r)));
    const added = new Set(lineup.map((r) => r.name));
    body = (
      <>
        <div style={{ display: "flex", gap: 6, flexWrap: "wrap", marginBottom: 12 }}>
          {PICKS.filter((p) => !added.has(p.name)).map((p) => (
            <button key={p.name} className="chip dashed" style={{ cursor: "pointer", background: "none", height: 36 }}
              onClick={() => setLineup((l) => [...l, { id: newId(), name: p.name, kind: p.kind, amount: priced(p.inr), days: p.days, next: addDays(today, Math.min(p.days, 30)) }])}>+ {p.name}</button>
          ))}
          <button className="chip dashed" style={{ cursor: "pointer", background: "none", height: 36 }} onClick={() => setLineup((l) => [...l, { id: newId(), name: "", kind: "auto", amount: "", days: 30, next: addDays(today, 30) }])}>+ Something else</button>
        </div>
        {lineup.map((r) => (
          <div key={r.id} style={rowStyle}>
            <input className="input" style={{ flex: "2 1 140px" }} value={r.name} placeholder="Name" onChange={(e) => set(r.id, { name: e.target.value })} aria-label="Name" />
            <select className="input" style={{ width: 140 }} value={r.kind} onChange={(e) => set(r.id, { kind: e.target.value as LineupRow["kind"] })} aria-label="Kind">
              {(Object.keys(KIND_WORD) as LineupRow["kind"][]).map((k) => <option key={k} value={k}>{KIND_WORD[k]}</option>)}
            </select>
            <input className="input mono" style={{ width: 100 }} value={r.amount} placeholder="Costs" onChange={(e) => set(r.id, { amount: e.target.value })} aria-label="Costs" />
            <select className="input" style={{ width: 120 }} value={r.days} onChange={(e) => set(r.id, { days: Number(e.target.value) })} aria-label="Every">
              {[[28, "28 days"], [30, "a month"], [60, "2 months"], [84, "84 days"], [90, "3 months"], [365, "a year"]].map(([d, l]) => <option key={d} value={d}>{l}</option>)}
            </select>
            <input className="input" type="date" style={{ width: 160 }} value={r.next} onChange={(e) => set(r.id, { next: e.target.value })} aria-label={r.kind === "runs_out" ? "Runs out around" : "Next on"} title={r.kind === "runs_out" ? "Runs out around" : "Next on"} />
            <button className="btn small" aria-label="Remove" onClick={() => setLineup((l) => l.filter((x) => x.id !== r.id))}>×</button>
          </div>
        ))}
      </>
    );
  } else if (step === "owed") {
    title = "Loans and EMIs";
    hint = "The EMI is held back from Free to spend each month. For a loan with no fixed EMI, say what's left.";
    const set = (id: string, f: Partial<OwedRow>) => setOwed((l) => l.map((r) => (r.id === id ? { ...r, ...f } : r)));
    body = (
      <>
        {owed.map((r) => (
          <div key={r.id} style={rowStyle}>
            <input className="input" style={{ flex: "2 1 140px" }} value={r.name} placeholder="Phone EMI" onChange={(e) => set(r.id, { name: e.target.value })} aria-label="Name" />
            <select className="input" style={{ width: 130 }} value={r.kind} onChange={(e) => set(r.id, { kind: e.target.value as OwedRow["kind"] })} aria-label="Kind">
              <option value="emi">EMI</option><option value="open">No fixed end</option>
            </select>
            <input className="input mono" style={{ width: 120 }} value={r.monthly} placeholder={r.kind === "emi" ? "Monthly" : "Must pay / month"} onChange={(e) => set(r.id, { monthly: e.target.value })} aria-label="Monthly" />
            {r.kind === "emi"
              ? <input className="input mono" style={{ width: 110 }} value={r.months} placeholder="Months left" onChange={(e) => set(r.id, { months: e.target.value.replace(/\D/g, "") })} aria-label="Months left" />
              : <input className="input mono" style={{ width: 110 }} value={r.left} placeholder="Left now" onChange={(e) => set(r.id, { left: e.target.value })} aria-label="Left now" />}
            <input className="input mono" style={{ width: 90 }} value={r.day} placeholder="Due day" onChange={(e) => set(r.id, { day: e.target.value.replace(/\D/g, "") })} aria-label="Due day" />
            <button className="btn small" aria-label="Remove" onClick={() => setOwed((l) => l.filter((x) => x.id !== r.id))}>×</button>
            {r.kind === "emi" && amt(r.monthly) > 0 && Number(r.months) > 0 && <div className="quiet" style={{ flexBasis: "100%", fontSize: 13 }}>{money(emiLeft(amt(r.monthly), Number(r.months)))} left</div>}
          </div>
        ))}
        <button className="btn small" style={{ marginTop: 10 }} onClick={() => setOwed((l) => [...l, { id: newId(), name: "", kind: "emi", monthly: "", months: "", left: "", day: "5" }])}>+ A loan or EMI</button>
      </>
    );
  } else if (step === "invest") {
    title = "Investing every month";
    hint = "SIPs and anything else you put in every month. Investments you make now and then can be added later in Lineup.";
    const set = (id: string, f: Partial<InvestRow>) => setInvest((l) => l.map((r) => (r.id === id ? { ...r, ...f } : r)));
    body = (
      <>
        {invest.map((r) => (
          <div key={r.id} style={rowStyle}>
            <input className="input" style={{ flex: "2 1 150px" }} value={r.name} placeholder="Index fund SIP" onChange={(e) => set(r.id, { name: e.target.value })} aria-label="Name" />
            <input className="input mono" style={{ width: 110 }} value={r.amount} placeholder="Monthly" onChange={(e) => set(r.id, { amount: e.target.value })} aria-label="Monthly" />
            <input className="input mono" style={{ width: 80 }} value={r.day} placeholder="Day" onChange={(e) => set(r.id, { day: e.target.value.replace(/\D/g, "") })} aria-label="Day" />
            <button className="btn small" aria-label="Remove" onClick={() => setInvest((l) => l.filter((x) => x.id !== r.id))}>×</button>
          </div>
        ))}
        <button className="btn small" style={{ marginTop: 10 }} onClick={() => setInvest((l) => [...l, { id: newId(), name: "", amount: "", day: "10" }])}>+ A SIP</button>
      </>
    );
  } else if (step === "friends") {
    title = "Who do you split with?";
    hint = "Names are enough; they don't need Tabula. If one of them uses Tabula, add their email and balances show up for them too.";
    const set = (id: string, f: Partial<FriendRow>) => setFriends((l) => l.map((r) => (r.id === id ? { ...r, ...f } : r)));
    body = (
      <>
        {friends.map((r) => (
          <div key={r.id} style={rowStyle}>
            <input className="input" style={{ flex: "1 1 160px" }} value={r.name} placeholder="Name" onChange={(e) => set(r.id, { name: e.target.value })} aria-label="Name" />
            <input className="input" style={{ flex: "1 1 200px" }} type="email" value={r.email} placeholder="Email (only if they use Tabula)" onChange={(e) => set(r.id, { email: e.target.value })} aria-label="Email" />
          </div>
        ))}
        <button className="btn small" style={{ marginTop: 10 }} onClick={() => setFriends((l) => [...l, { id: newId(), name: "", email: "" }])}>+ Another</button>
        {people.length > 0 && <p className="quiet" style={{ fontSize: 13 }}>Already here: {people.map((p) => p.name).join(", ")}.</p>}
      </>
    );
  } else if (step === "trip") {
    title = "A trip coming up?";
    hint = "Everything you add during the trip goes into it; at the end you get one receipt of who owes what.";
    body = (
      <div style={{ display: "flex", gap: 8, flexWrap: "wrap" }}>
        <input className="input" style={{ flex: "2 1 160px" }} value={trip.name} placeholder="Goa" onChange={(e) => setTrip({ ...trip, name: e.target.value })} aria-label="Trip name" />
        <label className="quiet" style={{ display: "flex", gap: 6, alignItems: "center" }}>from <input className="input" type="date" value={trip.start} onChange={(e) => setTrip({ ...trip, start: e.target.value })} /></label>
        <label className="quiet" style={{ display: "flex", gap: 6, alignItems: "center" }}>to <input className="input" type="date" value={trip.end} onChange={(e) => setTrip({ ...trip, end: e.target.value })} /></label>
      </div>
    );
  } else {
    title = "All set";
    const count = (e: EntityName) => (written[e] ?? []).length;
    const lines: [number, string][] = mode === "full"
      ? [[count("account"), "accounts"], [count("source"), "regular incomes"], [count("lineup_item"), "things that come round"], [count("owed"), "loans"], [count("investment"), "investments"]]
      : [[count("person"), "friends"], [count("event"), "trips"]];
    hint = mode === "full" ? "Home now shows what's really free to spend till month end. Anything skipped can be added any time." : "Home shows who owes whom. Add a split, or type “1200 dinner @asha”.";
    body = <p>{lines.filter(([n]) => n > 0).map(([n, w]) => `${n} ${w}`).join(" · ") || "Nothing added yet, and that's fine."}</p>;
  }

  const last = step === "done";
  return (
    <div className="center-page">
      <div className="card" style={{ maxWidth: 720 }}>
        {step !== "mode" && (
          <div style={{ display: "flex", gap: 4, marginBottom: 18 }} aria-label={`Step ${at} of ${steps.length - 1}`}>
            {steps.slice(1).map((s, i) => <span key={s} style={{ flex: 1, height: 4, borderRadius: 2, background: i < at ? "var(--accent)" : "var(--surface2)" }} />)}
          </div>
        )}
        <h1 className="title">{title}</h1>
        <p className="quiet" style={{ marginTop: 0 }}>{hint}</p>
        {error && <p className="error">{error}</p>}
        <div style={{ marginTop: 18 }}>{body}</div>
        {step !== "mode" && (
          <div style={{ display: "flex", gap: 10, marginTop: 24, flexWrap: "wrap" }}>
            <button className="btn" onClick={() => go(at - 1, false)} disabled={busy}>Back</button>
            {last
              ? <button className="btn primary" onClick={finish} disabled={busy}>Start using Tabula</button>
              : <button className="btn primary" onClick={() => go(at + 1, true)} disabled={busy || (step === "currency" && !currency)}>Next</button>}
            {!last && step !== "currency" && <button className="btn" onClick={() => go(at + 1, false)} disabled={busy}>Skip</button>}
          </div>
        )}
      </div>
    </div>
  );
}
