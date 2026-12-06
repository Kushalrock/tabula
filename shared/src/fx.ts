// Exact currency conversion with decimal-string rates (BigInt, never floats).

import { decimalsOf } from "./money.ts";

/** "83.1234" → [831234n, 4]. */
function parseDecimal(rate: string): [bigint, number] {
  const m = /^(-?)(\d+)(?:\.(\d+))?$/.exec(rate.trim());
  if (!m) throw new Error(`Bad decimal ${rate}`);
  const frac = m[3] ?? "";
  const v = BigInt(m[2]! + frac) * (m[1] ? -1n : 1n);
  return [v, frac.length];
}

function roundDiv(n: bigint, d: bigint): bigint {
  const neg = n < 0n !== d < 0n;
  const a = n < 0n ? -n : n;
  const b = d < 0n ? -d : d;
  const q = (a + b / 2n) / b;
  return neg ? -q : q;
}

/** Converts minor units of `from` to minor units of `to`, where 1 `from` = `rate` `to`. */
export function convert(amount: number, from: string, to: string, rate: string): number {
  if (from === to) return amount;
  const [r, scale] = parseDecimal(rate);
  const shift = decimalsOf(to) - decimalsOf(from);
  let n = BigInt(amount) * r;
  let d = 10n ** BigInt(scale);
  if (shift > 0) n *= 10n ** BigInt(shift);
  else if (shift < 0) d *= 10n ** BigInt(-shift);
  return Number(roundDiv(n, d));
}

/** Rate as a decimal string with `places` digits: how many `to` per 1 `from`, from two amounts. */
export function rateFromAmounts(fromAmount: number, from: string, toAmount: number, to: string, places = 6): string {
  if (fromAmount === 0) return "0";
  // (toAmount / 10^dTo) / (fromAmount / 10^dFrom)
  const n = BigInt(toAmount) * 10n ** BigInt(decimalsOf(from) + places);
  const d = BigInt(fromAmount) * 10n ** BigInt(decimalsOf(to));
  const q = roundDiv(n, d);
  const s = (q < 0n ? -q : q).toString().padStart(places + 1, "0");
  const out = `${s.slice(0, -places)}.${s.slice(-places)}`.replace(/\.?0+$/, "");
  return (q < 0n ? "-" : "") + (out || "0");
}

/** Inverts a rate string. */
export function invertRate(rate: string, places = 8): string {
  const [r, scale] = parseDecimal(rate);
  if (r === 0n) return "0";
  const q = roundDiv(10n ** BigInt(scale + places), r);
  const s = q.toString().padStart(places + 1, "0");
  return `${s.slice(0, -places)}.${s.slice(-places)}`.replace(/\.?0+$/, "") || "0";
}
