// Accounts: banks (with an optional minimum never counted as free), cards (limit, bill, EMIs sitting on the
// card), cash, wallets. Loans and EMIs are entered by hand in Lineup → I owe.

import { useState } from "react";
import { Link } from "wouter";
import { ACCOUNT_KINDS, type Account } from "@tabula/schema";
import { KNOWN_CURRENCIES, cardSummary, decimalsOf, localToday, newId, parseAmount } from "@tabula/shared";
import { store, useAll, useSettings } from "../store.ts";
import { balanceOf, shortDate, useMoney } from "../format.ts";
import { Field, Modal, Section } from "../ui.tsx";

const KIND_NAMES: Record<string, string> = {
  bank: "Bank", cash: "Cash", upi_wallet: "UPI wallet", foreign_cash: "Foreign cash",
  credit_card: "Credit card", loan: "Loan", investment: "Investment",
};

const text = (v: number | null | undefined, cur: string) => (v ? String(v / 10 ** decimalsOf(cur)) : "");

export function Accounts() {
  const accounts = useAll("account").filter((a) => !a.archived).sort((a, b) => a.sort - b.sort);
  const entries = useAll("entry");
  const owed = useAll("owed");
  const money = useMoney();
  const today = localToday();
  const [editing, setEditing] = useState<Account | "new" | null>(null);
  const groups: [string, Account[]][] = [
    ["Everyday", accounts.filter((a) => ["bank", "cash", "upi_wallet", "foreign_cash"].includes(a.kind))],
    ["Cards", accounts.filter((a) => a.kind === "credit_card")],
    ["Loans", accounts.filter((a) => a.kind === "loan")],
    ["Investments", accounts.filter((a) => a.kind === "investment")],
  ];

  return (
    <>
      <div style={{ display: "flex", alignItems: "baseline", justifyContent: "space-between", gap: 16, flexWrap: "wrap" }}>
        <h1 className="title">Accounts</h1>
        <button className="btn small" onClick={() => setEditing("new")}>Add account</button>
      </div>
      <p className="quiet" style={{ marginTop: 0 }}>Where your money is. Loans, EMIs and investments you pay into are kept in <Link href="/lineup">Lineup</Link>.</p>
      {groups.filter(([, l]) => l.length).map(([title, list]) => (
        <Section key={title} title={title}>
          {list.map((a) => {
            const bal = balanceOf(a, entries);
            const card = a.kind === "credit_card" ? cardSummary(a, entries, owed, today) : null;
            return (
              <div key={a.id} style={{ padding: "14px 0", borderBottom: "1px solid var(--rule)" }}>
                <div className="row" style={{ border: 0, padding: 0, cursor: "pointer" }} onClick={() => setEditing(a)}>
                  <span className="date">{a.last4 ? `··${a.last4}` : ""}</span>
                  <div>
                    <div className="name">{a.name}</div>
                    <div className="meta">
                      {[KIND_NAMES[a.kind], a.nickname && `word: ${a.nickname}`, a.currency, a.min_balance ? `keep ${money(a.min_balance, a.currency, { minor: "never" })} in it` : null].filter(Boolean).join(" · ")}
                    </div>
                  </div>
                  <span className="amt">{card ? money(card.used, a.currency) : money(bal, a.currency)}</span>
                </div>
                {card && (
                  <div style={{ marginLeft: 78, marginTop: 8 }}>
                    {card.limit && <div className="bar" style={{ maxWidth: 360 }}><span style={{ width: `${Math.min(100, ((card.used + card.emiOwed) / card.limit) * 100)}%`, background: "var(--ink-oxblood)" }} /></div>}
                    <p className="quiet" style={{ margin: "6px 0", fontSize: 13 }}>
                      {[card.used ? `owes ${money(card.used, a.currency)}` : "owes nothing", card.limit ? `limit ${money(card.limit, a.currency, { minor: "never" })}` : null,
                        card.available !== null ? `${money(card.available, a.currency, { minor: "never" })} free to use` : null,
                        card.lastStatement ? `bill so far ${money(card.billSoFar, a.currency)}` : null,
                        card.nextStatement ? `statement ${shortDate(card.nextStatement)}` : null, card.dueDate ? `due ${shortDate(card.dueDate)}` : null].filter(Boolean).join(" · ")}
                    </p>
                    {!card.limit && !card.nextStatement && <p className="quiet" style={{ margin: "4px 0", fontSize: 13 }}>Add the limit and bill dates to see the bill so far.</p>}
                    {card.emis.map((o) => (
                      <p key={o.id} style={{ margin: "4px 0", fontSize: 13 }}>
                        EMI · {o.name}: {money(o.left, o.currency, { minor: "never" })} left
                        {o.months_left ? ` · ${o.months_left} ${o.months_left === 1 ? "month" : "months"} of ${money(o.must_amount, o.currency, { minor: "never" })}` : ""}
                      </p>
                    ))}
                    {card.emiOwed > 0 && <p className="quiet" style={{ margin: "4px 0", fontSize: 13 }}>{money(card.emiOwed, a.currency, { minor: "never" })} of EMIs after this month blocks the limit but isn't due yet.</p>}
                  </div>
                )}
              </div>
            );
          })}
        </Section>
      ))}

      {editing && <AccountForm account={editing === "new" ? null : editing} onDone={() => setEditing(null)} />}
    </>
  );
}

function AccountForm({ account, onDone }: { account: Account | null; onDone: () => void }) {
  const settings = useSettings()!;
  const count = useAll("account").length;
  const [name, setName] = useState(account?.name ?? "");
  const [nickname, setNickname] = useState(account?.nickname ?? "");
  const [kind, setKind] = useState<Account["kind"]>(account?.kind ?? "bank");
  const [currency, setCurrency] = useState(account?.currency ?? settings.base_currency);
  const [opening, setOpening] = useState(account?.opening_balance ? String(account.opening_balance / 10 ** decimalsOf(account.currency)) : "");
  const [last4, setLast4] = useState(account?.last4 ?? "");
  const [limit, setLimit] = useState(text(account?.credit_limit, currency));
  const [billDay, setBillDay] = useState(account?.bill_day ? String(account.bill_day) : "");
  const [dueDay, setDueDay] = useState(account?.due_day ? String(account.due_day) : "");
  const [minimum, setMinimum] = useState(text(account?.min_balance, currency));
  const everyday = kind === "bank" || kind === "cash" || kind === "upi_wallet";

  const save = async () => {
    if (!name.trim()) return;
    const neg = opening.trim().startsWith("-");
    const amt = parseAmount(opening.trim().replace(/^-/, ""), currency) ?? 0;
    const day = (s: string) => (Number(s) >= 1 && Number(s) <= 31 ? Number(s) : null);
    await store.write([{
      entity: "account",
      record: {
        id: account?.id ?? newId(), name: name.trim(), nickname: nickname.trim().toLowerCase().split(/\s+/)[0] || null, kind, currency,
        opening_balance: neg ? -amt : amt, colour: account?.colour ?? null, last4: last4.trim() || null, archived: false, sort: account?.sort ?? count,
        credit_limit: kind === "credit_card" ? parseAmount(limit, currency) : null, bill_day: kind === "credit_card" ? day(billDay) : null, due_day: kind === "credit_card" ? day(dueDay) : null,
        min_balance: everyday ? (parseAmount(minimum.trim(), currency) || null) : null,
      },
    }]);
    onDone();
  };

  return (
    <Modal title={account ? account.name : "Add account"} onClose={onDone}>
      <div className="form-grid">
        <Field label="Name"><input className="input" value={name} onChange={(e) => setName(e.target.value)} placeholder="HDFC Savings" autoFocus /></Field>
        <Field label="Quick-add word"><input className="input" value={nickname} onChange={(e) => setNickname(e.target.value)} placeholder="hdfc" /></Field>
        <Field label="Kind">
          <select className="input" value={kind} onChange={(e) => setKind(e.target.value as Account["kind"])}>{ACCOUNT_KINDS.map((k) => <option key={k} value={k}>{KIND_NAMES[k]}</option>)}</select>
        </Field>
        <Field label="Currency"><select className="input" value={currency} onChange={(e) => setCurrency(e.target.value)}>{KNOWN_CURRENCIES.map((c) => <option key={c}>{c}</option>)}</select></Field>
        <Field label={kind === "credit_card" || kind === "loan" ? "Owed before Tabula (negative)" : "Balance before Tabula"}><input className="input mono" value={opening} onChange={(e) => setOpening(e.target.value)} placeholder="0" /></Field>
        <Field label="Last four digits"><input className="input mono" value={last4} maxLength={4} onChange={(e) => setLast4(e.target.value.replace(/\D/g, ""))} /></Field>
        {everyday && (
          <Field label="Minimum balance (optional)"><input className="input mono" value={minimum} onChange={(e) => setMinimum(e.target.value)} placeholder="1000" /></Field>
        )}
        {kind === "credit_card" && (
          <>
            <Field label="Credit limit"><input className="input mono" value={limit} onChange={(e) => setLimit(e.target.value)} /></Field>
            <Field label="Statement day"><input className="input mono" value={billDay} onChange={(e) => setBillDay(e.target.value.replace(/\D/g, ""))} placeholder="20" /></Field>
            <Field label="Due day"><input className="input mono" value={dueDay} onChange={(e) => setDueDay(e.target.value.replace(/\D/g, ""))} placeholder="8" /></Field>
          </>
        )}
      </div>
      {everyday && <p className="quiet" style={{ marginTop: 0, fontSize: 13 }}>The minimum is money the bank wants you to keep. It's never counted as free to spend.</p>}
      <div style={{ display: "flex", gap: 10, flexWrap: "wrap" }}>
        <button className="btn primary" onClick={save}>Save</button>
        {account && <button className="btn" onClick={async () => { await store.write([{ entity: "account", record: { id: account.id, archived: true } }]); onDone(); }}>Archive (entries stay)</button>}
      </div>
    </Modal>
  );
}
