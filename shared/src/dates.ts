// Calendar dates as YYYY-MM-DD strings. No time zones: an entry happens on a day.

export const MONTHS = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"];

export function ymd(y: number, m: number, d: number): string {
  return `${String(y).padStart(4, "0")}-${String(m).padStart(2, "0")}-${String(d).padStart(2, "0")}`;
}

export function addDays(date: string, days: number): string {
  const [y, m, d] = date.split("-").map(Number) as [number, number, number];
  const t = new Date(Date.UTC(y, m - 1, d + days));
  return ymd(t.getUTCFullYear(), t.getUTCMonth() + 1, t.getUTCDate());
}

export function daysInMonth(y: number, m: number): number {
  return new Date(Date.UTC(y, m, 0)).getUTCDate();
}

/** Month index 1–12 from "dec", "december", "Dec". */
const FULL_MONTHS = "january february march april may june july august september october november december".split(" ");

export function monthFromWord(word: string): number | null {
  const w = word.toLowerCase();
  if (w.length < 3) return null;
  const i = FULL_MONTHS.findIndex((m) => m.startsWith(w) || (w === "sept" && m === "september"));
  return i === -1 ? null : i + 1;
}

/** Today in the device's local zone. */
export function localToday(now: Date = new Date()): string {
  return ymd(now.getFullYear(), now.getMonth() + 1, now.getDate());
}

/** Start date of the financial year containing `date` (fyStartMonth 1–12). */
export function fyStart(date: string, fyStartMonth: number): string {
  const [y, m] = date.split("-").map(Number) as [number, number];
  return ymd(m >= fyStartMonth ? y : y - 1, fyStartMonth, 1);
}

/** Same day N months later, clamped to the month's last day (31 Jan + 1 → 28/29 Feb). */
export function addMonths(date: string, n: number): string {
  const [y, m, d] = date.split("-").map(Number) as [number, number, number];
  const idx = y * 12 + (m - 1) + n;
  const ny = Math.floor(idx / 12);
  const nm = (idx % 12) + 1;
  return ymd(ny, nm, Math.min(d, daysInMonth(ny, nm)));
}

/** Whole calendar months from a to b (by year and month only). */
export function monthsBetween(a: string, b: string): number {
  const [ay, am] = a.split("-").map(Number) as [number, number];
  const [by, bm] = b.split("-").map(Number) as [number, number];
  return (by - ay) * 12 + (bm - am);
}

export function daysBetween(a: string, b: string): number {
  return Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86_400_000);
}

/** The given day-of-month in the month of `date`, clamped. */
export function dayInMonth(date: string, day: number): string {
  const [y, m] = date.split("-").map(Number) as [number, number];
  return ymd(y, m, Math.min(day, daysInMonth(y, m)));
}

export function monthStart(date: string): string {
  return `${date.slice(0, 7)}-01`;
}

export function monthEnd(date: string): string {
  const [y, m] = date.split("-").map(Number) as [number, number];
  return ymd(y, m, daysInMonth(y, m));
}
