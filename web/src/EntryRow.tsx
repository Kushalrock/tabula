import type { Entry } from "@tabula/schema";
import { useAll } from "./store.ts";
import { isMoneyIn, shortDate, useMoney } from "./format.ts";
import { openEntry } from "./ui.tsx";

export function EntryRow({ e, showDate = true, selected, onSelect }: { e: Entry; showDate?: boolean; selected?: boolean; onSelect?: (on: boolean) => void }) {
  const money = useMoney();
  const categories = useAll("category");
  const accounts = useAll("account");
  const events = useAll("event");
  const cat = categories.find((c) => c.id === e.category_id)?.name;
  const acc = accounts.find((a) => a.id === e.account_id)?.name;
  const to = accounts.find((a) => a.id === e.to_account_id)?.name;
  const ev = events.find((x) => x.id === e.event_id)?.name;
  const inMoney = isMoneyIn(e);
  const quiet = e.kind === "transfer" || e.kind === "card_payment";
  const title = quiet && to ? `${acc} → ${to}` : (e.merchant ?? (e.note || cat || "Entry"));
  const meta = [quiet ? (e.kind === "card_payment" ? "Card bill" : "Transfer") : cat, quiet ? null : acc, ev, ...e.tags.map((t) => `#${t}`)].filter(Boolean).join(" · ");
  return (
    <div className={`row${onSelect ? " selectable" : ""}`} onClick={() => openEntry(e.id)} role="button" tabIndex={0} onKeyDown={(k) => k.key === "Enter" && openEntry(e.id)}>
      {onSelect && (
        <input type="checkbox" className="check" checked={Boolean(selected)} aria-label="Select" onClick={(x) => x.stopPropagation()} onChange={(x) => onSelect(x.target.checked)} />
      )}
      <span className="date">{showDate ? shortDate(e.date) : ""}</span>
      <div>
        <div className="name">{title}</div>
        <div className="meta">{meta}</div>
      </div>
      <span className={`amt${inMoney ? " in" : quiet ? " quiet" : ""}`}>
        {money(e.amount, e.currency, { sign: inMoney ? "in" : "never" })}
      </span>
    </div>
  );
}
