import { useMemo } from "react";
import type { FreeData, PlanData } from "@tabula/shared";
import { useAll, useSettings } from "./store.ts";

/** Everything the shared planning maths needs, from the website's copy of the records. Subscriptions became Lineup items. */
export function usePlanData(): PlanData | null {
  const settings = useSettings();
  const accounts = useAll("account");
  const entries = useAll("entry");
  const shares = useAll("share");
  const planned = useAll("planned");
  const sources = useAll("source");
  const owed = useAll("owed");
  const investments = useAll("investment");
  const ious = useAll("iou");
  const categories = useAll("category");
  const lineup = useAll("lineup_item");
  return useMemo(
    () => (settings ? { settings, accounts, entries, shares, planned, sources, subscriptions: [], owed, investments, ious, categories, lineup } : null),
    [settings, accounts, entries, shares, planned, sources, owed, investments, ious, categories, lineup],
  );
}

/** What Free to spend and the month report need (shared/src/free.ts), from the same records. */
export function useFreeData(): FreeData | null {
  const settings = useSettings();
  const accounts = useAll("account");
  const entries = useAll("entry");
  const shares = useAll("share");
  const ious = useAll("iou");
  const sources = useAll("source");
  const planned = useAll("planned");
  const lineup = useAll("lineup_item");
  const owed = useAll("owed");
  const investments = useAll("investment");
  const plans = useAll("month_plan");
  const goals = useAll("goal");
  const people = useAll("person");
  return useMemo(
    () => (settings ? { baseCurrency: settings.base_currency, accounts, entries, shares, ious, sources, planned, lineup, owed, investments, plans, goals, people } : null),
    [settings, accounts, entries, shares, ious, sources, planned, lineup, owed, investments, plans, goals, people],
  );
}

export const nameOf = <T extends { id: string; name: string }>(list: T[], id: string | null | undefined, fallback = "") =>
  list.find((x) => x.id === id)?.name ?? fallback;
