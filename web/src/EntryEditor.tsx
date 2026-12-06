// One entry, every field: kind, accounts (transfers, card bills), currency and rate, category, what it pays
// towards (Lineup, owed, investment, goal, planned), trip, split with friends, tags (#business, GST…), client,
// receipt, warranty.

import { useEffect, useMemo, useState } from "react";
import type { Entry } from "@tabula/schema";
import {
  KNOWN_CURRENCIES, buildShares, convert, decimalsOf, localToday, newId, parseAmount, type SplitMode,
} from "@tabula/shared";
import { FOR_NAMES, linkTargets, relinkEffects, undoEffects, type ForKind } from "./links.ts";
import { useMoney } from "./format.ts";
import { api } from "./api.ts";
import { store, useAll, useSettings } from "./store.ts";
import { Field, Modal, openEntry, reduceMotion, useOpenEntry } from "./ui.tsx";

type Kind = Entry["kind"];
const KINDS: [Kind, string][] = [
  ["expense", "Money out"], ["income", "Money in"], ["transfer", "Transfer"], ["card_payment", "Card bill"],
  ["refund", "Refund"], ["settlement", "Settlement"], ["emi", "EMI"],
];
const TAGS = ["GST input", "TDS", "Tax 80C", "Tax 80D", "Reimbursable", "Receipt missing"];

const toText = (amount: number, currency: string) => {
  const d = decimalsOf(currency);
  return d ? (amount / 10 ** d).toFixed(d).replace(/\.?0+$/, "") : String(amount);
};

export function EntryEditorHost() {
  const open = useOpenEntry();
  if (!open) return null;
  return <EntryEditor key={open.seq} id={open.id} prefill={open.prefill} split={open.split} />;
}

