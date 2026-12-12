# What's new

## v0.2.0 — December 2026

- Optional, read-only MCP tools give dashboards and assistants Tabula’s finance summaries.
- Create and revoke per-client access keys from web Settings. The separate MCP listener is off by default.
- Improved HDFC deposit and UPI detection, linked received payments to expected income, and added an account picker when a detected payment leaves the account unclear.

## v0.1.0 — December 2026

The first public release. Tabula now centres on one question: **how much is really free to spend till
month end?**

### A new money model

- **Free to spend** on Home: money in your accounts plus income still coming, minus everything that already
  has a job (bank minimums, Lineup, EMIs and SIPs, planned spending, month plans, goals, what you owe
  friends). Shown as a total and "about ₹X a day". Tap it for every line.
- **Where your money sits**: one bar of jars (Minimums · Lineup · Must-pay · Planned · Goals · Free) and a
  per-account view that warns when an account is short for its own charges.
- **Month report**: In · Gone · Debt down · Built · Lent. Transfers and card bills are never spending.
- **Where you stand**: a quiet, estimated net position, with when each part was last updated.
- Income that is late or not sure is never counted; it is shown as "+₹X if it arrives" or "maybe".

### Lineup

- One place for everything that comes round again: auto-charged subscriptions, prepaid plans, things that run
  out, yearly bills. Costs are spread over the days they last (accrual), so each month shows the real cost
  and what to keep aside.
- Loans and EMIs (by hand: EMI or open), and investments (fixed SIPs or by choice), live in the same screen.
  Pay ahead, pay extra, take money out of an investment, plan this month's extras.
- Paid early, paid more or less, ran out early: one tap each, with "new price from now on / just this once".

### Just this phone (private mode)

- Optional at setup: use Tabula with no server and no account. Everything stays on the phone.
- The phone now computes every number itself (Dart copies of the maths, pinned by shared spec cases), reads
  payments from SMS and notifications on the device, and runs the daily Lineup and repeat-charge jobs.
- **Encrypted backups** (AES-256-GCM) to Drive, Downloads or anywhere you pick, with a weekly reminder. Works
  in server mode too.
- **Switch any time** between phone-only and a server with a guided export → import. Nothing is lost or
  duplicated.

### Sync with friends

- **Link and tap sync**: send a bill, a whole trip or a settlement to a friend as a link, a QR code, or by
  tapping phones (NFC). Works offline and in both modes; the newest copy wins and nothing is duplicated, even
  when the same bill also arrives through the server.
- Splits mode: use Tabula only for trips and splitting with friends.
- Friends can pay a bill for you (it never touches your accounts); write off or forgive what's owed.

### Also

- Guided setup and a short "How Tabula works" walkthrough.
- Assistant: pick any OpenRouter model (presets or type a name), on the server or directly from the phone with
  your own key.
- Merchant names are cleaned up and learned; better reading of bank-app notifications.

### Removed

- **Gmail reading**: payments are read from SMS and app notifications only.
- **The Python worker** and statement / CAS PDF imports and holdings.
- **Books**: tags (`#business`) replace them.
- The old planning screens and "safe to save", replaced by Free to spend and Lineup.
