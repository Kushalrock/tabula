# rules/

Bank and wallet message formats as data, one file per bank or app, plus `generic.json` as a fallback.

The phone captures transaction-like SMS and app notifications. In server mode the server reads them with these
rules (so fixing a rule fixes old messages too); in phone-only mode the phone reads them itself with the same
rules, embedded into the app by `bun run gen`. Each file lists sender ids and regexes for amount, account last
four, merchant, UPI reference and direction, plus sample messages that act as test cases
(`bun test server`, `spec/cases/inbound.json`).

Adding a bank: copy an existing file, add real-looking **made-up** samples (never paste your own messages with
real account numbers or references), run `bun run gen` and the tests.
