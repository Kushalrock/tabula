import { SQL } from "bun";
import { drizzle } from "drizzle-orm/bun-sql";
import { migrate as drizzleMigrate } from "drizzle-orm/bun-sql/migrator";
import { join } from "node:path";
import * as tables from "./tables.ts";

export const DATABASE_URL = process.env.DATABASE_URL ?? "postgres://tabula:tabula@localhost:5433/tabula";

export const client = new SQL(DATABASE_URL);
export const db = drizzle({ client, schema: tables });
export type Db = typeof db;

export async function migrate(): Promise<void> {
  await drizzleMigrate(db, { migrationsFolder: join(import.meta.dir, "..", "drizzle") });
}
