// Postgres tables. Users and sessions are server-only; every synced entity gets a table derived from
// schema/src/entities.ts, keyed by (user_id, id), with a global change sequence for pull cursors.

import { entities, type EntityDef, type EntityName, type Field } from "@tabula/schema";
import {
  bigint, boolean, index, integer, pgSequence, pgTable, primaryKey, text, timestamp, uniqueIndex,
  type PgColumnBuilderBase,
} from "drizzle-orm/pg-core";
import { sql } from "drizzle-orm";

export const changeSeq = pgSequence("change_seq");

export const users = pgTable("users", {
  id: text("id").primaryKey(),
  email: text("email").notNull().unique(),
  password_hash: text("password_hash").notNull(),
  must_change_password: boolean("must_change_password").notNull().default(true),
  created_at: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
  last_seen_at: timestamp("last_seen_at", { withTimezone: true }),
});

export const sessions = pgTable("sessions", {
  id: text("id").primaryKey(),
  user_id: text("user_id").notNull().references(() => users.id, { onDelete: "cascade" }),
  token_hash: text("token_hash").notNull().unique(),
  device_name: text("device_name").notNull(),
  platform: text("platform").notNull(),
  created_at: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
  last_used_at: timestamp("last_used_at", { withTimezone: true }).notNull().defaultNow(),
});

export const mcpKeys = pgTable("mcp_keys", {
  id: text("id").primaryKey(),
  user_id: text("user_id").notNull().references(() => users.id, { onDelete: "cascade" }),
  label: text("label").notNull(),
  token_hash: text("token_hash").notNull().unique(),
  created_at: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
  last_used_at: timestamp("last_used_at", { withTimezone: true }),
});

/** Raw SMS, notifications and emails, kept so a fixed rule can re-read old messages. */
export const rawMessages = pgTable(
  "raw_messages",
  {
    id: text("id").primaryKey(),
    user_id: text("user_id").notNull().references(() => users.id, { onDelete: "cascade" }),
    /** sms | notification | email */
    source: text("source").notNull(),
    /** Inbox or app it came from. */
    source_account: text("source_account").notNull(),
    /** SMS hash, notification key…; unique per user, source and inbox. */
    external_id: text("external_id").notNull(),
    sender: text("sender").notNull(),
    subject: text("subject").notNull().default(""),
    body: text("body").notNull(),
    received_at: timestamp("received_at", { withTimezone: true }).notNull(),
    /** new | detected | ignored */
    status: text("status").notNull().default("new"),
    rule_id: text("rule_id"),
    created_at: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
  },
  (t) => [uniqueIndex("raw_messages_external").on(t.user_id, t.source, t.source_account, t.external_id)],
);

function column(name: string, f: Field): PgColumnBuilderBase {
  const c = (() => {
    switch (f.kind) {
      case "text":
      case "ref":
      case "enum":
      case "decimal":
      case "currency":
        return text(name);
      case "int":
        return integer(name);
      case "money":
        return bigint(name, { mode: "number" });
      case "bool":
        return boolean(name);
      case "date":
        // YYYY-MM-DD as text: sorts and compares correctly, and drivers never turn it into a timestamp.
        return text(name);
      case "tags":
        return text(name).array();
    }
  })();
  return f.optional ? c : c.notNull();
}

function entityTable(name: string, def: EntityDef) {
  const cols: Record<string, PgColumnBuilderBase> = {
    user_id: text("user_id").notNull().references(() => users.id, { onDelete: "cascade" }),
    id: text("id").notNull(),
    updated_at: text("updated_at").notNull(),
    deleted: boolean("deleted").notNull().default(false),
    seq: bigint("seq", { mode: "number" }).notNull().default(sql`nextval('change_seq')`),
  };
  for (const [field, f] of Object.entries(def.fields)) cols[field] = column(field, f);
  return pgTable(name, cols, (t) => [
    primaryKey({ columns: [t.user_id!, t.id!] }),
    index(`${name}_user_seq`).on(t.user_id!, t.seq!),
  ]);
}

// drizzle-kit finds tables only through top-level exports, so each is listed.
export const account = entityTable("account", entities.account);
export const category = entityTable("category", entities.category);
export const entry = entityTable("entry", entities.entry);
export const share = entityTable("share", entities.share);
export const person = entityTable("person", entities.person);
export const group = entityTable("group", entities.group);
export const iou = entityTable("iou", entities.iou);
export const event = entityTable("event", entities.event);
export const planned = entityTable("planned", entities.planned);
export const source = entityTable("source", entities.source);
export const goal = entityTable("goal", entities.goal);
export const subscription = entityTable("subscription", entities.subscription);
export const lineup_item = entityTable("lineup_item", entities.lineup_item);
export const owed = entityTable("owed", entities.owed);
export const investment = entityTable("investment", entities.investment);
export const month_plan = entityTable("month_plan", entities.month_plan);
export const merchant_rule = entityTable("merchant_rule", entities.merchant_rule);
export const saved_view = entityTable("saved_view", entities.saved_view);
export const detection = entityTable("detection", entities.detection);
export const settings = entityTable("settings", entities.settings);

export const entityTables = {
  account, category, entry, share, person, group, iou, event, planned, source, goal,
  subscription, lineup_item, owed, investment, month_plan, merchant_rule, saved_view, detection, settings,
} satisfies Record<EntityName, unknown>;

/** Server-only secrets per user (assistant key), encrypted with SECRET_KEY. */
export const userSecrets = pgTable(
  "user_secrets",
  {
    user_id: text("user_id").notNull().references(() => users.id, { onDelete: "cascade" }),
    name: text("name").notNull(),
    value: text("value").notNull(),
    updated_at: timestamp("updated_at", { withTimezone: true }).notNull().defaultNow(),
  },
  (t) => [primaryKey({ columns: [t.user_id, t.name] })],
);

/** Daily exchange rates: 1 `base` = `rate` `quote`. */
export const fxRates = pgTable(
  "fx_rates",
  {
    date: text("date").notNull(),
    base: text("base").notNull(),
    quote: text("quote").notNull(),
    rate: text("rate").notNull(),
  },
  (t) => [primaryKey({ columns: [t.date, t.base, t.quote] })],
);

/** Uploaded files (receipts, statements). Bytes live in FILES_DIR/<id>. */
export const files = pgTable("files", {
  id: text("id").primaryKey(),
  user_id: text("user_id").notNull().references(() => users.id, { onDelete: "cascade" }),
  name: text("name").notNull(),
  mime: text("mime").notNull(),
  size: integer("size").notNull(),
  created_at: timestamp("created_at", { withTimezone: true }).notNull().defaultNow(),
});

