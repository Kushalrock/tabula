# Operations: running your own Tabula server

This page is for whoever runs the server. For a friendly first-time walkthrough (server or phone-only),
start with [SETUP.md](SETUP.md).

Placeholders used below:

| Placeholder | Meaning |
| --- | --- |
| `tabula.example.com` | The public HTTPS address of your Tabula server |
| `https://dokploy.example.com` | Your Dokploy dashboard, if you deploy with Dokploy |

One server process serves both the API (`/api/...`) and the website. It needs PostgreSQL and one writable
directory (`/data`) for backups and uploaded receipts. HTTPS comes from a reverse proxy in front of it
(Traefik via Dokploy, Caddy, nginx...). Release builds of the Android app only talk to `https://` servers.

## Option 1: Docker Compose

```sh
git clone https://github.com/Kushalrock/tabula.git
cd tabula/deploy
cp .env.example .env
```

Fill in `.env`:

| Variable | What |
| --- | --- |
| `TABULA_DB_PASSWORD` | Any long random string; used by the bundled Postgres. |
| `SECRET_KEY` | 32 random bytes, base64. Encrypts each user's assistant (OpenRouter) key at rest. Generate with `bun -e "console.log(Buffer.from(crypto.getRandomValues(new Uint8Array(32))).toString('base64'))"` or `openssl rand -base64 32`. **Never change it** after keys are saved; if it is lost, everyone re-enters their assistant key. |
| `TABULA_TZ` | Time zone for day boundaries of detected payments and daily jobs, e.g. `Asia/Kolkata`. |

Then:

```sh
docker compose up -d --build
docker compose exec server tabula user add you@example.com
```

The server listens on port 8788 inside the Compose network (`expose`, not published). Point your reverse
proxy at `server:8788`, or publish it on the host by uncommenting the `ports` block of the `server` service
(`127.0.0.1:8788`) and proxying `localhost:8788`. A minimal Caddy site:

```
tabula.example.com {
  reverse_proxy localhost:8788
}
```

Check it: `curl https://tabula.example.com/api/health` returns `{"ok":true}`.

Environment variables the server also understands (all optional): `PORT` (default 8788), `BACKUP_DIR`,
`FILES_DIR`, `WEB_DIST`, `CORS_ORIGINS` (comma-separated extra origins), `RATES_URL` (exchange rates,
default Frankfurter), `ASSISTANT_DEFAULT_MODEL`, `TABULA_JOBS=off` (disable the scheduled jobs).

## Option 2: Dokploy

`scripts/deploy-dokploy.ts` creates (once) a Dokploy project "Tabula" with a Postgres service `tabula-db`,
an application `tabula` built from `deploy/Dockerfile`, a `tabula-data` volume on `/data`, and an HTTPS
domain with a Let's Encrypt certificate. It uploads the **committed** code (`git archive HEAD`, without
`app/`), so commit first. Later runs redeploy the same app.

```sh
DOKPLOY_URL=https://dokploy.example.com \
DOKPLOY_TOKEN=<your Dokploy API token> \
TABULA_DOMAIN=tabula.example.com \
bun scripts/deploy-dokploy.ts
```

Point the domain's DNS at the Dokploy server before the first run. Dokploy builds the image (about a minute)
and restarts. Check `https://tabula.example.com/api/health`.

Secrets the script keeps:

| Where | What |
| --- | --- |
| `~/.tabula-deploy/state.json` (on the machine you deploy from) | Dokploy ids, the database password and `SECRET_KEY`. Back this file up; never commit it. |
| Dokploy API token | Not stored. Pass it each time you deploy. |

## Accounts

There is no sign-up page. Make accounts from the server's command line:

```sh
tabula user add friend@example.com        # prints a starting password; they choose their own at first sign-in
tabula user reset-password friend@example.com
tabula user list
tabula user remove friend@example.com     # deletes the account and all its data (asks first)
```

How to get to that command:

- Docker Compose: `docker compose exec server tabula user list`
- Dokploy: open the `tabula` application, then Terminal, and run `tabula user list`. Or over SSH on the
  Dokploy host: `docker exec $(docker ps --format '{{.Names}}' | grep ^tabula-app) tabula user list`
- Development: `bun run --cwd server cli user list`

Send the starting password to the person directly. Friends who have accounts on the same server see shared
bills mirrored into their own books (only the IOUs; never anything else).

## Sync links and the Android app

Your server also serves the read-only page for shared bills at `https://tabula.example.com/s`. Signed-in
phones put their server's address in the links they share. For phone-only users, the link host is set when
the APK is built, and users can change it in Settings › Link address:

```sh
cd app
flutter build apk --release   --dart-define=TABULA_SYNC_HOST=https://tabula.example.com   -PsyncHost=tabula.example.com     # or env TABULA_SYNC_HOST; lets Android open https://<host>/s links in the app
```

Without these flags links fall back to `tabula://s#…`, which open only where Tabula is installed. A link
opens straight in the app only when its host matches the one the APK was built with; otherwise it opens the
web page, which shows the bill with a UPI pay button, an **Open in Tabula** button (`tabula://`), and
**Add to my Tabula** for people signed in on that server.

## Updating

- Docker Compose: `git pull && docker compose up -d --build` in `deploy/`.
- Dokploy: commit (or pull), then run the deploy script again.

Migrations run automatically when the server starts.

## Data and backups

- The server writes a nightly JSON backup of everything to `/data/backups` (the last 14 are kept). Copy that
  directory somewhere else regularly; it lives on the same disk as the database.
- Receipts and uploads are in `/data/files`.
- For a full database backup use `pg_dump`, e.g.
  `docker compose exec db pg_dump -U tabula tabula | gzip > tabula-$(date +%F).sql.gz`.
- Each person can export everything themselves from Settings › Your data (JSON, or CSV for an accountant),
  and the phone app can make encrypted backup files in both modes.
- Passwords are stored as argon2id hashes and session tokens as SHA-256 hashes. `tabula user reset-password`
  signs the person out everywhere.
