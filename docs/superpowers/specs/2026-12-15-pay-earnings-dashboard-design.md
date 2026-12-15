---
name: pay-earnings-dashboard
phase: v1 (wave 5, billing stream)
modules: [billing]
status: approved
approved: 2026-12-15 (owner; Q1 and Q2 as recommended, Q3 and Q4 changed, see Open questions)
created: 2026-12-15
closed: null
---

## Goal

Let a teacher see what they are paid for, session by session. Today `/earnings`
(`pay-payout-runs`) lists each approved or paid month with one amount and nothing finer, and
the earnings ledger (`pay-earnings-ledger`, ADR-0066) records a line per session that earns.
No screen connects them: a teacher cannot see which sessions a month paid, what an adjustment
was for, or what they have earned since the last approved month.

This unit adds two read-only teacher endpoints and extends `/earnings` with:

- a **Not yet paid** section listing the ledger lines no approved or paid month holds yet;
- a **month page** (`/earnings/<YYYY-MM>`) for each approved or paid month: its sessions, its
  adjustments with the reason staff gave, and how the amount was reached.

Two things are shown beside the lines, by the owner's answers to Q3 and Q4: the **student's
name** on each line, and the teacher's **current pay rate**. Nothing is written. No model,
migration or rate changes. It implements the teacher half of
product spec Flow 8 and BR-07/BR-13. It touches money shown to people and changes what the
owner decided teachers see in `pay-payout-runs` Q4 and names a student on a money screen, so the **owner approves this spec**
(`dec-spec-approval`). No real rate or amount appears here, in the plan, the code or the
tests.

Read for this spec: backend `origin/main` 48687e5 (`billing/earnings.py`, `billing/payouts.py`,
`billing/personal_data.py`, `MyPayoutsView`), dashboard `origin/main` a75a8d8
(`routes/_authed/-pages/EarningsPage.tsx`, `features/billing/payouts/`, `features/shell/nav.ts`).

## User flow

A teacher opens **Earnings** from the nav (the entry exists since `pay-payout-runs`; `nav.ts`
does not change).

1. **Your rate and not yet paid.** At the top of `/earnings`, a **rate line**: "Your rate:
   <amount> per session" from the rate in effect now, or "Your rate: not set yet" when none
   is (never a zero; staff set it, and sessions closed meanwhile are priced when it is). Then
   **Not yet paid**:
   - one row per ledger line that is not in an approved or paid month, newest session
     first: the session's date and time (viewer's zone), the **student's name**,
     what it was paid for (*Session held*, *Student absent*, *Late cancellation*, or *Missed
     (taken back)* as a negative amount), and the amount. A line whose lesson no longer
     exists, or whose student's name was erased, shows no name (never a placeholder that
     could be mistaken for one);
   - a line with no rate yet shows *Rate not set yet* instead of an amount;
   - a total of the priced lines, labelled "Recorded so far. Final once staff approve the
     month", plus "N sessions have no rate yet" when any do;
   - at most 200 lines are listed, newest first; the total and counts always cover every
     line, and a note says when older lines are not listed;
   - empty state: "Nothing waiting. Sessions you close out appear here."
   - Lines claimed by a **draft** run are still "not yet paid". A draft's totals and its
     adjustments are never shown: they can change (`pay-payout-runs` Q4 stands for drafts).
2. **Paid and approved months.** Below, the existing month list, unchanged in content; each
   row now links to its month page.
