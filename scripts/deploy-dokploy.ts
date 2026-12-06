// Deploys Tabula to Dokploy: project, Postgres, the server app (deploy/Dockerfile) with a /data volume and
// the HTTPS domain. (The old statement worker app is removed if an earlier deploy created it.)
// Uploads the committed code as a zip; Dokploy builds both. Secrets are generated once and kept in
// ~/.tabula-deploy/state.json (never in the repo, never printed). The Dokploy token is never stored.
//
//   DOKPLOY_URL=https://dokploy.example.com DOKPLOY_TOKEN=... TABULA_DOMAIN=tabula.example.com \
//     bun scripts/deploy-dokploy.ts
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { randomBytes } from "node:crypto";
import { homedir, tmpdir } from "node:os";
import { join } from "node:path";
import { execSync } from "node:child_process";

const need = (k: string) => process.env[k] ?? (console.error(`Set ${k}.`), process.exit(2));
const BASE = `${need("DOKPLOY_URL").replace(/\/+$/, "")}/api`;
const KEY = need("DOKPLOY_TOKEN");
const DOMAIN = need("TABULA_DOMAIN");
const dir = join(homedir(), ".tabula-deploy");
mkdirSync(dir, { recursive: true });
const STATE = join(dir, "state.json");

// Committed code only, without design files and the Flutter app.
const ZIP = join(tmpdir(), "tabula-deploy.zip");
execSync(`git archive --format=zip HEAD -o "${ZIP}" -- . ":!design" ":!app"`, { stdio: "inherit" });

type State = Record<string, string>;
const state: State = existsSync(STATE) ? JSON.parse(readFileSync(STATE, "utf8")) : {};
const save = () => writeFileSync(STATE, JSON.stringify(state, null, 2));
state.dbPassword ??= randomBytes(24).toString("base64url");
state.secretKey ??= randomBytes(32).toString("base64");
save();

async function call(path: string, body?: unknown, query?: Record<string, string>) {
  const url = `${BASE}/${path}${query ? `?${new URLSearchParams(query)}` : ""}`;
  const res = await fetch(url, {
    method: body === undefined ? "GET" : "POST",
    headers: { "x-api-key": KEY, ...(body !== undefined ? { "content-type": "application/json" } : {}) },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${path} ${res.status}: ${text.slice(0, 400)}`);
  return text ? JSON.parse(text) : null;
}

async function findInEnv(kind: "applications" | "postgres", name: string): Promise<any> {
  const p = await call("project.one", undefined, { projectId: state.projectId! });
  const env = p.environments.find((e: any) => e.environmentId === state.environmentId);
  return env?.[kind]?.find((x: any) => x.name === name);
}

// 1. Project and its default environment.
if (!state.projectId) {
  const r = await call("project.create", { name: "Tabula", description: "Tabula: private money ledger (self-hosted)" });
  state.projectId = r.project?.projectId ?? r.projectId;
  state.environmentId = r.environment?.environmentId ?? "";
  save();
}
if (!state.environmentId) {
  const envs = await call("environment.byProjectId", undefined, { projectId: state.projectId });
  state.environmentId = (envs.find((e: any) => e.isDefault) ?? envs[0]).environmentId;
  save();
}
console.log("project ready");

// 2. Postgres.
if (!state.postgresId) {
  const r = await call("postgres.create", {
    name: "tabula-db", appName: "tabula-db", databaseName: "tabula", databaseUser: "tabula",
    databasePassword: state.dbPassword, dockerImage: "postgres:17-alpine", environmentId: state.environmentId,
    description: "Tabula database",
  });
  state.postgresId = r?.postgresId ?? (await findInEnv("postgres", "tabula-db")).postgresId;
  save();
  await call("postgres.deploy", { postgresId: state.postgresId });
}
const pg = await call("postgres.one", undefined, { postgresId: state.postgresId });
state.dbHost = pg.appName;
save();
console.log("database ready");

// 3. The server application (public).
async function ensureApp(key: string, name: string, appName: string, description: string) {
  if (!state[key]) {
    const r = await call("application.create", { name, appName, environmentId: state.environmentId, description });
    state[key] = r?.applicationId ?? (await findInEnv("applications", name)).applicationId;
    save();
  }
  return state[key]!;
}
const serverId = await ensureApp("applicationId", "tabula", "tabula-app", "Tabula server and website");

// The statement/CAS worker is gone: delete its app (frees its memory) if an earlier deploy made one.
if (state.workerId) {
  await call("application.delete", { applicationId: state.workerId }).catch((e) => console.error("worker delete", e));
  delete state.workerId;
  delete state.workerHost;
  delete state.workerToken;
  save();
  console.log("old worker removed");
}

await call("application.saveBuildType", {
  applicationId: serverId, buildType: "dockerfile", dockerfile: "deploy/Dockerfile",
  dockerContextPath: ".", dockerBuildStage: "", herokuVersion: null, railpackVersion: null,
});
const env = [
  `DATABASE_URL=postgres://tabula:${state.dbPassword}@${state.dbHost}:5432/tabula`,
  "PORT=8788",
  `SECRET_KEY=${state.secretKey}`,
  "BACKUP_DIR=/data/backups",
  "FILES_DIR=/data/files",
  "TABULA_TZ=Asia/Kolkata",
].join("\n");
await call("application.saveEnvironment", { applicationId: serverId, env, buildArgs: "", buildSecrets: "", createEnvFile: false });
console.log("apps configured");

// 4. Data volume (backups, receipts) and domain, once.
if (!state.mounted) {
  await call("mounts.create", { type: "volume", volumeName: "tabula-data", mountPath: "/data", serviceType: "application", serviceId: serverId });
  state.mounted = "1";
  save();
}
if (!state.domainDone) {
  await call("domain.create", { host: DOMAIN, path: "/", port: 8788, https: true, certificateType: "letsencrypt", applicationId: serverId, domainType: "application" });
  state.domainDone = "1";
  save();
}
console.log("domain set");

// 5. Upload the code; Dokploy builds and starts it.
for (const [id, label] of [[serverId, "server"]] as const) {
  const form = new FormData();
  form.append("applicationId", id);
  form.append("zip", new Blob([readFileSync(ZIP)], { type: "application/zip" }), "tabula.zip");
  const up = await fetch(`${BASE}/application.dropDeployment`, { method: "POST", headers: { "x-api-key": KEY }, body: form });
  console.log(`upload ${label}`, up.status, (await up.text()).slice(0, 200));
}
