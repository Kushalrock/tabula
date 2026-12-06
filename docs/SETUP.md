# Setting up Tabula

There are two ways to use Tabula. Pick one now; you can switch later without losing anything.

| | **A. Your own server** | **B. Just your phone** |
| --- | --- | --- |
| What you need | A small server or VPS with Docker, a domain with HTTPS | An Android phone |
| Website | Yes, the full website for looking at months, trips and statements | No |
| More than one device | Yes, phone and website stay in sync | No, one phone |
| Friends on Tabula | Shared bills mirror automatically to friends with accounts on your server | Share bills by link, QR or NFC tap |
| Backups | Nightly on the server, plus exports and encrypted phone backups | Encrypted backup files you save (Drive, Downloads...), weekly reminder |
| Reading bank SMS / notifications | Yes, on the server | Yes, on the phone |
| Assistant (optional) | Yes, your own OpenRouter key, encrypted on the server | Yes, your own OpenRouter key, kept in the phone's secure storage |
| Where your data lives | Your server's Postgres, and a copy on the phone | Only on the phone (and backup files you make) |

Both modes compute the same numbers (Free to spend, Lineup, month report, trips) from the same rules.

## A. Your own server

### 1. Deploy the server

You need a machine with Docker and a domain name pointed at it. Pick one:

- **Docker Compose** (any server):

  ```sh
  git clone https://github.com/Kushalrock/tabula.git
  cd tabula/deploy
  cp .env.example .env      # set TABULA_DB_PASSWORD, SECRET_KEY, TABULA_TZ
  docker compose up -d --build
  ```

  Put a reverse proxy with HTTPS (Caddy, nginx, Traefik) in front of port 8788.

- **Dokploy**: run `bun scripts/deploy-dokploy.ts` with `DOKPLOY_URL`, `DOKPLOY_TOKEN` and `TABULA_DOMAIN` set.
  It creates the database, the app, the volume and the HTTPS domain for you.

Full details, environment variables and a Caddy example: [OPERATIONS.md](OPERATIONS.md).

Check it works: open `https://tabula.example.com/api/health` (with your own domain). You should see `{"ok":true}`.

### 2. Create accounts

There is no sign-up page, on purpose. Make each account on the server:

```sh
docker compose exec server tabula user add you@example.com
docker compose exec server tabula user add friend@example.com
```

Each command prints a starting password. Keep yours; send each friend theirs directly. Everyone picks their
own password the first time they sign in.

### 3. Sign in on the website

Open `https://tabula.example.com`, sign in with your email and the starting password, and choose a new
password. Setup then asks a few short questions:

1. **What do you want Tabula for?** *Everything* (Free to spend, Lineup, loans, investments) or *Just trips
   and splitting with friends* (only who owes whom). You can switch later in Settings.
2. Your **base currency**, number grouping and when your financial year starts.
3. Your first **accounts**: bank accounts, cash, wallets, credit cards, with today's balance. For a bank
   account you can set a minimum balance that is never counted as free. Add the last four digits so payments
   read from messages land on the right account.

A short "How Tabula works" tour follows; you can reopen it any time.

### 4. Install the Android app and connect it

1. Install the APK (see [Getting the app](#getting-the-app)).
2. The first screen asks "How do you want to use Tabula?". Choose **With my own server**, then enter your
   server address (`https://tabula.example.com`), your email and password, and tap **Sign in**.
3. Five short intro cards explain Free to spend, Lineup and friends (skip them if you like).
4. Allow SMS and notification access if you want payments read for you. Messages are read only to find
   payments; they go to **your** server and nowhere else.

The phone keeps a full offline copy and syncs when it can. Anything you add on the phone shows on the
website, and the other way round.

### 5. Add the rest, a little at a time

- **Friends**: Friends › Add a friend. A name is enough. If you add their email and they have an account on
  your server, shared bills appear in their Tabula too.
- **Lineup**: things that come round again (Netflix, a phone plan, skincare that runs out, a yearly fee),
  loans and EMIs, SIPs and other investments.
- **Income**: your salary as a recurring source (amount and day), so Free to spend knows it is coming.
- **Goals** and **planned** one-offs, when you want them.

Nothing here is required. Tabula works with just one account and quick adds like `450 lunch cash`.

## B. Just your phone

1. Install the APK (see [Getting the app](#getting-the-app)).
2. The first screen asks "How do you want to use Tabula?". Choose **Just this phone**. (Moving from another
   phone? Choose **Just this phone, starting from a backup file** instead.)
3. Five short intro cards follow (skippable), then the same guided setup: what you want Tabula for,
   currency, first accounts.
4. Turn on **App lock** in Settings; with no server, the phone is the only copy.
5. Set up **backups**: Settings › Backup › **Back up now**, choose a backup password, then save the file to Drive, Downloads
   or anywhere the system picker offers. Tabula reminds you once a week; with the password remembered it is
   one tap. The file is encrypted (AES-256-GCM); without the password nobody, you included, can open it.

To restore, use *Restore from file*. Restoring merges: where the phone has a newer copy it keeps it, and
nothing is duplicated.

What you don't get without a server: the website, a second device, automatic mirroring to friends' Tabula,
and server-side nightly backups. Splitting with friends still works: share a bill as a link, a QR code or
by tapping phones (NFC), and their Tabula adds it on their side.

## Switching later

Settings › **Where your data lives** walks you through it in three steps. Nothing is hidden or automatic.

- **Phone → server**: export everything to a file, sign in to your server (ask its owner for an account),
  then import the file.
- **Server → phone**: export everything (from the phone's synced copy or the server), switch to just this
  phone (the phone forgets the account; nothing on the server changes), then import the file.

The same file format is used for exports and backups, and importing the same file twice never makes
duplicates.

## Getting the app

Tabula's Android app is not on the Play Store. Either:

- download the APK from this repository's Releases page, if one has been published, and allow installing
  from your browser or file manager; or
- build it yourself with Flutter:

  ```sh
  cd app
  flutter build apk --release
  # app/build/app/outputs/flutter-apk/app-release.apk
  ```

  To make your own signed release, add a signing config in `app/android/app/build.gradle.kts` (see the
  Flutter docs on signing Android apps).

### Where sync links point

Bills shared as a link look like `https://<host>/s#<bill>`. The bill is after the `#`, so it is never sent
to any server; the page at `/s` just shows it to friends who don't have Tabula, with a pay button.

- **Server mode**: links use your server's address.
- **Just this phone**: links use the host the app was built with, which anyone can change in Settings ›
  Link address. To build the app with your own host (for example your Tabula server):

  ```sh
  flutter build apk --release     --dart-define=TABULA_SYNC_HOST=https://tabula.example.com     -PsyncHost=tabula.example.com
  ```

  `--dart-define` sets the address in links; `-PsyncHost` (or the environment variable `TABULA_SYNC_HOST`)
  lets Android open those links straight in Tabula.
- **No host set**: links are `tabula://s#…`. They open only in Tabula, which is fine between friends who
  all have the app. QR codes and NFC tap work the same either way.

## Optional: the assistant

Settings › Assistant. Paste your own [OpenRouter](https://openrouter.ai) API key and pick a model (presets, or
type any model name). You choose how much it may see: totals only, merchants, or everything. It is off until
you turn it on, and everything else works without it.
