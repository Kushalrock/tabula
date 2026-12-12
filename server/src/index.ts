import { existsSync } from "node:fs";
import { join } from "node:path";
import { createApp } from "./app.ts";
import { migrate } from "./db.ts";
import { daily, fillPendingRates, migrateSubscriptionsToLineup } from "./jobs.ts";

import { startMcp } from "./mcp.ts";

await migrate();
// Subscriptions are now part of Lineup.
await migrateSubscriptionsToLineup().catch((e) => console.error("lineup migration", e));

const webDist = process.env.WEB_DIST ?? join(import.meta.dir, "..", "..", "web", "dist");
const app = createApp({
  webDist: existsSync(webDist) ? webDist : undefined,
  corsOrigins: (process.env.CORS_ORIGINS ?? "").split(",").filter(Boolean),
});

// Scheduled jobs. One run at a time per job.
function every(minutes: number, name: string, job: () => Promise<void>) {
  let running = false;
  setInterval(async () => {
    if (running) return;
    running = true;
    try {
      await job();
    } catch (e) {
      console.error(`${name} failed`, e);
    } finally {
      running = false;
    }
  }, minutes * 60_000);
}

// Daily: rates, pending-rate entries, EMI instalments, subscriptions, backup. First run shortly after start.
if (process.env.TABULA_JOBS !== "off") {
  setTimeout(() => daily().catch((e) => console.error("daily", e)), 60_000);
  every(24 * 60, "daily", daily);
  every(60, "pending rates", async () => void (await fillPendingRates()));
}

startMcp();

const port = Number(process.env.PORT ?? 8788);
export default { port, fetch: app.fetch };
console.log(`Tabula server on :${port}`);
