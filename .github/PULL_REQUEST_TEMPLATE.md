## What and why

<!-- What does this change, and what problem does it solve? Link the issue if there is one. -->

## How it was checked

- [ ] `bun test shared server`
- [ ] `bun run typecheck`
- [ ] `cd app && flutter analyze && flutter test` (if the app or shared maths changed)
- [ ] Tried it in the website / app (screenshots below for UI changes)

## Checklist

- [ ] Shared behaviour changed in TypeScript **and** Dart in this PR, with a case in `spec/cases/` (or not applicable)
- [ ] Schema change: `bun run gen` run and a drizzle migration committed (or not applicable)
- [ ] New fields on existing entities are `.opt()`
- [ ] No real financial data (names, account digits, messages, amounts) in code, tests or screenshots
- [ ] Docs updated if behaviour or setup changed

## Screenshots

<!-- For UI changes. Made-up data only. -->