3. **Month page** `/earnings/2026-11`: heading "Earnings for November 2026", the status chip
   (*Approved, payment on its way* / *Paid on <date>*), then:
   - the sessions in that month's payout, in session order, with the same row shape as (1)
     (student's name included);
   - adjustments: amount and reason; a carried-forward balance reads "Balance carried
     forward from <month>". The staff author is never shown;
   - the sum: sessions, adjustments, net, and what was paid. When the net is below zero, the
     page says the amount paid is 0 and the balance moved to the next month.
   - A back link returns to `/earnings`.
4. **Errors.**
   - A month that is a draft, that has no row for this teacher, or that does not exist, and
     a malformed period, all answer the same 404, and the page shows "This month isn't
     available" with the back link. A teacher cannot tell a draft from nothing.
   - A load failure shows an error with a retry, as the list does today.
   - A non-teacher gets 403 `permission_denied` from both endpoints; the page shows the
     existing *Earnings are for teachers* state and makes no request; the nav hides the entry.

## Data model delta

None. No migration. Reads `TeacherEarning`, `TeacherPayout`, `PayoutLine`, `PayoutAdjustment`
and `PayoutRun` as they are.

**Personal data (ADR-0023).**

- *What:* nothing new is stored. Newly **shown**, to the teacher themself only: their own
  ledger lines (session start, basis, amount), their own adjustments with the staff-written
  reason, their current rate, and the **name of the student of each session they taught**
  (the student's `full_name`, already shown to that teacher on their schedule). The lines,
  reasons and rate are already in their data export (`billing.earnings`,
  `billing.payouts`; adjustment reasons per `pay-payout-runs` Q7); the student's name is
  not stored in billing and is not added to that export (Module boundaries).
- *Why:* so a teacher can check what they are paid for (Flow 8).
- *How long:* unchanged, the statutory period (`dec-retention-new-domains`).
- *Who sees it:* the teacher. A line names a student only when that teacher taught the
  session; no response carries a staff name, a session id, a student id or another teacher's
  data. Registry: no change.

## API delta

Two routes under `/api/v1/billing/` (ADR-0029), next to `me/payouts/`. Both need a teacher
profile, as `MyPayoutsView` does: otherwise 403 `permission_denied`. GET only, so no CSRF
surface. Money is integer minor units; a **line's `amount_minor` is signed** (a reversal is
negative), so the client never does the sign.

A line, in both responses:

```
{ "id": 41, "basis": "held" | "student_absent" | "late_cancellation" | "teacher_absent_reversal",
  "lesson_starts_at": "...Z", "amount_minor": 800 | -800 | null, "currency": "usd" | null,
  "student_name": "..." | null }
```

`student_name` is the student's `full_name`, as the teacher's schedule and lesson cards
already show it, and `null` when the lesson row is gone or the name is blank (an erased
account). It is resolved at read time through a port (Module boundaries), only for sessions
whose assignment names **this** teacher, so another teacher's lesson never yields a name.

| Method and path | Returns |
| --- | --- |
| `GET me/earnings/` | `{ currency, current_rate, total_minor, line_count, unpriced_count, truncated, lines[] }`; `current_rate` is `{ amount_minor, currency, effective_from }` for the rate in effect now (the latest with `effective_from` not after now), or `null` when there is none: every line of this teacher not held by an approved or paid run. `total_minor` sums the priced lines, signed; `lines` is the newest 200 by `lesson_starts_at`, then `id`. |
| `GET me/payouts/<period>/` | `{ period, status, approved_at, paid_at, currency, lines_minor, adjustments_minor, net_minor, payable_minor, lines[], adjustments[] }` for this teacher's row in an approved or paid run. `adjustments[]`: `{ kind, amount_minor, reason, carried_from_period, created_at }`. 404 `not_found` otherwise (see flow 4). |

`me/payouts/` is unchanged, so a dashboard bundle from before this release keeps working
through the blue-green window.

Services, re-exported from `kaleem.billing.services`, implemented in `billing/payouts.py`
beside `teacher_payouts`: `teacher_unpaid_earnings(teacher)` (which also returns the current
rate, read through `earnings.current_teacher_rate(teacher_id, at)`, a new small read beside
`set_teacher_rate`) and `teacher_payout_month(teacher, period)`. Each is a fixed number of
queries whatever the line count (asserted); the student names are one more query, however
many lines.

## Frontend

In `src/features/billing/payouts/` and the existing lazy `payouts` namespace.

- **Route.** `routes/_authed/earnings.tsx` becomes `routes/_authed/earnings.{-$period}.tsx`,
  one route for the list and a month, the pattern `staff/payouts.{-$id}.tsx` set to keep
  initial JS down. A new `-pages/EarningsRoutePage.tsx` reads the param and renders
  `EarningsPage` or `EarningsMonthPage`. Teacher only, by the same `me.profiles` check the
  page has today; the server's 403 is the control.
- **API and queries.** `payoutsApi.myEarnings()` and `payoutsApi.myPayoutMonth(period)`, each
  parsed by a zod schema; `useMyEarnings`, `useMyPayoutMonth(period)` (no retry on 404).
- **Components.** `EarningLineList` (shared by both pages; each row a `<li>`, the student's name when
  present, basis as text, amount with `formatMinor`, date with the viewer's zone),
  `EarningRate` (the rate line, with its not-set state), `UnpaidEarningsCard`, the month
  page. States: loading, empty, error, not found, list. Month rows on `/earnings` become links
  with an accessible name "Open <month>".
- **Text.** New keys under `payouts.earnings.*` in `en` and `ar`. Copy says "session" for the
  live call (`dec-cur-terminology`). The Arabic is a draft (`hg-arabic-review`, owed).
- **Formatting, a11y.** Money with `Intl.NumberFormat` in the UI language; full RTL; tokens
  only; amounts in a `tabular-nums` column; touch targets at least 24x24.
- **Bundle.** Initial JS grows by at most **+300 bytes** (the route-table entry changes
  shape; pages, components and text are lazy). Measured with `check-bundle-budget.mjs` before
  and after and reported at hand-back.

## Module boundaries

- **billing** owns both endpoints and services. It calls `identity.services`
  (`get_teacher_profile`), already allowed. No import contract changes.
- **The student's name crosses the boundary through a platform port, not an import.** Billing
  may not import scheduling (ADR-0066) and the ledger names no student: that stays true, the
  name is never stored or copied. The precedent is `kaleem.platform.teaching` (ADR-0049): a
  new port `kaleem.platform.session_students` holds one registered function,
  `student_names(teacher_id, session_ids) -> {session_id: full_name}`. `scheduling`
  registers its provider from `SchedulingConfig.ready()` (scheduling already calls
  `billing.services`; that edge is unchanged); billing calls the port and imports nothing
  from scheduling. The provider answers one query, only for sessions whose assignment names
  that teacher, and omits a blank name. No provider registered raises `ImproperlyConfigured`
  (a wiring fault is never an empty answer), as `teaching` does. **No import-linter contract
  changes.** Decision recorded here; it follows ADR-0049 and is not a new principle.
- **The personal-data export is unchanged.** Billing's earnings export is the teacher's own
  stored rows and carries no session reference and nothing about a student, and
  scheduling's export deliberately names the other person by id only, "a teacher's file must
  not carry that child's identity out of kaleem". The name is shown on screen to the
  teacher who taught the lesson, it is not stored in billing, and the export hook does not
  cover that read.
- No events, no beat task, no settings change.

## Out of scope

- Any write: disputes, comments on a line, or asking staff about an adjustment.
- A rate history, a future-dated rate, or what a rate was on a past line (each line shows
  what it paid; Open question 4 shows only the rate in effect now).
- A link from a line to its session or the student's profile (the name is plain text).
- Draft totals and draft adjustments (`pay-payout-runs` Q4).
- Statements and the PDF (`pay-statement-pdf`); an earnings figure on Home
  (`ana-teacher-dashboard` left it here; not added in this unit).
- Paid notifications (`ntf-billing-notifications`).

## Test plan

**Services** (`billing/tests/test_teacher_earnings.py`):

- Unpaid: an unclaimed line and a line in a **draft** run are listed; a line in an approved
  run and one in a paid run are not; another teacher's lines never are.
- Signs and totals: a reversal is negative; the total sums priced lines only; an unpriced line
  is listed with null amount and counted in `unpriced_count`.
- The cap: 201 lines list 200, newest first, `truncated` true, and the total and counts still
  cover 201. Ties on `lesson_starts_at` order by `id`.
- Names and rate: a line carries the student's name when this teacher taught the session;
  another teacher's session id yields `null` (the port is asked for sessions the teacher did
  not teach); a blank name and a deleted session yield `null`; the names cost one query at 1
  and at 50 lines. `current_rate` is the latest rate not after now, ignores a future-dated
  one, and is `null` with none. The port: no provider raises, a different provider
  re-registered raises, the same one twice is a no-op, and scheduling's provider is
  registered at startup.
- Month: an approved and a paid month return their lines (session order), adjustments
  (manual with reason, carry-forward with its source month, no author field), and the stored
  totals; a negative net returns `payable_minor` 0.
- Month refusals, all `not_found`: a draft month, a month where the teacher has no row, an
  unknown month, a malformed period (`2026-13`, `abc`).
- Query counts are constant across 1 and 50 lines.

**API** (`billing/tests/test_teacher_earnings_api.py`): 401 anonymous; 403
`permission_denied` for a parent, a student and staff with no teacher profile; the response
keys are exactly the listed ones (no `session_id`, `student_id`, `teacher_id`, `created_by`, and no name but `student_name`); a 404
body carries `error_code`.

**Port** (`platform/tests/test_session_students.py`, `scheduling/tests/test_session_students_provider.py`): as above, and the provider returns the student's name only for the
asking teacher's own sessions, in one query.

**Seeds** (`billing/tests/test_seed_e2e_earnings.py`, `scheduling/tests/test_seed_e2e_earnings_lessons.py`): the state below, converges on a re-run,
refuses `DEBUG=False`, and the stored totals equal what the lines and adjustment sum to.

**Dashboard** (vitest): schemas reject a renamed field; each page's states (loading, empty,
error, not found, list, truncated note, unpriced line, negative line, negative net, a line
with and without a student's name, the rate line with a rate and with *not set yet*, never a
zero); the month
link's accessible name; RTL render; jsdom axe on both pages; no request for a non-teacher.

