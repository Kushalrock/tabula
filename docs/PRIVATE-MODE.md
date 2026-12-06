# Private mode and bill sync (agreed December 2026)

Product rule from docs/MONEY-MODEL.md still applies: quick, easy, insightful, never a chore.

## 1. Phone maths (both modes)

The phone computes every planning number itself, so Home works offline and updates instantly:
Free to spend (`shared/src/free.ts`), month report, Coming up and Insights (`shared/src/planning.ts`),
Where you stand (`shared/src/position.ts`), friend balances (`shared/src/friends.ts`), owed helpers
(`shared/src/owed.ts`, already ported), Lineup (`shared/src/lineup.ts`, already ported).

- Dart copies live in `app/lib/shared/`, one file per TS file, same names and rules.
- Both sides are pinned by shared JSON cases in `spec/cases/` (like `lineup.json`, `quickadd.json`): a TS
  test and a Dart test run the same cases. Add cases for free, monthReport, position, friends, comingUp.
- In server mode the phone shows its own numbers immediately and still accepts the server's; the two must
  agree (same cases). In private mode there is no server.

## 2. Private mode ("Just this phone, no server")

- Optional, asked once: the first screen ("How do you want to use Tabula?") offers two equal cards, **With
  my own server** and **Just this phone**, each saying what it gives and what it doesn't, with **Just this
  phone, starting from a backup file** under them. Then five short intro cards (skippable), then guided
  setup. Nobody is pushed into either; it can be switched later in Settings. `Session` stores
  the mode per device. Private mode has no account, no sync, no server URL.
- Data stays in the phone's local database (the same drift records store the sync engine uses).
- **Reading payments**: the SMS and app-notification rules that the server runs today
  (`server/src/inbound/*`: parsing, merchant rules, transfer pairing, dedupe) are ported to Dart and run on
  the phone, writing `detection` records locally. Same sample cases pin both copies.
- **Jobs on the phone**: auto Lineup items record themselves (`postAutoLineup`), repeat-charge detection
  and roll-forward (`detectAllSubscriptions`), run on app open and once a day in the background.
- **Backups**: an encrypted backup file (password chosen once), automatic weekly, saved where the user picks
  (Android document picker: Drive, Downloads); "Back up now" and "Restore from file". Normal mode gets the
  same export/restore too.
- **Assistant**: the phone calls OpenRouter directly with the user's key kept in secure storage; context is
  built on the phone with the same three privacy levels. **Model setting** (both modes): Settings →
  Assistant → model, presets plus "type any model name" (stored in `settings.assistant_model`).
- **Switching, any time** (Settings → "Where your data lives"): a guided export → import, so nothing is
  hidden or automatic.
  - Private → server: step 1 "Export everything" writes a JSON file (all records, ids kept); step 2 sign in
    (or create the account); step 3 "Import" uploads that file to the server; done, now in server mode.
  - Server → private: step 1 export from the server (or the phone's synced copy) as the same JSON; step 2
    switch to private, which forgets the account; step 3 import the JSON into the phone; done.
  - The same JSON format is used for backups and restore; importing twice never duplicates (same ids).
  - Recommend App lock when private.
- **Not available in private mode**: website, second device, automatic friend mirroring, server backups.

## 3. Link to sync and tap to sync

A bill (or a whole trip's bills, or a settlement) travels as a small payload with stable ids, so receiving
the same thing twice by any route never duplicates; a newer version (same id, newer `v`) replaces it.

- Payload: JSON `{ t: "tabula-sync", v: 1, kind: "bill" | "trip" | "settle" | "delete", from: { name, upi? },
  items: [...] }`, compact keys allowed, base64url, optionally deflated. Each bill carries id, date, note,
  amount, currency, payer, and each person's share by name (+ email if known). A receiving app maps names to
  its own friends (asks once when unsure) and records it from its own side (who owes whom flips).
- **Link to sync**: `https://<host>/s#<payload>`. The host is configurable (Settings › Link address, e.g.
  `https://tabula.example.com`); in server mode the server's own address is used. The part after `#` is never sent to any server. The app
  registers the link (Android App Links / intent filter for `/s`) and imports on tap. Without Tabula, the
  link opens a static read-only page (`web` route `/s`, works offline once loaded) that shows the bill and a
  UPI pay button. Shared from the split/settle/friend screens through the Android share sheet.
- **Tap to sync**: one sheet with two ways. **NFC**: phone A acts as a card (Android Host Card Emulation with
  an app AID) holding the payload; phone B in reader mode reads it. Android-only, both phones with NFC.
  **QR**: phone A shows a QR of the link; phone B scans it with Tabula (any phone camera opens the read-only
  page). QR always works.
- Settling up, editing or deleting a shared bill offers to send the update the same way.
- **Both modes.** Link and tap sync work in server mode and private mode, with no internet needed for tap
  (NFC/QR): a trip with no signal can stay in sync phone to phone.
- **Latest wins.** Every synced item carries its `updated_at` (HLC); a receiver keeps whichever copy is newer,
  the same last-write-wins rule the server sync uses. Older copies never overwrite newer ones.
- **No duplicates across routes.** A synced bill keeps the sender's id (the receiver's record id is derived
  deterministically from it, matching the server's friend-mirror id scheme `m_<source id>`), so a bill that
  arrives by tap, by link and later by server mirroring is one record.
