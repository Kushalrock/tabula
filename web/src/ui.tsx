// Small shared pieces for the desk pages.

import { useEffect, useRef, useState, useSyncExternalStore, type ReactNode } from "react";
import type { Entry } from "@tabula/schema";

export function Field({ label, children, wide }: { label: string; children: ReactNode; wide?: boolean }) {
  return (
    <label className="field" style={wide ? { flexBasis: "100%" } : undefined}>
      <span className="label">{label}</span>
      {children}
    </label>
  );
}

export function Modal({ title, onClose, children }: { title: string; onClose: () => void; children: ReactNode }) {
  return (
    <div className="modal-back" role="dialog" aria-modal="true" aria-label={title} onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
      <div className="modal">
        <div style={{ display: "flex", alignItems: "baseline", justifyContent: "space-between", gap: 12 }}>
          <h2 className="serif" style={{ fontSize: 30, margin: "0 0 14px" }}>{title}</h2>
          <button className="btn small" onClick={onClose} aria-label="Close">Close</button>
        </div>
        {children}
      </div>
    </div>
  );
}

export function Section({ title, action, children }: { title: string; action?: ReactNode; children: ReactNode }) {
  return (
    <section className="section">
      <div className="section-head">
        <h2 className="serif" style={{ fontSize: 28, margin: 0 }}>{title}</h2>
        {action}
      </div>
      <div className="rows">{children}</div>
    </section>
  );
}

/** Bars above and below a line: money in rises, money out hangs (two-sided ribbon / profit by month). */
export function TwoSidedBars({ data, money, height = 160 }: { data: { label: string; in: number; out: number; mark?: boolean }[]; money: (v: number) => string; height?: number }) {
  const max = Math.max(1, ...data.flatMap((d) => [d.in, d.out]));
  const half = height / 2 - 12;
  const w = 100 / Math.max(1, data.length);
  return (
    <svg viewBox={`0 0 100 ${height}`} preserveAspectRatio="none" style={{ width: "100%", height }} role="img"
      aria-label={data.map((d) => `${d.label}: in ${money(d.in)}, out ${money(d.out)}`).join("; ")}>
      <line x1="0" x2="100" y1={height / 2} y2={height / 2} stroke="var(--ink)" strokeWidth="0.4" />
      {data.map((d, i) => {
        const hi = (d.in / max) * half;
        const ho = (d.out / max) * half;
        const x = i * w + w * 0.2;
        return (
          <g key={d.label}>
            <rect x={x} width={w * 0.6} y={height / 2 - hi} height={hi} fill="var(--accent)" opacity={d.mark ? 0.5 : 1} />
            <rect x={x} width={w * 0.6} y={height / 2} height={ho} fill="var(--ink)" opacity={d.mark ? 0.3 : 0.55} />
          </g>
        );
      })}
    </svg>
  );
}

/** Simple line for a projected balance. */
export function Line({ points, height = 120 }: { points: { x: number; y: number }[]; height?: number }) {
  if (points.length < 2) return null;
  const xs = points.map((p) => p.x);
  const ys = points.map((p) => p.y);
  const [x0, x1] = [Math.min(...xs), Math.max(...xs)];
  const [y0, y1] = [Math.min(0, ...ys), Math.max(...ys)];
  const sx = (x: number) => ((x - x0) / Math.max(1, x1 - x0)) * 100;
  const sy = (y: number) => height - 8 - ((y - y0) / Math.max(1, y1 - y0)) * (height - 16);
  const d = points.map((p, i) => `${i ? "L" : "M"}${sx(p.x).toFixed(2)},${sy(p.y).toFixed(2)}`).join(" ");
  return (
    <svg viewBox={`0 0 100 ${height}`} preserveAspectRatio="none" style={{ width: "100%", height }} aria-hidden="true">
      <path d={d} fill="none" stroke="var(--accent)" strokeWidth="0.8" vectorEffect="non-scaling-stroke" />
    </svg>
  );
}

// A tiny global for "which entry is open in the editor". A new entry can come prefilled
// (a transfer to cover a short account, income that arrived).
export interface OpenEntry {
  id: string;
  prefill?: Partial<Entry>;
  /** Open with "Split with friends" ticked. */
  split?: boolean;
  seq: number;
}
let editing: OpenEntry | null = null;
let seq = 0;
const subs = new Set<() => void>();
export function openEntry(id: string | null, prefill?: Partial<Entry>, split?: boolean) {
  editing = id ? { id, prefill, split, seq: ++seq } : null;
  subs.forEach((f) => f());
}
export function useOpenEntry(): OpenEntry | null {
  return useSyncExternalStore((f) => (subs.add(f), () => subs.delete(f)), () => editing);
}


export const reduceMotion = () => {
  try {
    return window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  } catch {
    return false;
  }
};

/** A number that glides to its new value (~400 ms) when it changes; jumps straight there with reduced motion. */
export function useAnimatedNumber(value: number): number {
  const [shown, setShown] = useState(value);
  const from = useRef(value);
  useEffect(() => {
    const start = from.current;
    if (start === value || reduceMotion()) {
      from.current = value;
      setShown(value);
      return;
    }
    const t0 = performance.now();
    let raf = 0;
    const tick = (t: number) => {
      const k = Math.min(1, (t - t0) / 400);
      const eased = 1 - (1 - k) ** 3;
      const v = Math.round(start + (value - start) * eased);
      from.current = v;
      setShown(v);
      if (k < 1) raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [value]);
  return shown;
}
