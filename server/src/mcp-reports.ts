import { addDays, comingUp, freeToSpend, monthEnd, monthReport, paidInMonth, totals } from "@tabula/shared";
import { loadAll, type AllRecords } from "./records.ts";
import { dayOf } from "./inbound/text.ts";
import { freeData, planData } from "./reports.ts";

export const reportNames = ["get_overview", "get_free_to_spend", "get_upcoming", "get_month_report", "get_attention"] as const;
export type ReportName = typeof reportNames[number];
export type ReportArgs = { days?: number; month?: string };

export function buildMcpReport(records: AllRecords, name: ReportName, args: ReportArgs, now = new Date()) {
  const today = dayOf(now);
  const month = today.slice(0, 7);
  const envelope = { schema_version: 1, source: "tabula", as_of: today, calculated_at: now.toISOString() };
  const plan = planData(records);
  if (!plan) return { ...envelope, status: "setup_required" };
  if (plan.settings.mode === "splits") return { ...envelope, status: "splits_only" };
  const meta = { ...envelope, status: "ok", currency: plan.settings.base_currency, amount_unit: "minor" };
  const data = freeData(records, plan.settings.base_currency);

  function monthly(selectedMonth: string) {
    const from = selectedMonth + "-01";
    const through = selectedMonth === month ? today : monthEnd(from);
    const report = monthReport({
      ...data,
      entries: data.entries.filter((entry) => entry.date <= through),
      ious: data.ious.filter((iou) => iou.date <= through),
    }, selectedMonth, today);
    return { from, through, ...report, tabula_path: "/insights" };
  }

  if (name === "get_month_report") {
    const report = monthly(args.month ?? month);
    const categories = [...totals(data, report.from, report.through).byCategory].map(([id, amount]) => ({
      category: records.category.find((category) => category.id === id)?.name ?? "Uncategorized",
      amount,
    })).sort((a, b) => b.amount - a.amount);
    return { ...meta, ...report, ledger_spending_by_category: categories };
  }

  const free = freeToSpend(data, today);
  const headline = { free_to_spend: free.free, free_per_day: free.perDay, days_left: free.daysLeft, through: free.monthEnd, tabula_path: "/" };
  const sum = (lines: { amount: number }[]) => lines.reduce((total, line) => total + line.amount, 0);
  if (name === "get_free_to_spend") {
    const friendDues = sum(free.must.filter((line) => line.kind === "friend"));
    return { ...meta, ...headline, breakdown: {
      account_balances: free.inAccounts,
      expected_income: free.comingTotal,
      minimum_balances: free.minimums,
      lineup: free.lineupTotal,
      must_pay: free.mustTotal - friendDues,
      owed_to_friends: friendDues,
      planned: free.plannedTotal,
      goals: free.goalsTotal,
    }, excluded_income: { late: sum(free.late), uncertain: sum(free.maybe) } };
  }

  const overdue = [
    ...free.late.map((line) => ({ kind: "late_income", date: line.date, amount: line.amount, direction: "in", tabula_path: "/coming" })),
    ...[...free.planned, ...free.must].filter((line) => line.date && line.date < today)
      .map((line) => ({ kind: line.kind, date: line.date, amount: line.amount, direction: "out", tabula_path: "/coming" })),
  ];
  const warningKinds = { short: "account_short", below_min: "account_below_minimum", negative: "negative_free_to_spend", late: "late_income" };
  const attention = [
    ...records.detection.filter((item) => item.status === "pending").map((item) => ({
      kind: "unconfirmed_payment", date: item.date, tabula_path: "/confirm",
    })),
    ...overdue.map((item) => ({ ...item, kind: item.direction === "in" ? "late_income" : "overdue_commitment" })),
    ...free.warnings.filter((warning) => warning.kind !== "late").map((warning) => ({
      kind: warningKinds[warning.kind], date: warning.date, amount: warning.amount,
      tabula_path: warning.kind === "negative" ? "/" : "/accounts",
    })),
  ];
  const counts: Record<string, number> = {
    unconfirmed_payment: 0, late_income: 0, overdue_commitment: 0,
    account_short: 0, account_below_minimum: 0, negative_free_to_spend: 0,
  };
  for (const item of attention) counts[item.kind] = (counts[item.kind] ?? 0) + 1;
  if (name === "get_attention") return { ...meta, total: attention.length, counts, items: attention };

  const days = args.days ?? 7;
  const plannedById = new Map(data.planned.map((item) => [item.id, item]));
  const items = comingUp(plan, today, days).items
    .filter((item) => {
      if (item.kind !== "planned" || !item.ref) return true;
      if (plannedById.get(item.ref)?.repeat === "none") {
        return !data.entries.some((entry) => entry.for_kind === "planned" && entry.for_id === item.ref);
      }
      return paidInMonth(data.entries, "planned", item.ref, item.date.slice(0, 7)) <= 0;
    })
    .map((item) => ({
      date: item.date, kind: item.kind, amount: Math.abs(item.amount),
      direction: item.amount < 0 ? "out" : "in",
      status: item.meta.startsWith("Likely") || (item.amount > 0 && item.kind === "planned" &&
        item.ref && plannedById.get(item.ref)?.sure === false) ? "estimated" : item.amount > 0 ? "expected" : "scheduled",
      tabula_path: item.kind === "lineup" ? "/lineup" : "/coming",
    }));

  function summarize(items: { amount: number; direction: string }[]) {
    const incoming = items.filter((item) => item.direction === "in");
    const outgoing = items.filter((item) => item.direction === "out");
    return { incoming_count: incoming.length, incoming_amount: sum(incoming), outgoing_count: outgoing.length, outgoing_amount: sum(outgoing) };
  }
  const upcoming = { from: addDays(today, 1), through: addDays(today, days), ...summarize(items), overdue: summarize(overdue), tabula_path: "/coming" };
  if (name === "get_upcoming") return { ...meta, ...upcoming, items, overdue_items: overdue };
  return { ...meta, ...headline, upcoming, month: monthly(month), attention: { total: attention.length, counts } };
}

export async function mcpReport(userId: string, name: ReportName, args: ReportArgs) {
  return buildMcpReport(await loadAll(userId), name, args);
}
