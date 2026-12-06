// Merchant clean-up rules (shown in Settings): raw text in a message → a clean name and a category.
// Re-reading stored messages applies changed rules to what is already in To confirm.

import { useState } from "react";
import { newId } from "@tabula/shared";
import type { MerchantRule } from "@tabula/schema";
import { api } from "./api.ts";
import { store, useAll } from "./store.ts";
import { Field, Modal } from "./ui.tsx";
import { nameOf } from "./plan.ts";

export function MerchantRules() {
  const categories = useAll("category").filter((c) => !c.archived);
  const rules = useAll("merchant_rule");
  const [rule, setRule] = useState<MerchantRule | "new" | null>(null);
  const [msg, setMsg] = useState<string | null>(null);
  const reprocess = async () => {
    const r = await api<{ checked: number; detected: number }>("/inbound/reprocess", { method: "POST" });
    setMsg(`Re-read ${r.checked} stored messages; ${r.detected} new payments in To confirm.`);
    await store.pull();
  };
  return (
    <section className="section">
      <div className="section-head">
        <h2 className="serif" style={{ fontSize: 28, margin: 0 }}>Merchant names</h2>
        <button className="btn small" onClick={() => setRule("new")}>Add rule</button>
      </div>
      <div className="rows">
        <p className="quiet" style={{ margin: "10px 0" }}>When a message contains the words, the payment gets this name and category. Renaming a payment in To confirm makes a rule for you.</p>
        {rules.map((r) => (
          <div key={r.id} className="row" style={{ gridTemplateColumns: "1fr auto", cursor: "pointer" }} onClick={() => setRule(r)}>
            <div><div className="name">“{r.pattern}” → {r.name}</div><div className="meta">{nameOf(categories, r.category_id)}</div></div>
            <span />
          </div>
        ))}
        <button className="btn small" style={{ marginTop: 12 }} onClick={reprocess}>Re-read stored messages</button>
        {msg && <p className="quiet">{msg}</p>}
      </div>
      {rule && <RuleForm rule={rule === "new" ? null : rule} onDone={() => setRule(null)} />}
    </section>
  );
}

function RuleForm({ rule, onDone }: { rule: MerchantRule | null; onDone: () => void }) {
  const categories = useAll("category").filter((c) => !c.archived);
  const [pattern, setPattern] = useState(rule?.pattern ?? "");
  const [name, setName] = useState(rule?.name ?? "");
  const [cat, setCat] = useState(rule?.category_id ?? "");
  return (
    <Modal title={rule ? "Edit rule" : "New rule"} onClose={onDone}>
      <Field label="When the text contains"><input className="input" value={pattern} onChange={(e) => setPattern(e.target.value)} autoFocus placeholder="swiggy*dineout" /></Field>
      <Field label="Call it"><input className="input" value={name} onChange={(e) => setName(e.target.value)} placeholder="Swiggy Dineout" /></Field>
      <Field label="Category"><select className="input" value={cat} onChange={(e) => setCat(e.target.value)}><option value="">—</option>{categories.map((c) => <option key={c.id} value={c.id}>{c.name}</option>)}</select></Field>
      <div style={{ display: "flex", gap: 10 }}>
        <button className="btn primary" onClick={async () => {
          if (!pattern.trim() || !name.trim()) return;
          await store.write([{ entity: "merchant_rule", record: { id: rule?.id ?? newId(), pattern: pattern.trim().toLowerCase(), name: name.trim(), category_id: cat || null } }]);
          onDone();
        }}>Save</button>
        {rule && <button className="btn" onClick={async () => { await store.remove("merchant_rule", rule.id); onDone(); }}>Delete</button>}
      </div>
    </Modal>
  );
}
