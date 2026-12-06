# Money model (agreed December 2026)

Tabula's job: show, at a glance, how much money is really free to spend, and where money goes.
Not net worth. Every rupee you have gets a job; the app looks ahead to month end.

**Product rule: quick, easy and insightful, never a chore.** Every screen answers one question in a glance;
every routine action is one or two taps with sensible defaults; nothing is required that the app can guess
or the user can skip; reviews are short checklists that end. If a feature adds typing, cut it or prefill it.

Two modes (`settings.mode`): **full** (everything below) and **splits** (only trips and splitting with
friends, like Splitwise: Home shows who owes whom and trips; no accounts setup needed beyond Cash).
Friends can be anyone: a name is enough. If their email belongs to a Tabula user, balances mirror to them.

## Things you record

| Thing | Entity | Notes |
|---|---|---|
| Accounts | `account` | Optional `min_balance`: never counted as free (a savings account's ₹1,000). |
| Entries | `entry` | Money in / out / transfer. Optional link `for_kind` + `for_id` to a Lineup item, Owed item, Investment, Goal or Planned item. `one_off` on income keeps it out of "usual income". `interest` on a loan payment = interest the lender added. Tags (`#business`) group anything. |
| Income sources | `source` | Recurring expected income (Salary ₹75,000 on the 7th). Received = an entry with that `source_id` in the month. |
| Planned | `planned` | One-off or repeating future money in/out. Income has `sure`: only sure income counts. |
| Lineup | `lineup_item` | Comes round again: `auto` (charges itself), `prepaid` (Jio), `runs_out` (skincare, estimate), `bill` (yearly fee). Cost spread over the days until it ends (accrual). |
| Owed | `owed` | Loans/EMIs, entered by hand. `emi`: monthly × months left. `open`: you say what's left after each payment. `must_amount` = forced monthly part (EMI), anything above is choice. |
| Investments | `investment` | `fixed` (SIP: forced) or `choice` (when you feel like it). `put_in` total; optional `worth` you update. |
| Monthly plan | `month_plan` | "This month: education loan extra ₹52,000, mutual fund ₹5,000." Held back until paid or closed. |
| Goals | `goal` | `saved` on envelope goals is earmarked money. |

Books are gone. Tags replace them.

## Two questions about every rupee that leaves

1. **Forced or choice?** Decides Free to spend. Forced (Lineup, EMI `must_amount`, fixed SIP, planned expenses) is
   held back *before* it happens. Choice (extra on a loan, choice investments) is held back once planned, or
   leaves when paid.
2. **What did it do?** Decides the report. **Gone** (expenses, Lineup, loan interest), **Debt down** (owed payments
   minus interest), **Built** (investments), **Lent** (to friends, comes back). Transfers between your own
   accounts (incl. paying a card bill) are never spending.

## Free to spend till month end

```
  Money in accounts now     bank + cash + wallets (base currency), minus what credit cards owe
+ Income still coming       recurring sources not yet received whose day is today or later this month,
                            and planned income marked sure, dated this month, today or later, not yet received
− Minimums                  sum of account min_balance
− Lineup needed by month end  per item: if it ends on/before month end → full usual_amount + the next
                            cycle's share up to month end; else the share accrued from started_on to month end
                            (includes catching up if behind)
− Owed must-pay left        per owed item: max(0, must_amount − paid to it this month) when due this month
− Owed to friends          what you owe friends (a friend paid a bill, you borrowed)
− Fixed investments left    per fixed investment: max(0, amount − paid to it this month)
− Planned expenses          planned expenses dated this month (or overdue), not yet paid: counted in full
− Month plans left          per open plan: max(0, amount − extra paid this month)
                            (owed: extra = paid − must_amount; investment: choice → paid, fixed → paid − amount)
− Goals earmarked           sum of envelope goals' saved
= Free to spend             ₹/day = free ÷ days left in month (incl. today)
```

Rules:
- Income past its date and not received is **late**: never counted; shown as "+₹X if it arrives".
- Income not marked sure is **maybe**: never counted; shown as "+₹X maybe".
- Spending, lending, paying: already out of balances, never subtracted twice.
- Free can go below zero; show why.

## Where your money sits (jars)

"You'll have" = money in accounts + income still coming, split into: Minimums · Lineup · Must-pay (owed +
fixed investments) · Planned (planned expenses + month plans) · Goals · Free. Same numbers as above.

Per account: each hold belongs to the account it is paid from (`account_id` on the item). A bank account
whose balance minus its minimum minus its holds is below zero gets a warning ("HDFC short ₹X for its own
charges"). A card shows what it owes now plus what is still to land on it before its bill.

## Month report

```
In            income entries (one_off shown separately)
Gone          everyday spending (expenses not linked to owed/investment/lineup)
              + Lineup's share for the month (accrual) + loan interest
Debt down     payments linked to owed items − interest
Built         payments linked to investments
Lent          lent to friends this month − received back
Transfers     shown apart, never spending
```

## Lineup behaviour

- Paid more than expected: the difference just comes out of balances (free drops). Ask "New price from now
  on / Just this once".
- Paid less: kept-aside money returns to free automatically. Same question.
- Paid early: the new period stacks on the end date (`renewed`), accrual continues over the longer window.
- Runs-out items: "Ran out" (renew now), "+7/+15/+30 days" (stretch), learned length after a few cycles.
- Estimates show "~".
- Auto items whose date passes write their own entry (source `auto`, linked to the item) and roll forward.
  An SMS for the same charge is dismissed with "Already recorded".

## Owed behaviour

- `emi`: created from monthly + months left (left = monthly × months). Paying: left −= paid; months_left −= 1
  when paid ≥ must_amount.
- `open`: paying asks "How much is left now?"; interest = new left − (old left − paid), if positive, stored on
  the payment entry.

## Home screen (top to bottom)

1. Month · day, hide-amounts eye.
2. **FREE TO SPEND TILL 31 DEC — ₹X**, "about ₹Y a day for N days". Tap → breakdown (formula above).
3. In · Gone · Debt down · Built · Lent (this month). Tap → month report.
4. Where your ₹ sits: one bar of jars. Tap → per-account view.
5. Warnings, only when needed (late income, account short, card bill mismatch, Lineup behind, SMS to confirm).
6. Next 7 days.
7. Accounts.
8. Recent.

Bottom bar: Home · Ledger · (+) · Lineup · More (Events moves into More).

## Lineup screen

Header: kept aside vs needed, costs you ₹X / month. Three groups: Comes round · I owe · Investing. Row: name,
date, account, progress (accrued / next cost), per month. Tap → Paid / Renew · Add days · Change end date ·
Edit · Pause · History. One "New" sheet starting with "What is it?".
