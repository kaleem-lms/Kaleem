---
number: 0073
title: An unpriced earning line may be priced once, by a conditional update
status: proposed
date: 2026-11-22
amends: ADR-0066 (clauses 3 and 4)
---

<!-- The number is provisional: the conductor allocates ADR numbers. Renumber on land. -->

## Context

ADR-0066 makes the teacher earnings ledger append-only: "A correction is a new line, never
an update" (clause 3). It also says a lesson closed out before its teacher has a rate is
written **unpriced**, and that the payout run refuses to approve while one remains
(clause 4). Together these leave no way to finish a month. Staff set the rate after the
lesson, the blank line is still blank, and a new line cannot fix it: the ledger holds one
original per session, and a second line would be paid on top of the first.

`pay-payout-runs` has to resolve this before it can approve a run. This is the only place
in the ledger where an existing row is written to, so it is decided here and not left as a
code comment.

## Decision

1. **A line written unpriced may be priced once.** `billing.earnings.price_unpriced_lines`
   fills `rate`, `amount_minor` and `currency` on a line whose `rate` is null, and nothing
   else on it. No other column of a ledger line is ever updated, and a line is never
   deleted.
2. **The write is conditional.** Each fill is an `UPDATE ... WHERE id = <line> AND rate IS
   NULL`. A line that someone else priced between the read and the write keeps the price it
   has. A priced line is never touched, so a later rate never rewrites history (the intent
   of clause 3 is kept).
3. **Which price.** An original takes the rate in effect when its lesson started, which is
   what `record_lesson_earning` would have chosen had the rate existed at close-out. A
   reversal takes its original's price, so the pair always cancels. A reversal whose
   original is still unpriced stays unpriced.
4. **Where it runs.** On the payout-run paths only (preparing and refreshing a draft,
   before approval), for the teachers in the run, inside the caller's transaction. The
   close-out path is unchanged: it still never refuses for a missing rate and never prices
   retroactively.
5. **ADR-0066 clause 4 is otherwise unchanged.** An unpriced line still blocks approval; it
   is now cleared by setting the rate and refreshing the draft, instead of by an edit to the
   ledger by hand.

## Alternatives considered

- **Reverse the blank line and write a priced one.** Keeps the strict rule, but the unique
  key is one original per session, so the replacement needs a second kind of line and a
  second rule for what "the" original is. It would also leave a pair of lines, one of them
  empty, for what is one fact.
- **Refuse the close-out until the teacher has a rate.** Rejected by ADR-0066 clause 4:
  it punishes the teacher for a staff omission.
- **Price at close-out only, and have staff fix the stragglers by SQL.** Moves the one
  write onto an unreviewed, untested path, in a financial table.
- **An unconditional update.** Would let a stale read overwrite a price set meanwhile, which
  is the one thing the append-only rule exists to prevent.

## Consequences

- The ledger is append-only except for this single, guarded fill. A test holds both
  halves: a priced line is never changed, and a line priced in the meantime is skipped.
- A line's price can differ from the moment it was written, but only from blank to a value,
  once. The payout run's events record how many lines a refresh priced.
- No migration and no new column: the three columns were already nullable for exactly this
  case (ADR-0066 clause 4).
- ADR-0066 gains an `amended_by` line pointing here.