function EntryEditor({ id, prefill, split }: { id: string; prefill?: Partial<Entry>; split?: boolean }) {
  const settings = useSettings()!;
  const accounts = useAll("account").filter((a) => !a.archived);
  const categories = useAll("category").filter((c) => !c.archived);
  const events = useAll("event").filter((e) => !e.archived);
  const people = useAll("person").filter((p) => !p.archived);
  const sources = useAll("source").filter((s) => !s.archived);
  // Re-read link targets when any of them change.
  const lineupItems = useAll("lineup_item");
  const owedItems = useAll("owed");
  const investments = useAll("investment");
  const goals = useAll("goal");
  const plannedItems = useAll("planned");
  const money = useMoney();
  const allShares = useAll("share");
  const isNew = id === "new";
  const existing = isNew ? undefined : store.get("entry", id);
  // Fields to start from: the entry being edited, or what the caller prefilled for a new one.
  const src: Partial<Entry> | undefined = existing ?? prefill;
  const base = settings.base_currency;
  const oldShares = useMemo(() => allShares.filter((s) => s.entry_id === id), [allShares, id]);

  const [kind, setKind] = useState<Kind>(src?.kind ?? "expense");
  const [amountText, setAmountText] = useState(src?.amount ? toText(src.amount, src.currency ?? base) : "");
  const [currency, setCurrency] = useState(src?.currency ?? base);
  const [rate, setRate] = useState(existing?.rate ?? "1");
  // A hidden holder (a friend paid) or archived account falls back to the usual default.
  const [accountId, setAccountId] = useState((src?.account_id && accounts.some((a) => a.id === src.account_id) ? src.account_id : null) ?? settings.default_account_id ?? accounts[0]?.id ?? "");
  const [toAccountId, setToAccountId] = useState(src?.to_account_id ?? "");
  const [toAmountText, setToAmountText] = useState(existing?.to_amount ? toText(existing.to_amount, accounts.find((a) => a.id === existing.to_account_id)?.currency ?? base) : "");
  const [categoryId, setCategoryId] = useState(src?.category_id ?? "");
  const [note, setNote] = useState(src?.note ?? "");
  const [merchant, setMerchant] = useState(src?.merchant ?? "");
  const [date, setDate] = useState(src?.date ?? localToday());
  const [tags, setTags] = useState<string[]>(src?.tags ?? []);
  const [eventId, setEventId] = useState(existing?.event_id ?? (isNew ? (settings.active_event_id ?? "") : ""));
  const [justMe, setJustMe] = useState(Boolean(existing?.just_me));
  const [sourceId, setSourceId] = useState(src?.source_id ?? "");
  const oldLink = existing?.for_kind && existing.for_id ? `${existing.for_kind}:${existing.for_id}` : "";
  const [link, setLink] = useState(oldLink || (prefill?.for_kind && prefill.for_id ? `${prefill.for_kind}:${prefill.for_id}` : ""));
  const [newPrice, setNewPrice] = useState(false);
  const [leftNowText, setLeftNowText] = useState("");
  const [oneOff, setOneOff] = useState(Boolean(existing?.one_off));
  const [feeText, setFeeText] = useState(existing?.fee ? toText(existing.fee, base) : "");
  const [warranty, setWarranty] = useState(existing?.warranty_until ?? "");
  const [receiptId, setReceiptId] = useState(existing?.receipt_id ?? null);
  // Split: participants (null = me), mode, values, payer.
  const [splitOn, setSplitOn] = useState(oldShares.length > 0 || Boolean(split));
  const [mode, setMode] = useState<SplitMode>("equal");
  // Split between: everyone with a share (a friend who only paid, with no share, is the payer, not a member).
  const [members, setMembers] = useState<(string | null)[]>(oldShares.length ? oldShares.filter((s) => s.owed > 0 || s.paid === 0).map((s) => s.person_id ?? null) : [null]);
  const [values, setValues] = useState<Record<string, string>>(
    Object.fromEntries(oldShares.map((s) => [s.person_id ?? "me", toText(s.owed, existing?.currency ?? base)])),
  );
  const [payer, setPayer] = useState<string>(oldShares.find((s) => s.paid > 0)?.person_id ?? "me");
  // A friend paid: the bill isn't in any of my accounts.
  const friendPaid = splitOn && payer !== "me" && kind === "expense";
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);

  const amount = parseAmount(amountText.trim(), currency) ?? 0;
  const account = accounts.find((a) => a.id === accountId);
  const toAccount = accounts.find((a) => a.id === toAccountId);
  const cats = categories.filter((c) => c.direction === (kind === "income" || kind === "refund" ? "income" : "expense"));
  const needsTo = kind === "transfer" || kind === "card_payment";
  const direction = kind === "income" || kind === "refund" ? "income" : "expense";
  const canLink = kind === "expense" || kind === "emi" || kind === "income";
  const targets = useMemo(() => (canLink ? linkTargets(direction) : []), [canLink, direction, lineupItems, owedItems, investments, goals, plannedItems]);
  const [linkKind, linkId] = (link ? link.split(":") : ["", ""]) as [ForKind | "", string];
  const target = targets.find((t) => t.kind === linkKind && t.id === linkId);
  const lineupItem = linkKind === "lineup" ? lineupItems.find((i) => i.id === linkId) : undefined;
  const owedItem = linkKind === "owed" ? owedItems.find((o) => o.id === linkId) : undefined;
  const linkIsNew = Boolean(link) && link !== oldLink;
  // Same link, different amount: the item is adjusted by the difference.
  const amountChanged = Boolean(existing) && link === oldLink && Boolean(link) && amount !== existing!.amount;
  const asks = linkIsNew || amountChanged;
  const pickLink = (v: string) => {
    setLink(v);
    const [k, i] = v.split(":");
    const t = targets.find((x) => x.kind === k && x.id === i);
    if (t && !amountText.trim() && t.amount) setAmountText(toText(t.amount, currency));
    if (t?.accountId && isNew && accounts.some((a) => a.id === t.accountId)) setAccountId(t.accountId);
    if (k === "lineup") {
      const item = lineupItems.find((x) => x.id === i);
      if (item?.category_id && !categoryId) setCategoryId(item.category_id);
      if (item && !note.trim()) setNote(item.name);
    } else if (t && !note.trim()) setNote(t.name);
  };
  const addCategory = async () => {
    const name = prompt(direction === "income" ? "New money-in category" : "New category")?.trim();
    if (!name) return;
    const id = newId();
    await store.write([{ entity: "category", record: { id, name, direction, keywords: [], archived: false, sort: categories.length } }]);
    setCategoryId(id);
  };

  // Foreign currency: look up the day's rate.
  useEffect(() => {
    if (currency === base) return setRate("1");
    if (existing && existing.currency === currency && existing.rate !== "0") return;
    api<{ rate: string | null }>(`/rates?base=${base}&quote=${currency}&date=${date}`).then((r) => setRate(r.rate ?? "0")).catch(() => setRate("0"));
  }, [currency, date, base]);

  const upload = async (file: File) => {
    const form = new FormData();
    form.set("file", file);
    const res = await fetch("/api/files", { method: "POST", body: form, headers: { authorization: `Bearer ${localStorage.getItem("tabula.token") ?? ""}` } });
    const body = await res.json();
    if (!res.ok) return setError(body.error ?? "Upload failed");
    setReceiptId(body.id);
    setTags((t) => t.filter((x) => x !== "Receipt missing"));
  };

  const save = async () => {
    if (!amount) return setError("Add an amount.");
    if (!accountId && !friendPaid) return setError("Choose the account.");
    if (splitOn && !justMe && members.length === 0) return setError("Choose who it's split between.");
    // A friend paid: `paid_by` keeps the entry out of my account balances (the account is only a placeholder);
    // the shares say who paid and who owes, and my share (if any) is my spending.
    const entryAccount = accountId || settings.default_account_id || accounts[0]?.id || "";
    if (needsTo && !toAccountId) return setError("Choose where the money went.");
    const entryId = existing?.id ?? newId();
    const fee = parseAmount(feeText.trim(), base);
    const toAmount = toAccount && toAccount.currency !== currency ? parseAmount(toAmountText.trim(), toAccount.currency) : null;
    const linked = canLink && linkKind && linkId ? { kind: linkKind as ForKind, id: linkId } : null;
    const leftNow = leftNowText.trim() ? parseAmount(leftNowText.trim(), currency) : null;
    // New link: move the item on. Changed amount: adjust by the difference. Unlinked or re-linked: undo the old move.
    const effects = relinkEffects(existing ?? null, linked ? { ...linked, amount, date } : null, { newPrice, leftNow, takeOut: kind === "income" });
    const record: Partial<Entry> & { id: string } = {
      id: entryId, kind, amount, currency, rate, base_amount: rate === "0" ? 0 : convert(amount, currency, base, rate), account_id: entryAccount, paid_by: friendPaid ? payer : null,
      to_account_id: needsTo ? toAccountId : null, to_amount: toAmount, category_id: needsTo ? null : categoryId || null,
      note: note.trim(), merchant: merchant.trim() || null, date, tags, source: existing?.source ?? "web", event_id: eventId || null,
      just_me: eventId ? justMe : null, source_id: sourceId || null, fee: fee || null, receipt_id: receiptId, warranty_until: warranty || null,
      for_kind: linked?.kind ?? null, for_id: linked?.id ?? null,
      interest: linked?.kind === "owed" ? effects.interest : null,
      one_off: kind === "income" ? oneOff : null,
      // Instalments covered belong to the old link; a new link starts at one.
      ...(link !== oldLink ? { covers: null } : {}),
    };
    const changes: { entity: string; record: Record<string, unknown> }[] = [{ entity: "entry", record }, ...(effects.changes as { entity: string; record: Record<string, unknown> }[])];
    for (const s of oldShares) changes.push({ entity: "share", record: { id: s.id, deleted: true } });
    const payerId = payer === "me" ? null : payer;
    if (splitOn && !justMe && (members.length > 1 || members[0] !== null || payerId !== null)) {
      const inputs = members.map((m) => ({
        personId: m,
        value: mode === "amount" ? (parseAmount(values[m ?? "me"] ?? "0", currency) ?? 0) : Number(values[m ?? "me"] ?? 0),
        paid: m === payerId ? amount : 0,
      }));
      const shares = buildShares(entryId, amount, mode, inputs);
      const sum = shares.reduce((a, s) => a + s.owed, 0);
      if (mode === "amount" && sum !== amount) return setError("The amounts must add up to the total.");
      // The payer isn't sharing the bill: they get a row with nothing owed.
      if (!members.includes(payerId)) shares.push({ entry_id: entryId, person_id: payerId, owed: 0, paid: amount });
      for (const s of shares) changes.push({ entity: "share", record: { id: newId(), ...s } });
    }
    await store.write(changes as never);
    // A moment of "Saved ✓" on the button, then close.
    setSaved(true);
    setTimeout(() => openEntry(null), reduceMotion() ? 0 : 450);
  };

  const remove = async () => {
    if (!existing || !confirm("Delete this entry?")) return;
    await store.write([
      { entity: "entry", record: { id: existing.id, deleted: true } },
      ...oldShares.map((s) => ({ entity: "share" as const, record: { id: s.id, deleted: true } })),
      ...undoEffects(existing),
    ]);
    openEntry(null);
  };

  const toggleTag = (t: string) => setTags((cur) => (cur.includes(t) ? cur.filter((x) => x !== t) : [...cur, t]));

  return (
    <Modal title={isNew ? "New entry" : "Entry"} onClose={() => openEntry(null)}>
      {error && <p className="error">{error}</p>}
      <div className="seg" role="group" style={{ flexWrap: "wrap", marginBottom: 16 }}>
        {KINDS.map(([k, l]) => <button key={k} aria-pressed={kind === k} onClick={() => setKind(k)}>{l}</button>)}
      </div>
      <div className="form-grid">
        <Field label="Amount"><input className="input mono" value={amountText} onChange={(e) => setAmountText(e.target.value)} autoFocus inputMode="decimal" /></Field>
        <Field label="Currency">
          <select className="input" value={currency} onChange={(e) => setCurrency(e.target.value)}>{KNOWN_CURRENCIES.map((c) => <option key={c}>{c}</option>)}</select>
        </Field>
        {currency !== base && (
          <Field label={`Rate (1 ${currency} in ${base})`}>
            <input className="input mono" value={rate} onChange={(e) => setRate(e.target.value.replace(/[^\d.]/g, "") || "0")} />
          </Field>
        )}
        <Field label="Date"><input className="input" type="date" value={date} onChange={(e) => setDate(e.target.value)} /></Field>
        {friendPaid ? (
          <p className="quiet" style={{ flexBasis: "100%", margin: "0 0 14px" }}>Paid by {people.find((p) => p.id === payer)?.name ?? "a friend"}: none of your accounts change.</p>
        ) : (
          <Field label={needsTo ? "From account" : "Account"}>
            <select className="input" value={accountId} onChange={(e) => setAccountId(e.target.value)}>{accounts.map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}</select>
          </Field>
        )}
        {needsTo && (
          <Field label="To account">
            <select className="input" value={toAccountId} onChange={(e) => setToAccountId(e.target.value)}>
              <option value="">Choose</option>
              {accounts.filter((a) => a.id !== accountId && (kind !== "card_payment" || a.kind === "credit_card")).map((a) => <option key={a.id} value={a.id}>{a.name}</option>)}
            </select>
          </Field>
        )}
        {needsTo && toAccount && toAccount.currency !== currency && (
          <Field label={`Arrived (${toAccount.currency})`}><input className="input mono" value={toAmountText} onChange={(e) => setToAmountText(e.target.value)} /></Field>
        )}
        {!needsTo && (
          <Field label="Category">
            <select className="input" value={categoryId} onChange={(e) => (e.target.value === "+new" ? void addCategory() : setCategoryId(e.target.value))}>
              <option value="">None</option>
              {cats.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}
              <option value="+new">+ New category…</option>
            </select>
          </Field>
        )}
        {canLink && (targets.length > 0 || link) && (
          <Field label={direction === "income" ? "Link to… (optional)" : "Pays towards… (optional)"}>
            <select className="input" value={link} onChange={(e) => pickLink(e.target.value)}>
              <option value="">{direction === "income" ? "Nothing" : "Nothing, just spending"}</option>
              {(["lineup", "owed", "investment", "goal", "planned"] as ForKind[]).map((k) => {
                const list = targets.filter((t) => t.kind === k);
                return list.length ? (
                  <optgroup key={k} label={FOR_NAMES[k]}>
                    {list.map((t) => <option key={t.id} value={`${k}:${t.id}`}>{t.name}</option>)}
                  </optgroup>
                ) : null;
              })}
              {link && !target && <option value={link}>(no longer here)</option>}
            </select>
          </Field>
        )}
        <Field label="Note"><input className="input" value={note} onChange={(e) => setNote(e.target.value)} /></Field>
        {sources.length > 0 && (
          <Field label="Client or source">
            <select className="input" value={sourceId} onChange={(e) => setSourceId(e.target.value)}>
              <option value="">None</option>
              {sources.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
            </select>
          </Field>
        )}
        {events.length > 0 && (
          <Field label="Trip or occasion">
            <select className="input" value={eventId} onChange={(e) => setEventId(e.target.value)}>
              <option value="">None</option>
              {events.map((ev) => <option key={ev.id} value={ev.id}>{ev.name}</option>)}
            </select>
          </Field>
        )}
        {currency !== base && account?.kind === "credit_card" && (
          <Field label={`Markup and fees (${base})`}><input className="input mono" value={feeText} onChange={(e) => setFeeText(e.target.value)} /></Field>
        )}
      </div>

      {asks && lineupItem && amount > 0 && amount !== lineupItem.usual_amount && (
        <div className="card" style={{ padding: 14, marginBottom: 16 }}>
          <p style={{ margin: "0 0 8px" }}>{lineupItem.name} usually costs <span className="mono">{money(lineupItem.usual_amount, lineupItem.currency)}</span>. Is <span className="mono">{money(amount, currency)}</span> the price now?</p>
          <div className="seg" role="group">
            <button aria-pressed={newPrice} onClick={() => setNewPrice(true)}>New price from now on</button>
            <button aria-pressed={!newPrice} onClick={() => setNewPrice(false)}>Just this once</button>
          </div>
        </div>
      )}
      {linkIsNew && lineupItem && <p className="quiet" style={{ marginTop: 0 }}>Saving renews {lineupItem.name} for another {lineupItem.usual_days} days.</p>}
      {asks && owedItem?.kind === "open" && (
        <Field label={`How much is left on ${owedItem.name} now? (optional, was ${money(owedItem.left, owedItem.currency)})`}>
          <input className="input mono" value={leftNowText} onChange={(e) => setLeftNowText(e.target.value)} placeholder={toText(Math.max(0, owedItem.left - amount), owedItem.currency)} />
        </Field>
      )}
      {linkIsNew && owedItem?.kind === "emi" && <p className="quiet" style={{ marginTop: 0 }}>Saving takes this off the {money(owedItem.left, owedItem.currency)} left on {owedItem.name}.</p>}
      {amountChanged && owedItem?.kind === "emi" && <p className="quiet" style={{ marginTop: 0 }}>What's left on {owedItem.name} changes by the difference.</p>}
      {existing && oldLink && link !== oldLink && <p className="quiet" style={{ marginTop: 0 }}>Saving takes this payment back out of what it was linked to before.</p>}
      {kind === "income" && (
        <label style={{ display: "flex", gap: 8, alignItems: "center", margin: "0 0 14px" }}>
          <input type="checkbox" className="check" checked={oneOff} onChange={(e) => setOneOff(e.target.checked)} /> One-off (a gift, a sale): not part of usual income
        </label>
      )}

      <div className="field">
        <span className="label">Tags</span>
        <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
          {[...new Set([...TAGS, ...tags])].map((t) => (
            <button key={t} className={`chip ${tags.includes(t) ? "solid" : "dashed"}`} style={{ cursor: "pointer", background: tags.includes(t) ? undefined : "none" }} onClick={() => toggleTag(t)}>{t}</button>
          ))}
          <input className="input" style={{ height: 32, width: 140 }} placeholder="Add tag" onKeyDown={(e) => {
            const v = (e.target as HTMLInputElement).value.trim();
            if (e.key === "Enter" && v) { toggleTag(v); (e.target as HTMLInputElement).value = ""; }
          }} />
        </div>
      </div>

      {eventId && (
        <label style={{ display: "flex", gap: 8, alignItems: "center", margin: "0 0 14px" }}>
          <input type="checkbox" className="check" checked={justMe} onChange={(e) => setJustMe(e.target.checked)} /> Just me (stays in the trip as personal)
        </label>
      )}

      {(kind === "expense" || kind === "income") && !justMe && (
        <div className="card" style={{ padding: 16, marginBottom: 16 }}>
          <label style={{ display: "flex", gap: 8, alignItems: "center" }}>
            <input type="checkbox" className="check" checked={splitOn} onChange={(e) => setSplitOn(e.target.checked)} /> Split with friends
          </label>
          {splitOn && (
            <>
              <div className="field" style={{ margin: "12px 0 4px" }}>
                <span className="label">Paid by</span>
                <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                  {[{ id: "me", name: "You" }, ...people].map((p) => (
                    <button key={p.id} className={`chip ${payer === p.id ? "solid" : "dashed"}`} style={{ cursor: "pointer", background: payer === p.id ? undefined : "none" }} onClick={() => setPayer(p.id)}>{p.name}</button>
                  ))}
                </div>
              </div>
              <div className="field" style={{ margin: "8px 0" }}>
                <span className="label">Split between</span>
                <div style={{ display: "flex", gap: 6, flexWrap: "wrap" }}>
                  {[{ id: null as string | null, name: "You" }, ...people].map((p) => (
                    <button key={p.id ?? "me"} className={`chip ${members.includes(p.id) ? "solid" : "dashed"}`} style={{ cursor: "pointer", background: members.includes(p.id) ? undefined : "none" }}
                      onClick={() => setMembers((m) => (m.includes(p.id) ? m.filter((x) => x !== p.id) : [...m, p.id]))}>{p.name}</button>
                  ))}
                  {people.length === 0 && <span className="quiet">Add a friend on Friends (a name is enough).</span>}
                </div>
                {!members.includes(null) && <span className="quiet" style={{ fontSize: 13 }}>Not your spending: you have no share.</span>}
              </div>
              <div className="seg" role="group" style={{ marginBottom: 10 }}>
                {(["equal", "amount", "shares", "percent"] as const).map((m) => <button key={m} aria-pressed={mode === m} onClick={() => setMode(m)}>{m === "equal" ? "Equally" : m === "amount" ? "By amount" : m === "shares" ? "By shares" : "By %"}</button>)}
              </div>
              {mode !== "equal" && members.map((m) => (
                <div key={m ?? "me"} style={{ display: "flex", gap: 10, alignItems: "center", marginBottom: 6 }}>
                  <span style={{ flex: 1 }}>{m ? people.find((p) => p.id === m)?.name : "You"}</span>
                  <input className="input mono" style={{ width: 120, height: 38 }} value={values[m ?? "me"] ?? ""} onChange={(e) => setValues((v) => ({ ...v, [m ?? "me"]: e.target.value }))} />
                </div>
              ))}
              {mode === "equal" && members.length > 0 && amount > 0 && (
                <p className="quiet" style={{ margin: 0, fontSize: 13 }}>{money(Math.round(amount / members.length), currency)} each, {members.length} {members.length === 1 ? "person" : "people"}.</p>
              )}
            </>
          )}
        </div>
      )}

      {/* Rarely needed: tucked away so the usual entry is amount, account, category, save. */}
      <details open={Boolean(existing?.merchant || warranty || receiptId)} style={{ marginBottom: 16 }}>
        <summary className="label" style={{ cursor: "pointer", marginBottom: 10 }}>More: payee, receipt, warranty</summary>
      <div className="form-grid">
        <Field label="Merchant or payee"><input className="input" value={merchant} onChange={(e) => setMerchant(e.target.value)} /></Field>
        <Field label="Warranty until"><input className="input" type="date" value={warranty} onChange={(e) => setWarranty(e.target.value)} /></Field>
      </div>
      <div className="field">
        <span className="label">Receipt</span>
        {receiptId ? (
          <span>
            <a href={`/api/files/${receiptId}`} target="_blank" rel="noreferrer" onClick={(e) => { e.preventDefault(); openFile(receiptId); }}>View receipt</a>{" "}
            <button className="btn small" onClick={() => setReceiptId(null)}>Remove</button>
          </span>
        ) : (
          <input type="file" accept="image/*,application/pdf" onChange={(e) => e.target.files?.[0] && upload(e.target.files[0])} />
        )}
      </div>
      </details>

      <div style={{ display: "flex", gap: 10, flexWrap: "wrap" }}>
        <button className="btn primary" onClick={save} disabled={saved}>{saved ? "Saved ✓" : "Save"}</button>
        {existing && <button className="btn" onClick={remove}>Delete</button>}
      </div>
    </Modal>
  );
}

/** Files need the auth header, so fetch and open as a blob. */
export async function openFile(id: string) {
  const res = await fetch(`/api/files/${id}`, { headers: { authorization: `Bearer ${localStorage.getItem("tabula.token") ?? ""}` } });
  if (!res.ok) return;
  window.open(URL.createObjectURL(await res.blob()), "_blank");
}