**e2e** (`dashboard/e2e/earnings.spec.ts`, serial, budget 30 s). A new teacher
`e2e.earnings@kaleem.test` and a new student `e2e.earnings.student@kaleem.test` (name "E2E
Earnings Student", both in `seed_e2e`), and two new seeds appended to `config/e2e_seeds.txt`
in this order:

- `seed_e2e_earnings` (billing): a fixture rate from 2020; two **held** lines in a month 36
  months back under reserved session ids (`9_100_000_001` and `9_100_000_002`), and a **paid**
  run for that month holding them plus one manual adjustment with a fixture reason, totals set
  as the service would. The paid run is written with the models (it cannot be prepared while
  `seed_e2e_payouts`' draft is open) and is earlier than that draft, so the payout flows are
  unaffected. It first removes the teacher's earlier lines, run and rate, so it converges.
- `seed_e2e_earnings_lessons` (scheduling, because only scheduling may create sessions and
  read the student): gives the teacher that student, a weekly time and the dev subscription's
  four lessons; puts two sessions **with the reserved ids above** in the same old month under
  the teacher's assignment (so the paid month's lines resolve to the student's name); and
  closes the other two lessons through the real services, one **held** 2 days ago and one
  **student absent** 1 day ago, which writes the two unpaid lines at the fixture rate. The
  current lines start after the payout draft's month, so no run claims them.

A seed test pins the reserved ids across the two files (a top-level test, the only place
both modules may be read together) and asserts no fixture line is eligible for a run on the
payout fixture month.

1. **Lines persist.** The teacher opens Earnings from the nav; the rate line shows the fixture
   rate; *Not yet paid* lists exactly the two lines with the student's name, their labels and
   the total; opens the fixture month; sees both sessions with the student's name, the
   adjustment with its reason and the paid amount; reloads and sees the same; the back link
   returns to `/earnings`.
2. **Refused, a month that is not theirs, and a rate that is not set.** A parent's real session
   gets 403 `permission_denied` from both endpoints (`page.request`), and `/earnings` shows the
   teachers-only state with no Earnings nav link. The teacher opening the payout seed's month
   (another teacher's draft or paid row, never theirs) gets "This month isn't available",
   paired with flow 1's positive: their own month opens. A **draft of the teacher's own** is
   backend-tested only, because the payout flows pay the only seeded draft while this spec may
   be running. The plain seeded `teacher` (no rate anywhere in the seeds) sees "Your rate: not
   set yet", never a zero.
3. **RTL.** The month page in Arabic at 320px, `dir=rtl`, no sideways scroll, real-browser axe
   in both themes asserting `color-contrast` ran.

`/earnings` as the new teacher joins `e2e/routes/billing.ts` (the populated state, beside the
existing `payoutPriced` entry); `/earnings/$period` goes in `NOT_SWEPT`, covered by flow 3.
Mutation checks: drop the approved/paid exclusion from the unpaid query (flow 1 red: four
lines); leave the student's name out of the payload (flow 1 red). Letting drafts through the
month query is mutation-checked in the backend suite (the draft test goes red).

**Owed, not blocking (owner standing decisions):** `hg-arabic-review` for the new copy; the
phone pass; the staging click-through after deploy.

## Open questions

Answered by the owner on 2026-12-15 (the spec is approved):

1. **Show lines not yet in an approved month?** **Yes**, as in flow 1, with the label that the
   total is final only once staff approve. This narrows `pay-payout-runs` Q4 ("no drafts, no
   line detail"): ledger lines are append-only facts, so showing them shows nothing that can be
   taken back, except a reversal, which then appears as its own negative line. Draft totals
   and draft adjustments stay hidden.
2. **Show adjustment reasons to the teacher?** **Yes**, the reason staff wrote, never their
   name. It is already in the teacher's export (Q7).
3. **Name the student on a line?** **Yes** (differs from the recommendation). The student's
   display name, as the teacher's other views show it, on every line, served only to the
   teacher who taught the lesson. Implemented through the `platform.session_students` port
   so billing still imports nothing from scheduling (Module boundaries). It is not added to
   the personal-data export (see there for why).
4. **Show the teacher's current rate?** **Yes** (differs from the recommendation). A "Your
   rate" line on `/earnings`, from the rate in effect now, with a "not set yet" state, never a
   zero; each line still shows what it paid.

**Owed, not blocking:** `hg-arabic-review` for the new copy, including the rate and name
wording; the phone pass; the staging click-through after deploy; the owner's call on whether
a student's name on a money screen needs the legal pass, which is deferred with the rest.
