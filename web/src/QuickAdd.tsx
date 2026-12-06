// One-line add: type "5600 shoes cash", press Enter. Solid chips were understood from the words;
// dashed chips are defaults. A toast offers Undo for a few seconds.

import { useMemo, useRef, useState } from "react";
import { buildShares, newId, parseQuickAdd } from "@tabula/shared";
import { store, useAll, useSettings } from "./store.ts";
import { entryFromQuickAdd, quickAddContext } from "./entries.ts";
import { shortDate, useMoney } from "./format.ts";
import { openEntry } from "./ui.tsx";

export function QuickAdd() {
  const [line, setLine] = useState("");
  const [toast, setToast] = useState<{ id: string; text: string } | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const settings = useSettings();
  const money = useMoney();
  // Re-parse when records change (new accounts, categories).
  const accounts = useAll("account");
  const categories = useAll("category");

  const result = useMemo(() => (line.trim() ? parseQuickAdd(line, quickAddContext()) : null), [line, accounts, categories]);

  const save = async () => {
    if (!result?.ok || !settings) return;
    const entry = { ...entryFromQuickAdd(result, settings.base_currency), id: newId() };
    // "@asha @ravi": split equally between me and the friends named (unknown names become friends). "/3" alone opens the editor.
    const names = result.split?.people ?? [];
    const changes: Parameters<typeof store.write>[0] = [{ entity: "entry", record: entry }];
    if (names.length) {
      const people = store.all("person").filter((p) => !p.archived);
      const ids = names.map((n) => {
        const found = people.find((p) => p.name.toLowerCase() === n.toLowerCase()) ?? people.find((p) => p.name.toLowerCase().startsWith(n.toLowerCase()));
        if (found) return found.id;
        const id = newId();
        changes.push({ entity: "person", record: { id, name: n[0]!.toUpperCase() + n.slice(1), email: null, upi_id: null, archived: false } });
        return id;
      });
      const members: (string | null)[] = [null, ...new Set(ids)];
      for (const sh of buildShares(entry.id, entry.amount, "equal", members.map((m) => ({ personId: m, value: 1, paid: m === null ? entry.amount : 0 })))) {
        changes.push({ entity: "share", record: { id: newId(), ...sh } });
      }
    }
    await store.write(changes);
    setLine("");
    clearTimeout(timer.current);
    if (result.split && !names.length) openEntry(entry.id, undefined, true);
    setToast({ id: entry.id, text: names.length ? `Saved, split ${names.length + 1} ways` : "Saved" });
    timer.current = setTimeout(() => setToast(null), 5000);
  };

  const undo = async () => {
    if (!toast) return;
    const shares = store.all("share").filter((x) => x.entry_id === toast.id);
    await store.write([{ entity: "entry", record: { id: toast.id, deleted: true } }, ...shares.map((x) => ({ entity: "share" as const, record: { id: x.id, deleted: true } }))]);
    setToast(null);
  };

  const chip = (field: string, text: string) => (
    <span key={field} className={`chip ${result?.parsed.includes(field as never) ? "solid" : "dashed"}`}>{text}</span>
  );

  const name = (list: { id: string; name: string }[], id: string | null) => list.find((x) => x.id === id)?.name;

  return (
    <div className="quick">
      <label className="label" htmlFor="quick-add">Quick add</label>
      <input
        id="quick-add"
        value={line}
        placeholder="5600 shoes cash"
        autoComplete="off"
        onChange={(e) => setLine(e.target.value)}
        onKeyDown={(e) => e.key === "Enter" && void save()}
      />
      <div className="chips" aria-live="polite">
        {result && !result.ok && <span className="chip dashed">Add an amount</span>}
        {result?.ok && (
          <>
            {chip("amount", `${result.direction === "income" ? "+" : ""}${money(result.amount!, result.currency)}`)}
            {result.note && <span className="chip solid">{result.note}</span>}
            {chip("category", name(categories, result.category_id) ?? "No category")}
            {chip("account", name(accounts, result.account_id) ?? "No account")}
            {chip("date", shortDate(result.date))}
            {result.split && chip("split", result.split.ways ? `Split ${result.split.ways} ways` : `Split with ${result.split.people.join(", ")}`)}
            {result.tags.map((t) => <span key={t} className="chip solid">#{t}</span>)}
          </>
        )}
      </div>
      {toast && (
        <div className="toast" role="status">
          {toast.text}
          <button onClick={() => { openEntry(toast.id); setToast(null); }} title="Link it to Lineup, a loan or an investment">Edit</button>
          <button onClick={undo}>Undo</button>
        </div>
      )}
    </div>
  );
}
