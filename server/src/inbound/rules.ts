// Bank and wallet message formats live as data in rules/*.json. A message is matched against the
// rules for its sender first, then the generic fallback. Fixing a rule and re-running fixes old messages.

import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { parseAmount } from "@tabula/shared";

export interface RuleFile {
  id: string;
  name: string;
  email_senders: string[];
  sms_senders: string[];
  /** Android package names of the bank's apps, for alerts that arrive as notifications. */
  app_packages?: string[];
  ignore: string[];
  patterns: { direction: "expense" | "income"; regex: string }[];
  samples: { text: string; expect: Partial<Parsed> & { rule?: string } | null }[];
}

export interface Parsed {
  rule: string;
  direction: "expense" | "income";
  amount: number;
  currency: string;
  last4: string | null;
  merchant: string | null;
}

interface CompiledRule {
  file: RuleFile;
  ignore: RegExp[];
  patterns: { direction: "expense" | "income"; re: RegExp }[];
}

export const RULES_DIR = process.env.RULES_DIR ?? join(import.meta.dir, "..", "..", "..", "rules");

function compile(file: RuleFile): CompiledRule {
  return {
    file,
    ignore: file.ignore.map((r) => new RegExp(r, "i")),
    patterns: file.patterns.map((p) => ({ direction: p.direction, re: new RegExp(p.regex, "i") })),
  };
}

export function loadRules(dir = RULES_DIR): RuleFile[] {
  return readdirSync(dir)
    .filter((f) => f.endsWith(".json"))
    .sort()
    .map((f) => JSON.parse(readFileSync(join(dir, f), "utf8")) as RuleFile);
}

let cache: { rules: CompiledRule[]; generic: CompiledRule } | null = null;
function compiled() {
  if (!cache) {
    const files = loadRules();
    const generic = files.find((f) => f.id === "generic");
    if (!generic) throw new Error(`rules/generic.json is missing in ${RULES_DIR}`);
    cache = { rules: files.filter((f) => f.id !== "generic").map(compile), generic: compile(generic) };
  }
  return cache;
}

function senderMatches(rule: RuleFile, source: "email" | "sms" | "notification", sender: string): boolean {
  const s = sender.toLowerCase();
  if (source === "email") return rule.email_senders.some((e) => s.includes(e.toLowerCase()));
  if (source === "notification" && (rule.app_packages ?? []).some((p) => s === p.toLowerCase())) return true;
  return rule.sms_senders.some((id) => s.toUpperCase().includes(id));
}

const LAST4 = /(?:a\/c|acct|account|card)[^\d\n]{0,24}?(?:ending(?: with)?\s*|no\.?\s*)?[x*•]*\s*(\d{4})\b/i;
const CURRENCY = /\b(USD|EUR|GBP|AED|SGD|THB)\s*\d/i;

/** "SWIGGY LIMITED" → "Swiggy"; trims company suffixes and shouting. */
export function cleanMerchant(raw: string | undefined | null): string | null {
  if (!raw) return null;
  let m = raw.replace(/\s+/g, " ").trim().replace(/[.,;:]+$/, "");
  m = m
    .replace(/\b(?:private|pvt|limited|ltd|llp|india|technologies)\b\.?/gi, "")
    .replace(/\s+/g, " ")
    .replace(/^[\s.,;:-]+|[\s.,;:-]+$/g, "");
  if (!m) return null;
  if (m === m.toUpperCase()) m = m.toLowerCase().replace(/\b\w/g, (c) => c.toUpperCase());
  return m.slice(0, 60);
}

function tryRule(rule: CompiledRule, text: string): Parsed | null | "ignore" {
  if (rule.ignore.some((r) => r.test(text))) return "ignore";
  for (const p of rule.patterns) {
    const m = p.re.exec(text);
    if (!m?.groups?.amount) continue;
    const currency = m.groups.currency?.toUpperCase() ?? CURRENCY.exec(text)?.[1]?.toUpperCase() ?? "INR";
    const amount = parseAmount(m.groups.amount, currency);
    if (amount === null || amount === 0) continue;
    return {
      rule: rule.file.id,
      direction: p.direction,
      amount,
      currency,
      last4: m.groups.last4 ?? LAST4.exec(text)?.[1] ?? null,
      merchant: cleanMerchant(m.groups.merchant),
    };
  }
  return null;
}

/** Reads one message. Null when it is not a payment (OTP, statement notice, promotion…). */
export function parseMessage(source: "email" | "sms" | "notification", sender: string, text: string): Parsed | null {
  const { rules, generic } = compiled();
  const flat = text.replace(/\s+/g, " ");
  const g = tryRule(generic, flat);
  if (g === "ignore") return null;
  for (const r of rules) {
    if (!senderMatches(r.file, source, sender)) continue;
    const p = tryRule(r, flat);
    if (p === "ignore") return null;
    if (p) return p;
  }
  return g;
}

/** Test hook: drop the compiled cache after rules change on disk. */
export function reloadRules(): void {
  cache = null;
}
