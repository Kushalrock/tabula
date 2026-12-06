// Messages to paste in a chat: a reminder to one friend, or a whole settle-up. UPI links go to my UPI id
// (settings.upi_id) when they owe me, and to theirs (person.upi_id) when I owe them. Each is asked once.

import type { Person } from "@tabula/schema";
import { decimalsOf, formatMoney, type Grouping } from "@tabula/shared";
import { store } from "./store.ts";

const ASKED = "tabula.upiAsked";
const askedBefore = () => {
  try {
    return localStorage.getItem(ASKED) === "1";
  } catch {
    return false;
  }
};

/** My UPI id; asks once when missing (Skip = no link, and no asking again in this browser). */
export async function myUpiId(): Promise<string | null> {
  const s = store.get("settings", "main");
  if (s?.upi_id) return s.upi_id;
  if (askedBefore() || s?.base_currency !== "INR") return null;
  try {
    localStorage.setItem(ASKED, "1");
  } catch { /* private window */ }
  const v = (prompt("Your UPI id, so friends can pay you in one tap (asked once; leave empty to skip)", "") ?? "").trim();
  if (!v) return null;
  await store.write([{ entity: "settings", record: { id: "main", upi_id: v } }]);
  return v;
}

/** A friend's UPI id; asks once (optional) and saves it on the person. */
export async function theirUpiId(p: Person): Promise<string | null> {
  if (p.upi_id) return p.upi_id;
  if (store.get("settings", "main")?.base_currency !== "INR") return null;
  const v = (prompt(`${p.name}'s UPI id, to pay them in one tap (optional)`, "") ?? "").trim();
  if (!v) return null;
  await store.write([{ entity: "person", record: { id: p.id, upi_id: v } }]);
  return v;
}

export function upiPay(upi: string, name: string, amount: number, currency: string, note: string): string {
  const d = decimalsOf(currency);
  const q = new URLSearchParams({ pa: upi, pn: name, am: (amount / 10 ** d).toFixed(d), cu: currency, tn: note.slice(0, 50) });
  return `upi://pay?${q.toString()}`;
}

export function moneyText(amount: number, currency: string): string {
  const s = store.get("settings", "main");
  return formatMoney(amount, currency, { grouping: (s?.grouping as Grouping | undefined) ?? "international", minor: "never" });
}

export async function copyText(text: string): Promise<void> {
  try {
    await navigator.clipboard.writeText(text);
    alert("Copied. Paste it in your chat.");
  } catch {
    prompt("Copy this", text);
  }
}

/** One friend: they owe me (with my UPI link) or I owe them (with theirs). `balance` > 0 = they owe me. */
export async function copyReminder(p: Person, balance: number, currency: string): Promise<void> {
  const amount = Math.abs(balance);
  if (balance > 0) {
    const upi = await myUpiId();
    await copyText(`Hi ${p.name}, a gentle reminder: you owe me ${moneyText(amount, currency)}.${upi ? ` Pay here: ${upiPay(upi, "Me", amount, currency, "Settling up")}` : ""}`);
  } else {
    const upi = await theirUpiId(p);
    const link = upi ? upiPay(upi, p.name, amount, currency, "Settling up") : null;
    await copyText(`Hi ${p.name}, paying you ${moneyText(amount, currency)} to settle up.${link ? ` (${link})` : ""}`);
  }
}

/** A whole settle-up: who pays whom, with my UPI link on the lines where someone pays me. */
export async function copySettleUp(title: string, payments: { from: string; to: string; amount: number }[], people: Person[], currency: string): Promise<void> {
  if (!payments.length) return copyText(`${title}: all settled.`);
  const name = (id: string) => (id === "me" ? "me" : (people.find((p) => p.id === id)?.name ?? "Someone"));
  const upi = payments.some((p) => p.to === "me") ? await myUpiId() : null;
  const lines = payments.map((p) => {
    const line = `• ${p.from === "me" ? "I pay" : `${name(p.from)} pays`} ${name(p.to)} ${moneyText(p.amount, currency)}`;
    return p.to === "me" && upi ? `${line}: ${upiPay(upi, "Me", p.amount, currency, title)}` : line;
  });
  await copyText(`${title}, settling up:\n${lines.join("\n")}`);
}
