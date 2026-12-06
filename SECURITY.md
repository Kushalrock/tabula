# Security policy

Tabula holds people's financial records, so security reports are taken seriously.

## Reporting a vulnerability

Please **do not open a public issue.** Use GitHub's private vulnerability reporting instead: open the
repository's **Security** tab and choose **Report a vulnerability**. Include what you found, how to reproduce
it, and the version or commit.

You should get a first reply within a week. Fixes are released as soon as they are ready, and you will be
credited in the release notes unless you prefer not to be.

## Supported versions

Only the latest release and the `main` branch get security fixes. Self-hosters should keep their server up
to date (see [docs/OPERATIONS.md](docs/OPERATIONS.md#updating)).

## In scope

- The server (`server/`): authentication and sessions, per-user data isolation (every query is scoped by
  user), sync, import/export, file uploads, friend mirroring, the CLI.
- The website (`web/`): XSS, token handling, CSV/formula injection in exports.
- The Android app (`app/`): local storage, encrypted backups (AES-256-GCM, PBKDF2-HMAC-SHA256), secure storage of
  the assistant key, app lock, exported components (intents, NFC service, widgets, App Links), the SMS and
  notification readers, link/tap sync payload parsing.
- The Docker image and `deploy/` configuration as shipped.

## Out of scope

- Your own server's hosting, reverse proxy, TLS and OS configuration.
- Attacks that need an already unlocked phone or root/admin access to the server.
- Third-party services (OpenRouter, the exchange-rate API) and the models you choose.
- Missing rate limits on endpoints other than sign-in, unless they lead to data exposure.

## How Tabula handles data

- Data lives on the server you run (Postgres plus `/data` for backups and receipts), or only on the phone in
  phone-only mode.
- Passwords are hashed with argon2id; session tokens are stored as SHA-256 hashes. Sign-in has backoff
  after repeated failures. There is no sign-up; accounts are created from the server CLI.
- Assistant (OpenRouter) keys are encrypted at rest with the server's `SECRET_KEY`, or kept in Android secure
  storage in phone-only mode. The assistant is off by default and only sends what its privacy level allows.
- In server mode, captured SMS and notifications are sent to your server only. In phone-only mode they never
  leave the phone.
- Sync links put the payload after `#`, which browsers never send to a server.
- No telemetry. The only outside calls are exchange rates (server) and OpenRouter (only when you enable it).
