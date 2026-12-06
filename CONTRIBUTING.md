# Contributing to Tabula

Thanks for helping. Tabula is a small project with a strong product rule: **quick, easy and insightful, never a
chore.** Changes that add typing, settings or screens need a good reason; changes that remove them are welcome.

Read [AGENTS.md](AGENTS.md) first. It is the full guide to the code (decisions, layout, data rules) and is
also what coding agents read. [docs/MONEY-MODEL.md](docs/MONEY-MODEL.md) explains the numbers.

## Set up

Requirements: [Bun](https://bun.sh) 1.3+, Docker, and for the Android app Flutter (stable) with the Android SDK.

```sh
bun install
bun run db:up                                      # dev Postgres on :5433
bun run gen                                        # generated code (Dart classes, embedded rules)
bun run --cwd server cli user add me@example.com   # prints a starting password
bun run dev:server                                 # API on :8788
bun run dev:web                                    # http://localhost:5174
cd app && flutter pub get && flutter run           # emulator: server http://10.0.2.2:8788
```

## Before you open a pull request

Run what applies to your change:

```sh
bun test shared server      # spec cases, maths, rules samples, server integration (DB tests skip without Postgres)
bun run typecheck
cd app && flutter analyze   # must be clean
cd app && flutter test
```

## The rules that matter most

- **Maths lives in two places.** Planning maths, money formatting, quick add, dates, the message reader and
  sync payloads exist in TypeScript (`shared/src`, `server/src/inbound`) and in Dart (`app/lib/shared`). A
  change to one must change the other **in the same commit**, together with a case in `spec/cases/*.json`.
  Add or change the case first, then make both `bun test shared server` and `flutter test` pass.
- **Changing the data model.**
  1. Edit `schema/src/entities.ts`. New fields on an existing entity must be `.opt()`.
  2. `bun run gen` (regenerates `app/lib/schema/entities.g.dart` and the embedded rules).
  3. `cd server && bunx drizzle-kit generate --name <change>` and commit the new migration in `server/drizzle/`.
  4. Never hand-edit generated files.
- **Money is integers** (minor units + currency code). No floats.
- **Every query is scoped by `user_id`.**
- **No real data.** Tests, samples, screenshots and issues use made-up names, banks, account digits and
  amounts. Never paste your own SMS or statements.
- **Plain words in the UI.** Each screen opens with one plain sentence; no finance jargon.

## Bank message rules

New banks and wallets are very welcome: add a file in `rules/` with made-up sample messages that act as tests,
then run `bun run gen` and the tests. See [rules/README.md](rules/README.md).

## Commits and pull requests

- One logical change per commit. The subject says what changed in plain words, e.g.
  `Lineup: paid early stacks the new period on the end date` or `Phone: settle up from the trip screen`.
  Prefix with `Web:` / `Phone:` / `Docs:` when a change touches only one part.
- Keep the TS + Dart + spec change for shared behaviour in one commit.
- Fill in the pull request template; include screenshots for UI changes.

No CLA or sign-off is needed. By contributing you agree that your contribution is licensed under the
project's licence, GPL-3.0.

## Conduct and security

Everyone taking part follows the [Code of Conduct](CODE_OF_CONDUCT.md). Report security problems privately, as
described in [SECURITY.md](SECURITY.md), never in a public issue.

## Release builds

Release APKs are signed with a key that is never committed. Put `app/android/key.properties` (git-ignored)
next to your keystore settings:

```
storeFile=/absolute/path/to/release.jks
storePassword=…
keyAlias=tabula
keyPassword=…
```

then `cd app && flutter build apk --release`. Without that file, release builds fall back to the debug key.
Keep the keystore and its passwords safe and backed up outside the repo: an update must be signed with the
same key, or phones refuse it.
