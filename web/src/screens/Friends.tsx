// Friends and groups: IOUs, balances, settling up (marked by hand on the website). A friend is just a name;
// no invite, they don't need Tabula. "Copy reminder" / "Copy settle-up" give a message with UPI links (settle.ts).

import { useMemo, useState } from "react";
import type { Iou, Person } from "@tabula/schema";
import { balances, decimalsOf, localToday, newId, parseAmount } from "@tabula/shared";
import { copyReminder, copySettleUp } from "../settle.ts";
import { store, useAll, useSettings } from "../store.ts";
import { useMoney } from "../format.ts";
import { Field, Modal, Section } from "../ui.tsx";

export function Friends() {
  const people = useAll("person").filter((p) => !p.archived);
  const groups = useAll("group").filter((g) => !g.archived);
  const entries = useAll("entry");
  const shares = useAll("share");
  const ious = useAll("iou");
  const settings = useSettings()!;
  const money = useMoney();
  const base = settings.base_currency;
  const bal = useMemo(() => balances(entries, shares, ious), [entries, shares, ious]);
  const [editing, setEditing] = useState<Person | "new" | null>(null);
  const [iouFor, setIouFor] = useState<{ person: Person; kind: "lent" | "borrowed" | "settle" } | null>(null);
  const [groupForm, setGroupForm] = useState(false);

  const owedToMe = [...bal.values()].filter((v) => v > 0).reduce((a, b) => a + b, 0);
  const iOwe = -[...bal.values()].filter((v) => v < 0).reduce((a, b) => a + b, 0);

  return (
    <>
      <div style={{ display: "flex", alignItems: "baseline", justifyContent: "space-between", gap: 12, flexWrap: "wrap" }}>
        <h1 className="title">Friends</h1>
        <div style={{ display: "flex", gap: 8 }}>
          {bal.size > 0 && <button className="btn small" onClick={() => copySettleUp("Us", [...bal].map(([id, v]) => (v > 0 ? { from: id, to: "me", amount: v } : { from: "me", to: id, amount: -v })), people, base)}>Copy settle-up</button>}
          <button className="btn small" onClick={() => setGroupForm(true)}>New group</button>
          <button className="btn small primary" onClick={() => setEditing("new")}>Add a friend</button>
        </div>
      </div>
      <p className="sentence" style={{ fontSize: 24 }}>
        {owedToMe === 0 && iOwe === 0 ? "Everyone is settled." : (
          <>
            {owedToMe > 0 && <>Friends owe you <span className="mono">{money(owedToMe, base, { minor: "never" })}</span>. </>}
            {iOwe > 0 && <>You owe <span className="mono">{money(iOwe, base, { minor: "never" })}</span>.</>}
          </>
        )}
      </p>

      <Section title="People">
        {people.length === 0 && <div className="empty">Add a friend with just their name: no invite, they don't need Tabula. If they do use Tabula, add their email and your balances show up for them too.</div>}
        {people.map((p) => {
          const v = bal.get(p.id) ?? 0;
          return (
            <div key={p.id} className="row" style={{ gridTemplateColumns: "1fr auto auto" }}>
              <div>
                <div className="name">{p.name}</div>
                <div className="meta">{[p.email ? "Uses Tabula: sees your shared balance" : "Just a name", p.upi_id].filter(Boolean).join(" · ")}</div>
              </div>
              <span className={`amt${v > 0 ? " in" : ""}`}>{v === 0 ? "settled" : v > 0 ? `owes you ${money(v, base)}` : `you owe ${money(-v, base)}`}</span>
              <div style={{ display: "flex", gap: 6, flexWrap: "wrap", justifyContent: "flex-end" }}>
                <button className="btn small" onClick={() => setIouFor({ person: p, kind: "lent" })}>Lent</button>
                <button className="btn small" onClick={() => setIouFor({ person: p, kind: "borrowed" })}>Borrowed</button>
                {v !== 0 && <button className="btn small primary" onClick={() => setIouFor({ person: p, kind: "settle" })}>Settle up</button>}
                {v !== 0 && <button className="btn small" onClick={() => copyReminder(p, v, base)}>{v > 0 ? "Copy reminder" : "Copy “paying you”"}</button>}
                <button className="btn small" onClick={() => setEditing(p)}>Edit</button>
              </div>
            </div>
          );
        })}
      </Section>

      <Section title="Groups">
        {groups.length === 0 && <p className="quiet" style={{ padding: "12px 0" }}>Groups (Flatmates, Goa) make splitting with the same people quicker.</p>}
        {groups.map((g) => {
          const members = g.member_ids.map((id) => people.find((p) => p.id === id)?.name).filter(Boolean);
          const total = g.member_ids.reduce((a, id) => a + (bal.get(id) ?? 0), 0);
          return (
            <div key={g.id} className="row" style={{ gridTemplateColumns: "1fr auto" }}>
              <div><div className="name">{g.name}</div><div className="meta">{members.join(" · ")}</div></div>
              <span className="amt">{total === 0 ? "settled" : money(total, base, { sign: "in" })}</span>
            </div>
          );
        })}
      </Section>

      {editing && <PersonForm person={editing === "new" ? null : editing} onDone={() => setEditing(null)} />}
      {iouFor && <IouForm person={iouFor.person} kind={iouFor.kind} balance={bal.get(iouFor.person.id) ?? 0} onDone={() => setIouFor(null)} />}
      {groupForm && <GroupForm people={people} onDone={() => setGroupForm(false)} />}
    </>
  );
}

function PersonForm({ person, onDone }: { person: Person | null; onDone: () => void }) {
  const [name, setName] = useState(person?.name ?? "");
  const [email, setEmail] = useState(person?.email ?? "");
  const [upi, setUpi] = useState(person?.upi_id ?? "");
  const save = async () => {
    if (!name.trim()) return;
    await store.write([{ entity: "person", record: { id: person?.id ?? newId(), name: name.trim(), email: email.trim().toLowerCase() || null, upi_id: upi.trim() || null, archived: false } }]);
    onDone();
  };
  return (
    <Modal title={person ? "Edit friend" : "Add a friend"} onClose={onDone}>
      <Field label="Name"><input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus /></Field>
      <p className="quiet" style={{ marginTop: 0 }}>A name is enough. Nothing is sent to them.</p>
      <Field label="Email (optional: only if they use Tabula, so balances show up for them)"><input className="input" type="email" value={email} onChange={(e) => setEmail(e.target.value)} /></Field>
      <Field label="UPI id (for Settle up on the phone)"><input className="input" value={upi} onChange={(e) => setUpi(e.target.value)} placeholder="name@okaxis" /></Field>
      <div style={{ display: "flex", gap: 10 }}>
        <button className="btn primary" onClick={save}>Save</button>
        {person && <button className="btn" onClick={async () => { await store.write([{ entity: "person", record: { id: person.id, archived: true } }]); onDone(); }}>Archive</button>}
      </div>
    </Modal>
  );
}

function IouForm({ person, kind, balance, onDone }: { person: Person; kind: "lent" | "borrowed" | "settle"; balance: number; onDone: () => void }) {
  const settings = useSettings()!;
  const money = useMoney();
  const accounts = useAll("account").filter((a) => !a.archived);
  const base = settings.base_currency;
  const toText = (v: number) => String(v / 10 ** decimalsOf(base));
  const [amount, setAmount] = useState(kind === "settle" ? toText(Math.abs(balance)) : "");
  const [note, setNote] = useState("");
  const [account, setAccount] = useState("");
  const [date, setDate] = useState(localToday());
  const [writeOff, setWriteOff] = useState(false);
  const owesMe = kind === "settle" && balance > 0;
  const title = kind === "lent" ? `You lent ${person.name}` : kind === "borrowed" ? `${person.name} lent you` : `Settle up with ${person.name}`;
  const v = parseAmount(amount, base) ?? 0;
  const rest = owesMe ? Math.max(0, balance - v) : 0;
  const iou = (k: Iou["kind"], amt: number, acc: string | null, n = note.trim()) => ({
    entity: "iou" as const,
    record: { id: newId(), person_id: person.id, kind: k, amount: amt, currency: base, date, note: n, account_id: acc, event_id: null },
  });
  const save = async () => {
    const changes = [];
    if (v) changes.push(iou(kind === "settle" ? (balance > 0 ? "settle_received" : "settle_paid") : kind, v, account || null));
    // What they still owe, let go: counts as Gone in the month report; no account moves.
    if (owesMe && writeOff && rest > 0) changes.push(iou("forgave", rest, null, note.trim() || "Written off"));
    if (!changes.length) return;
    await store.write(changes);
    onDone();
  };
  const forgiveAll = async () => {
    if (!confirm(owesMe ? `Let ${person.name} off the ${money(balance, base)}? It counts as money gone.` : `${person.name} let you off the ${money(-balance, base)}?`)) return;
    await store.write([iou(owesMe ? "forgave" : "forgiven", Math.abs(balance), null, owesMe ? "Forgiven" : "They let me off")]);
    onDone();
  };
  return (
    <Modal title={title} onClose={onDone}>
      {kind === "settle" && <p className="quiet">{owesMe ? `${person.name} pays you.` : `You pay ${person.name}.`} Settling is marked by hand here; the phone can open UPI.</p>}
      <Field label={owesMe ? "They paid" : "Amount"}><input className="input mono" value={amount} onChange={(e) => setAmount(e.target.value)} autoFocus /></Field>
      {owesMe && rest > 0 && (
        <label style={{ display: "flex", gap: 8, alignItems: "center", margin: "0 0 14px" }}>
          <input type="checkbox" className="check" checked={writeOff} onChange={(e) => setWriteOff(e.target.checked)} /> Write off the rest ({money(rest, base)})
        </label>
      )}
      <Field label="Date"><input className="input" type="date" value={date} onChange={(e) => setDate(e.target.value)} /></Field>
      <Field label="Note"><input className="input" value={note} onChange={(e) => setNote(e.target.value)} /></Field>
      <Field label={owesMe ? "Into account (optional)" : "Account (optional)"}>
        <select className="input" value={account} onChange={(e) => setAccount(e.target.value)}>
          <option value="">None</option>{accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
        </select>
      </Field>
      <div style={{ display: "flex", gap: 10, flexWrap: "wrap" }}>
        <button className="btn primary" onClick={save}>Save</button>
        {kind === "settle" && <button className="btn" onClick={forgiveAll}>{owesMe ? "Forgive all" : "They let me off"}</button>}
      </div>
    </Modal>
  );
}

function GroupForm({ people, onDone }: { people: Person[]; onDone: () => void }) {
  const [name, setName] = useState("");
  const [members, setMembers] = useState<string[]>([]);
  return (
    <Modal title="New group" onClose={onDone}>
      <Field label="Name"><input className="input" value={name} onChange={(e) => setName(e.target.value)} autoFocus placeholder="Flatmates" /></Field>
      <div style={{ display: "flex", gap: 6, flexWrap: "wrap", marginBottom: 16 }}>
        {people.map((p) => (
          <button key={p.id} className={`chip ${members.includes(p.id) ? "solid" : "dashed"}`} style={{ cursor: "pointer", background: members.includes(p.id) ? undefined : "none" }}
            onClick={() => setMembers((m) => (m.includes(p.id) ? m.filter((x) => x !== p.id) : [...m, p.id]))}>{p.name}</button>
        ))}
      </div>
      <button className="btn primary" onClick={async () => {
        if (!name.trim()) return;
        await store.write([{ entity: "group", record: { id: newId(), name: name.trim(), member_ids: members, archived: false } }]);
        onDone();
      }}>Save</button>
    </Modal>
  );
}
