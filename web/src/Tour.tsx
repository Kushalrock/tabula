// "How Tabula works": a short first-run tour (a few cards, skippable), one per mode. Opens once after setup;
// re-open it from the rail or Settings. "Seen" is remembered in this browser only.

import { useEffect, useState, useSyncExternalStore } from "react";
import { useSettings } from "./store.ts";
import { Modal } from "./ui.tsx";

let open = false;
const subs = new Set<() => void>();
export function openTour() {
  open = true;
  subs.forEach((f) => f());
}
function closeTour() {
  open = false;
  subs.forEach((f) => f());
}
const useTourOpen = () => useSyncExternalStore((f) => (subs.add(f), () => subs.delete(f)), () => open);

const seenKey = (mode: string) => `tabula.tour.${mode}`;
const seen = (mode: string) => {
  try {
    return localStorage.getItem(seenKey(mode)) === "1";
  } catch {
    return true;
  }
};
const markSeen = (mode: string) => {
  try {
    localStorage.setItem(seenKey(mode), "1");
  } catch { /* private window */ }
};

const FULL: { title: string; body: string }[] = [
  { title: "Free to spend", body: "The big number on Home is what you can really spend till month end: what's in your accounts and still coming in, minus everything that already has a job. Tap it to see every line." },
  { title: "Where your money sits", body: "The bar under it splits what you'll have into jars: bank minimums, Lineup, must-pay EMIs and SIPs, planned spending, goals, and what's free. Tap it to see each account, and which one is short." },
  { title: "Lineup", body: "Everything that comes round again (Netflix, a Jio plan, skincare), what you owe (loans, EMIs) and what you invest. Forced costs are held back before they happen; choices only once you plan them for the month." },
  { title: "Add, and link it", body: "Type “450 lunch cash” in Quick add. When a payment is for something in Lineup, pick it under “Pays towards…”: the item moves on by itself (renewed, less left on the loan, more put in)." },
];
const SPLITS: { title: string; body: string }[] = [
  { title: "Add a split", body: "Write down what you paid and tick “Split with friends”. Equally, by amount, by shares or by %. Home shows who owes whom." },
  { title: "Trips", body: "Make a trip and turn trip mode on: everything you add goes into it, in any currency. At the end you get one receipt with who owes what." },
  { title: "Settle up", body: "On Friends, “Settle up” marks money paid back. Friends don't need Tabula; “Copy reminder” gives you a message with the amount and a UPI link to send." },
];

export function TourHost() {
  const settings = useSettings();
  const mode = settings?.mode === "splits" ? "splits" : "full";
  const isOpen = useTourOpen();
  const [step, setStep] = useState(0);
  useEffect(() => {
    if (settings?.onboarded && !seen(mode)) openTour();
  }, [settings?.onboarded, mode]);
  useEffect(() => {
    if (isOpen) setStep(0);
  }, [isOpen]);
  if (!isOpen) return null;
  const steps = mode === "splits" ? SPLITS : FULL;
  const s = steps[step]!;
  const done = () => {
    markSeen(mode);
    closeTour();
  };
  const last = step === steps.length - 1;
  return (
    <Modal title="How Tabula works" onClose={done}>
      <div className="label" style={{ marginBottom: 8 }}>{step + 1} of {steps.length}</div>
      <h3 className="serif" style={{ fontSize: 30, margin: "0 0 10px", fontWeight: 400 }}>{s.title}</h3>
      <p style={{ fontSize: 17, lineHeight: 1.5 }}>{s.body}</p>
      <div style={{ display: "flex", gap: 6, margin: "18px 0" }}>
        {steps.map((_, i) => <span key={i} style={{ width: 24, height: 4, borderRadius: 2, background: i <= step ? "var(--accent)" : "var(--surface2)" }} />)}
      </div>
      <div style={{ display: "flex", gap: 10 }}>
        {step > 0 && <button className="btn" onClick={() => setStep(step - 1)}>Back</button>}
        <button className="btn primary" onClick={() => (last ? done() : setStep(step + 1))}>{last ? "Got it" : "Next"}</button>
        {!last && <button className="btn" onClick={done}>Skip</button>}
      </div>
    </Modal>
  );
}
