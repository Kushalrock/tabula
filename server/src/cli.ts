#!/usr/bin/env bun
// `tabula user add|reset-password|list|remove <email>`
// Prod: docker compose exec server tabula user add arjun@example.com

import { client, migrate } from "./db.ts";
import { EMAIL, createUser, findUser, listUsers, normaliseEmail, removeUser, resetPassword } from "./users.ts";

import { manageMcpKeys, mcpUsage } from "./mcp-keys.ts";

const USAGE = `Usage:
  tabula user add <email>             Create an account with a starting password
  tabula user reset-password <email>  New starting password; signs out everywhere
  tabula user list                    Accounts and when each was last seen
  tabula user remove <email>          Delete the account and all its data
${mcpUsage}`;

const fmt = (d: Date | null) => (d ? new Date(d).toISOString().replace("T", " ").slice(0, 16) : "never");

async function confirm(question: string): Promise<boolean> {
  process.stdout.write(`${question} [y/N] `);
  for await (const line of console) return /^y(es)?$/i.test(line.trim());
  return false;
}

async function main(argv: string[]): Promise<number> {
  const [group, cmd, rawEmail, ...rest] = argv;
  if (group === "mcp" && cmd && rawEmail) {
    await migrate();
    return manageMcpKeys(cmd, normaliseEmail(rawEmail), rest.join(" "));
  }
  if (group !== "user" || !cmd) {
    console.log(USAGE);
    return group ? 1 : 0;
  }
  await migrate();
  const name = rawEmail ? normaliseEmail(rawEmail) : "";
  switch (cmd) {
    case "add": {
      if (!EMAIL.test(name)) { console.error("Give a valid email."); return 1; }
      if (await findUser(name)) { console.error(`${name} already has an account.`); return 1; }
      const { password } = await createUser(name);
      console.log(`Created ${name}`);
      console.log(`Starting password: ${password}`);
      console.log("Send it to them directly. They choose their own at first sign-in.");
      return 0;
    }
    case "reset-password": {
      if (!name) { console.error("Give an email."); return 1; }
      const password = await resetPassword(name);
      if (!password) { console.error(`No account for ${name}.`); return 1; }
      console.log(`Reset ${name}; all sessions ended.`);
      console.log(`Starting password: ${password}`);
      return 0;
    }
    case "list": {
      const users = await listUsers();
      if (!users.length) { console.log("No accounts yet."); return 0; }
      const w = Math.max(5, ...users.map((u) => u.email.length));
      console.log(`${"EMAIL".padEnd(w)}  LAST SEEN         CREATED           STATUS`);
      for (const u of users) {
        console.log(`${u.email.padEnd(w)}  ${fmt(u.last_seen_at).padEnd(16)}  ${fmt(u.created_at).padEnd(16)}  ${u.must_change_password ? "must change password" : "active"}`);
      }
      return 0;
    }
    case "remove": {
      if (!name) { console.error("Give an email."); return 1; }
      if (!rest.includes("--yes") && !(await confirm(`Delete ${name} and all their data? This cannot be undone.`))) {
        console.log("Cancelled.");
        return 1;
      }
      const ok = await removeUser(name);
      console.log(ok ? `Removed ${name} and all their data.` : `No account for ${name}.`);
      return ok ? 0 : 1;
    }
    default:
      console.log(USAGE);
      return 1;
  }
}

const code = await main(process.argv.slice(2));
await client.close();
process.exit(code);
