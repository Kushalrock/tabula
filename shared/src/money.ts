// Money is integer minor units plus a currency code. Formatting happens only at the edge.
// Pinned by spec/cases/money.json; the Dart copy in app/lib/shared/money.dart must pass the same cases.

export type Grouping = "indian" | "international";

const ZERO_DECIMALS = new Set(["JPY", "KRW", "VND", "IDR", "CLP", "ISK", "HUF", "TWD"]);
const THREE_DECIMALS = new Set(["BHD", "KWD", "OMR", "JOD", "TND"]);

/** Currencies quick add recognises as words ("usd 40"). */
export const KNOWN_CURRENCIES = [
  "INR", "USD", "EUR", "GBP", "AED", "SGD", "THB", "JPY", "AUD", "CAD", "CHF", "LKR", "NPR", "MYR",
  "IDR", "VND", "HKD", "NZD", "SAR", "QAR", "OMR", "KWD", "BHD", "KRW", "CNY", "TRY", "ZAR", "EGP",
] as const;

const SYMBOLS: Record<string, string> = {
  INR: "₹", USD: "$", EUR: "€", GBP: "£", JPY: "¥", KRW: "₩", THB: "฿", VND: "₫", TRY: "₺",
};

export function decimalsOf(currency: string): number {
  if (ZERO_DECIMALS.has(currency)) return 0;
  if (THREE_DECIMALS.has(currency)) return 3;
  return 2;
}

/** "₹", "$", or the code followed by a space ("AED "). */
export function symbolOf(currency: string): string {
  return SYMBOLS[currency] ?? `${currency} `;
}

/** Groups a string of digits: indian "1250000" → "12,50,000"; international → "1,250,000". */
export function groupDigits(digits: string, grouping: Grouping): string {
  if (digits.length <= 3) return digits;
  const last3 = digits.slice(-3);
  const rest = digits.slice(0, -3);
  const size = grouping === "indian" ? 2 : 3;
  const parts: string[] = [];
  for (let end = rest.length; end > 0; end -= size) parts.unshift(rest.slice(Math.max(0, end - size), end));
  return `${parts.join(",")},${last3}`;
}

export interface FormatOptions {
  grouping?: Grouping;
  /** "auto" shows minor digits only when non-zero (default); "always"; "never" rounds half away from zero. */
  minor?: "auto" | "always" | "never";
  /** "+" for money in. "never" (default), "in" adds + to positive amounts. */
  sign?: "never" | "in";
  /** Leave the currency symbol off. */
  bare?: boolean;
}

export function formatMoney(amount: number, currency: string, opts: FormatOptions = {}): string {
  if (!Number.isSafeInteger(amount)) throw new Error(`Money must be an integer of minor units, got ${amount}`);
  const grouping = opts.grouping ?? "international";
  const mode = opts.minor ?? "auto";
  const d = decimalsOf(currency);
  const neg = amount < 0;
  let abs = Math.abs(amount);
  const unit = 10 ** d;
  if (mode === "never" && d > 0) abs = Math.round(abs / unit) * unit;
  const major = Math.floor(abs / unit);
  const minor = abs % unit;
  let text = groupDigits(String(major), grouping);
  if (d > 0 && (mode === "always" || (mode === "auto" && minor !== 0))) text += `.${String(minor).padStart(d, "0")}`;
  const sym = opts.bare ? "" : symbolOf(currency);
  const sign = neg ? "−" : opts.sign === "in" && amount > 0 ? "+" : "";
  return `${sign}${sym}${text}`;
}

/**
 * Parses what a person types as an amount into minor units. Accepts "5600", "5,600", "1240.5",
 * "1.5k" (thousand) and "2l" (lakh). Returns null when it is not an amount.
 */
export function parseAmount(text: string, currency: string): number | null {
  const m = /^(\d[\d,]*)(?:\.(\d+))?([kl])?$/i.exec(text.trim());
  if (!m) return null;
  const intPart = m[1]!.replace(/,/g, "");
  const frac = m[2] ?? "";
  const suffix = m[3]?.toLowerCase();
  const multiplierZeros = suffix === "k" ? 3 : suffix === "l" ? 5 : 0;
  const d = decimalsOf(currency);
  // Shift the decimal point right by (multiplierZeros + d) using strings, never floats.
  const shift = multiplierZeros + d;
  const fracPadded = (frac + "0".repeat(shift)).slice(0, shift);
  const dropped = frac.slice(shift);
  let value = Number(intPart + fracPadded);
  if (dropped && Number(dropped[0]) >= 5) value += 1;
  return Number.isSafeInteger(value) ? value : null;
}
