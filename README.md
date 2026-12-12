<p align="center"><img src="web/public/icon.svg" width="72" alt=""></p>

<h1 align="center">Tabula</h1>

<p align="center"><b>A private money ledger that tells you what's really free to spend.</b><br>
Self-hosted, or just on your phone. Android app + website + one small server.</p>

<p align="center"><img src="docs/screenshots/home-desktop.png" width="820" alt="Tabula home: free to spend till month end, this month so far, and where your money sits"></p>

## Why Tabula

- **Private.** Your money data lives on your own server, or only on your phone. No ads, no analytics, no
  third-party sync. Bank messages are read on your server or on the phone, never by anyone else.
- **Free to spend, not net worth.** Most money apps lead with a big net-worth number. Tabula answers the
  question you actually have: *how much can I spend till month end?* Every rupee gets a job (bank minimums,
  the next Netflix charge, the EMI, the SIP, a goal), and what's left is free.
- **Quick, never a chore.** `450 lunch cash` is a complete entry. Payments are read from bank SMS and
  notifications and wait in *To confirm*. Reviews are short checklists that end.
- **Yours to run.** One Docker Compose file, or no server at all. GPL-3.0.

## Feature tour

| | |
| --- | --- |
| **Free to spend and jars** | The headline number, "about ₹X a day", and one bar showing where your money sits: Minimums · Lineup · Must-pay · Planned · Goals · Free. Tap for every line of the sum. Per-account warnings when an account is short for its own charges. |
| **Lineup** | Everything that comes round again: auto-charged subscriptions, prepaid plans, things that run out (skincare, estimated), yearly bills. Each cost is spread over the days it lasts (accrual), so you see what it really costs per month and what to keep aside. |
| **Loans and investments, by hand** | EMIs (monthly × months left) and open loans ("how much is left now?" works out the interest). Fixed SIPs and choice investments. No bank logins, no screen scraping. |
| **Month report** | In · **Gone** (spending, Lineup's share, loan interest) · **Debt down** · **Built** · **Lent**. Transfers between your own accounts and card bills are never counted as spending. |
| **Splits, friends and trips** | Split equally, by amount, shares or %. Trip mode puts everything into the trip, in any currency, with an agreed rate and one receipt at the end. Settle up with a UPI link. Friends with accounts on your server see shared bills in their own Tabula. |
| **Just this phone** | Private mode: no account, no server, everything on the phone, fully offline. The phone computes every number itself. |
| **Link and tap sync** | Send a bill, a whole trip or a settlement to a friend as a link, a QR code, or by tapping phones (NFC). Works offline and in both modes; the same bill arriving twice never duplicates. |
| **Reads payments for you** | Bank SMS and payment-app notifications become suggestions in *To confirm*, with own-account transfers, card bills and refunds recognised. Rules are plain data in [`rules/`](rules/). |
| **Encrypted backups** | Backup files are encrypted on the phone (AES-256-GCM) and saved wherever you choose. Servers also keep nightly backups. Full JSON export and import, CSV for an accountant. |
| **Optional assistant** | Ask questions about your money through [OpenRouter](https://openrouter.ai) with **your own key and any model you pick**. You choose what it may see (totals, merchants, or everything). Off by default. |

## Screenshots

The website, with a made-up demo account:

| Lineup | Insights |
| --- | --- |
| ![Lineup](docs/screenshots/lineup-desktop.png) | ![Insights](docs/screenshots/insights-desktop.png) |
| **Where you stand** | **A trip** |
| ![Where you stand](docs/screenshots/stand-desktop.png) | ![Trip](docs/screenshots/trip-desktop.png) |
| **Friends** | **Setup** |
| ![Friends](docs/screenshots/friends-desktop.png) | ![Setup](docs/screenshots/setup-desktop.png) |

The website on a narrow screen:

<p>
<img src="docs/screenshots/home-phone.png" width="200" alt="Home on a narrow screen">
<img src="docs/screenshots/lineup-phone.png" width="200" alt="Lineup on a narrow screen">
<img src="docs/screenshots/trip-phone.png" width="200" alt="Trip on a narrow screen">
<img src="docs/screenshots/insights-phone.png" width="200" alt="Insights on a narrow screen">
</p>

### Android app

<p align="center">
  <img src="docs/screenshots/android-start.png" width="200" alt="First screen: with your own server or just this phone">
  <img src="docs/screenshots/android-home.png" width="200" alt="Home: free to spend till month end">
  <img src="docs/screenshots/android-by-account.png" width="200" alt="Free to spend by account">
  <img src="docs/screenshots/android-lineup.png" width="200" alt="Lineup: what comes round again, with accrual">
</p>
<p align="center">
  <img src="docs/screenshots/android-add.png" width="200" alt="Add: keypad, category, link to, account">
  <img src="docs/screenshots/android-insights.png" width="200" alt="Insights by category">
  <img src="docs/screenshots/android-stand.png" width="200" alt="Where you stand: estimated, with each part's date">
  <img src="docs/screenshots/android-trip.png" width="200" alt="A trip: balances, settle-up and sync">
</p>

The app also has quick add, an edge handle, a Quick Settings tile and a home-screen widget. Screens show a
made-up demo account.

## Get started

There are two ways to use Tabula. The full step-by-step guide is in **[docs/SETUP.md](docs/SETUP.md)**.

| | Your own server | Just your phone |
| --- | --- | --- |
| Website | Yes | No |
| Phone and website in sync, more devices | Yes | No, one phone |
| Friends' shared bills | Mirror automatically (same server), or link/QR/tap | Link, QR or tap |
| Backups | Nightly on the server + encrypted files | Encrypted files you save |
| You need | A server with Docker and a domain | An Android phone |

You can switch later in Settings › Where your data lives (export, then import; nothing is lost or duplicated).

### A. Your own server

1. **Deploy.** With Docker Compose:

   ```sh
   git clone https://github.com/Kushalrock/tabula.git
   cd tabula/deploy
   cp .env.example .env          # set TABULA_DB_PASSWORD, SECRET_KEY, TABULA_TZ
   docker compose up -d --build
   ```

   Put HTTPS in front of it (Caddy, nginx, Traefik), or deploy with Dokploy using
   `scripts/deploy-dokploy.ts`. See [docs/OPERATIONS.md](docs/OPERATIONS.md).
2. **Create accounts** (there is no sign-up page):

   ```sh
   docker compose exec server tabula user add you@example.com
   ```

   It prints a starting password. Do the same for each friend.
3. **Sign in on the website** at your domain (e.g. `https://tabula.example.com`), choose a password, and
   answer the short setup: what you want Tabula for, currency, your accounts.
4. **Install the Android app**, choose **With my own server**, and enter your server address, email and password.
5. **Add friends, Lineup items and your salary** whenever you like. One account and quick adds are enough to start.

### B. Just your phone

1. Install the Android app.
2. On the first screen choose **Just this phone** (or *Just this phone, starting from a backup file*).
3. Do the short setup, turn on App lock, and make your first encrypted backup (Settings › Backup).

### Getting the Android app

Download the APK from the [Releases](../../releases) page if one is published, or build it yourself:
`cd app && flutter build apk --release`.

## MCP dashboard integration

The self-hosted server can optionally expose read-only finance summaries for a life dashboard
or assistant. See [MCP setup and keys](docs/MCP.md).

## Development

Requirements: [Bun](https://bun.sh) 1.3+, Docker (for Postgres), and for the app Flutter (stable) with the
Android SDK.

```sh
bun install
bun run db:up                                      # dev Postgres on :5433 (deploy/docker-compose.dev.yml)
bun run gen                                        # generated Dart classes and embedded rules
bun run --cwd server cli user add me@example.com   # prints a starting password
bun run dev:server                                 # API on :8788 (runs migrations)
bun run dev:web                                    # website on http://localhost:5174
```

The app:

```sh
cd app
flutter pub get
flutter run                 # from the emulator, the server address is http://10.0.2.2:8788
```

Tests:

```sh
bun test shared server      # shared spec cases, maths, rules samples, server integration
bun run typecheck
cd app && flutter analyze && flutter test
```

See [CONTRIBUTING.md](CONTRIBUTING.md) before sending changes.

## How it's built

```
schema/   Entity definitions → TS types, validator, Postgres tables, Dart classes (bun run gen)
shared/   Pure TypeScript: money, quick-add grammar, dates, clock, and all planning maths
spec/     cases/*.json: behaviour that both the TypeScript and the Dart copies must pass
server/   Bun + Hono + Drizzle on Postgres: auth, sync, reports, friends, jobs, message reading,
          assistant, files, export/import, CLI
web/      React 19 + Vite website
app/      Flutter Android app (offline-first, drift/SQLite) + Kotlin for SMS, notifications, NFC, widget
rules/    Bank and wallet message formats as data, with samples as tests
deploy/   Dockerfile, docker-compose.yml, dev database compose
docs/     Setup, operations, money model, private mode
```

- **One record format everywhere.** Every synced record has a ULID `id`, a hybrid-logical-clock `updated_at`
  and a `deleted` flag. Sync is whole-record last-writer-wins; the same rule settles backups, imports and
  link/tap sync, so nothing is ever duplicated.
- **The maths exists twice, pinned once.** Free to spend, Lineup, the month report and the rest are written
  in TypeScript (website and server) and in Dart (phone, so it works offline and without a server). Shared
  JSON cases in `spec/cases/` run against both.
- **Money is integers.** Minor units plus a currency code, formatted only at the edge.

More: [AGENTS.md](AGENTS.md) (contributor and agent guide), [docs/MONEY-MODEL.md](docs/MONEY-MODEL.md),
[docs/PRIVATE-MODE.md](docs/PRIVATE-MODE.md).

## Privacy and your data

- Your data stays on your server or your phone. Tabula has no telemetry and calls no third party, except
  daily exchange rates from [Frankfurter](https://frankfurter.app) (server), and OpenRouter, only if you turn
  the assistant on with your own key.
- SMS and notifications are read only to find payments. In server mode the phone sends those messages to your
  server; in phone-only mode they never leave the phone.
- Passwords are hashed (argon2id). Assistant keys are encrypted at rest on the server, or kept in Android
  secure storage on the phone. Backup files are encrypted with a password only you know.
- Everyone can export everything (JSON) at any time.

## Roadmap and known gaps

- Android app screenshots and a published, signed release APK.
- Bank message rules cover a few Indian banks (HDFC, ICICI, SBI, Axis) plus a generic fallback. They are
  written from documented formats and need testing against more real messages. Contributions welcome.
- Native features (SMS and notification readers, tile, widget, NFC) need testing on more devices.
- No push notifications yet.
- App lock needs an AppCompat launch theme on Android 8 and older.
- No iOS app.

## Contributing

Issues and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) and the
[Code of Conduct](CODE_OF_CONDUCT.md). Security issues: see [SECURITY.md](SECURITY.md). What changed:
[CHANGELOG.md](CHANGELOG.md).

## Licence

Copyright © 2026 the Tabula contributors.

Tabula is free software: you can redistribute it and/or modify it under the terms of the
[GNU General Public License v3.0](LICENSE). Bundled fonts are under the SIL Open Font License 1.1; see
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
