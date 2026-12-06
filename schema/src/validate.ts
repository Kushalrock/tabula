import type { EntityDef, Field } from "./dsl.ts";
import { entities, type EntityName } from "./entities.ts";

const DATE = /^\d{4}-\d{2}-\d{2}$/;
const DECIMAL = /^-?\d+(\.\d+)?$/;
const CURRENCY = /^[A-Z]{3}$/;
export const HLC_PATTERN = /^\d{13}:\d{4}:[0-9A-Za-z]+$/;

function checkField(name: string, f: Field, v: unknown): string | null {
  if (v === null || v === undefined) return f.optional ? null : `${name} is required`;
  switch (f.kind) {
    case "text":
    case "ref":
      return typeof v === "string" && v.length <= 2000 ? null : `${name} must be text`;
    case "int":
    case "money":
      return Number.isSafeInteger(v) ? null : `${name} must be a whole number`;
    case "bool":
      return typeof v === "boolean" ? null : `${name} must be true or false`;
    case "enum":
      return typeof v === "string" && f.values!.includes(v) ? null : `${name} must be one of ${f.values!.join(", ")}`;
    case "date":
      return typeof v === "string" && DATE.test(v) ? null : `${name} must be YYYY-MM-DD`;
    case "decimal":
      return typeof v === "string" && DECIMAL.test(v) ? null : `${name} must be a decimal string`;
    case "currency":
      return typeof v === "string" && CURRENCY.test(v) ? null : `${name} must be a currency code`;
    case "tags":
      return Array.isArray(v) && v.every((x) => typeof x === "string") ? null : `${name} must be a list of text`;
  }
}

/** Returns an error message, or null when `rec` is a valid full record of `entity`. */
export function validateRecord(entity: string, rec: unknown): string | null {
  const def = (entities as Record<string, EntityDef>)[entity];
  if (!def) return `Unknown entity ${entity}`;
  if (!rec || typeof rec !== "object") return "Record must be an object";
  const r = rec as Record<string, unknown>;
  if (typeof r.id !== "string" || !r.id || r.id.length > 64) return "id is required";
  if (typeof r.updated_at !== "string" || !HLC_PATTERN.test(r.updated_at)) return "updated_at must be a clock value";
  if (typeof r.deleted !== "boolean") return "deleted must be true or false";
  for (const [name, f] of Object.entries(def.fields)) {
    const err = checkField(name, f, r[name]);
    if (err) return `${entity}.${err}`;
  }
  return null;
}

export function isEntityName(s: string): s is EntityName {
  return Object.hasOwn(entities, s);
}
