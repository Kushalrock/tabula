// Message text helpers.

/** Calendar day of an instant in the server's money time zone (TABULA_TZ, default Asia/Kolkata). */
export function dayOf(d: Date, tz = process.env.TABULA_TZ ?? "Asia/Kolkata"): string {
  return new Intl.DateTimeFormat("en-CA", { timeZone: tz, year: "numeric", month: "2-digit", day: "2-digit" }).format(d);
}
