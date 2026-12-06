---
name: pay-payout-runs
phase: v1 (wave 4, billing stream)
modules: [billing, admin]
status: approved
created: 2026-11-22
closed: null
---

## Goal

Turn the earnings ledger into money paid, once a month, with a record of who did what. The
product spec's Flow 8 says that at the end of each month staff open the payroll, see each
teacher's lessons and the amount owed, and mark it processed; teachers see their own summary.
Today the ledger (`pay-earnings-ledger`, ADR-0066) records a line per lesson that earns, and
`sched-teacher-no-show` adds a reversing line when staff uphold a teacher no-show. Nothing sums
those lines, nothing says a line has been paid, and nothing prices an unpriced line.

This unit adds a **payout run**: a monthly draft that staff refresh, adjust and approve, then
mark paid. A paid run can never change. Every action is written to an append-only audit trail.
A teacher sees their approved and paid months.

Money moves **outside kaleem** in this unit. Staff pay teachers through whatever channel they
use today and then mark the run paid. Automatic transfer (Stripe Connect or a bank file) is
**not configured**. It is deferred to the setup-and-deployment step (row 9 of
`_ops/programme/setup-and-deployment-checklist.md`). The screen says so; it does not block.

Implements Flow 8, BR-05, BR-07 and BR-13. It needs two decisions, `dec-pay-schedule` and
`dec-pay-bank-details`; the answers this spec recommends are in **Open questions**. This spec
touches money, so the owner approves it (`dec-spec-approval`). No real rate or amount appears
here, in the plan, the code or the tests.

Read for this spec: backend `origin/main` 64447c5 (ledger merged, #100), dashboard
`origin/main` 756146c (staff shell and code splitting merged), and the
`sched-teacher-no-show` backend branch at 9af2f65 (reversal lines, `billing/0009`, not merged
yet).

## User flow

### Staff (`/staff/payouts`)

1. **Prepare a run.** Staff pick a month that has ended and press *Prepare run*. kaleem
   creates a **draft** for that month and fills it (step 2). Refused when:
   - the month has not ended (`payout_period_not_ended`);
   - the month already has a run (`payout_run_exists`);
   - another run is still a draft or approved (`payout_run_open`), so only one run is open at
     a time;
   - the month is earlier than the latest run's month (`payout_period_before_latest`).
   A nightly job does the same for the month just ended if no run exists yet, and refreshes
   any open draft (Part 2 of the plan).
2. **What a run contains.** Every earning line that no run has claimed yet and whose lesson
   **started before the end of the month**. This rule handles three cases with no extra
   logic:
   - a lesson closed out late, after its month's run was approved, falls into the next run;
   - a reversal copies its original's lesson start, so a reversal of a line paid last month
     lands in the next run and is subtracted there;
   - each line is in one run only, enforced by the database.
   Lines are grouped per teacher. A teacher's **net** is their original lines, minus their
   reversals, plus or minus adjustments.
3. **Refresh.** *Refresh* claims any newly eligible lines and prices any unpriced line it can
   (step 5). The page shows, per teacher: name, lesson count, unpriced count, adjustments and
   net. It also shows the run total.
4. **Adjust.** Staff add an adjustment for a teacher: a signed amount (not zero) and a
   required reason of up to 500 characters. They can remove an adjustment while the run is a
   draft. A teacher with no lines can get an adjustment; that adds them to the run.
5. **Price an unpriced line.** A line written with no rate in effect blocks approval
   (ADR-0066 §4). The teacher's row shows *Set rate*. Staff enter an amount and an
   effective-from instant, which calls `set_teacher_rate`. Refresh then fills each unpriced
   line with the rate in effect when its lesson started. A reversal takes its original's
   price. This is the **only** write to an existing ledger line. It fills a blank, once. It is
   a conditional update on `rate IS NULL`, so a priced line is never changed.
6. **Approve.** *Approve* opens a confirmation showing the total and the teacher count, and
   sends the run's `revision`. Refused when:
   - any line in the run is unpriced (`payout_unpriced_lines`, with the count);
   - the settle window has not passed (`payout_period_not_settled`). The window is 7 days
     after the month ends, so every close-out and every no-show report for the month is in;
   - the run changed since staff loaded it, or new eligible lines exist
     (`payout_run_stale`: "Refresh and review again").
   An approved run is frozen. Nothing can be added, removed or priced.
7. **Mark paid.** After paying outside kaleem, staff press *Mark paid* and confirm. The run
   becomes **paid**. It is immutable from then on. Every write is refused with
   `payout_run_locked`. Marking a draft paid is refused with `payout_not_approved`.
8. **Negative net.** If reversals outweigh a teacher's earnings, their row pays 0. The
   negative balance becomes an automatic `carry_forward` adjustment on their row in the next
   run (recommended in Q5).
9. **Audit trail.** The run page lists every action, newest first: who did it, when, and
   what it was (created, refreshed with counts, adjustment added or removed, rate set,
   approved, marked paid). Rows are append-only.

Non-staff get 403 from every staff endpoint, and the route guard sends them home.

### Teacher (`/earnings`)

10. A teacher sees one row per **approved or paid** month: the month, the status (*Approved,
    payment on its way* or *Paid* with the date), and the amount. Drafts are never shown,
    because they can still change. Line detail, statements and payout history beyond this
    list are `pay-earnings-dashboard` and `pay-statement-pdf`, which extend this page. A
    teacher with no approved runs sees an empty state. Non-teachers get 403 from the API, and
    the nav entry is not shown to them.

## Data model delta

Migration `billing/0010` (number from the conductor). It depends on `sched-teacher-no-show`'s
`billing/0009`, because netting reads `TeacherEarning.reverses`. **This unit is built after
`sched-teacher-no-show` merges.** The migration is additive: five new tables, and no existing
table changes. The previous release neither reads nor writes them, so the blue-green window is
safe.

```
PayoutRun 1──* TeacherPayout 1──* PayoutLine *──1 TeacherEarning (UNIQUE: one run per line)
    │                 └──────* PayoutAdjustment
    └──* PayoutRunEvent (append-only audit)

PayoutRun        period_start date (first of month, UTC) UNIQUE; status draft|approved|paid;
                 revision int; created_at; approved_at null; paid_at null
TeacherPayout    run FK CASCADE; teacher FK User PROTECT; lines_minor bigint; adjustments_minor
                 bigint; net_minor bigint (may be negative); payable_minor bigint (>= 0);
                 currency char(3); UNIQUE (run, teacher)
PayoutLine       payout FK CASCADE; earning FK TeacherEarning PROTECT, UNIQUE
PayoutAdjustment payout FK CASCADE; kind manual|carry_forward; amount_minor bigint (CHECK <> 0);
                 reason text (<= 500); carried_from FK TeacherPayout null, UNIQUE where set;
                 created_by FK User PROTECT null (null = system); created_at
PayoutRunEvent   run FK PROTECT; action; actor FK User PROTECT null (null = nightly job);
                 at; detail JSON (counts and ids only, never free text)
```

- A paid run is never deleted. CASCADE exists only for drafts, which the service never
  deletes either. The FKs from lines and events to the ledger and users are PROTECT.
- Totals on `TeacherPayout` are recomputed on every draft write and frozen at approval.
  Priced ledger lines never change, so a frozen total stays true.
- Currency is always `TEACHER_PAY_CURRENCY` (USD, `dec-pay-rate-currency`).

**Personal data (ADR-0023).**

- *What:* each teacher's monthly payout totals and adjustments (with staff-written reasons),
  and which staff member performed each run action. This is financial personal data about
  teachers, plus a record of staff actions.
- *Why:* to pay teachers and to show who approved and paid what (Flow 8).
- *How long:* the statutory accounting period, the same as the ledger
  (`dec-retention-new-domains`). The number of years waits for the accountant (programme
  gap); `lb-gdpr-retention-jobs` purges on it.
- *Who sees it:* staff see every run. A teacher sees their own approved and paid totals, and
  their export. Students and parents never see it.

**Registry.**

- New entry `billing.payouts` covers `TeacherPayout`, `PayoutLine`, `PayoutAdjustment` and
  `PayoutRunEvent`.
  - *Export:* a teacher's own payouts (month, status, totals, paid date) and adjustments
    (amount, kind, reason, date, without the staff author). A staff user's own run actions
    (action, month, instant).
  - *Erase:* a no-op. The rows hold no name or email and are kept for the statutory period.
- `PayoutRun` goes in `NOT_PERSONAL`: a month and a status, linked to no person.
- The `billing.earnings` erase hook gains the refusal its docstring promised. It raises
  `EarningsUnpaidError` (`earnings_unpaid`, 409) while the teacher has a ledger line that is
  not in a **paid** run. That rolls back the whole erasure.

## API delta

All routes are under `/api/v1/billing/` (ADR-0029). Staff routes use `IsStaff`, and teacher
routes need a teacher profile. Errors carry `error_code`. Messages go through gettext, with
Arabic entries in `billing/locale/ar`.

| Method and path | Body | Returns |
| --- | --- | --- |
| `GET staff/payout-runs/` | | runs, newest first: `id, period ("YYYY-MM"), status, revision, teacher_count, total_payable_minor, currency, created_at, approved_at, paid_at` |
| `POST staff/payout-runs/` | `{period}` | 201, the run detail |
| `GET staff/payout-runs/<id>/` | | the summary, plus `approvable_from`, `unpriced_count`, `transfer: "not_configured"`, `payouts[]` (`teacher_id, teacher_name, teacher_email, line_count, unpriced_count, lines_minor, adjustments[], net_minor, payable_minor`), `events[]` (`action, actor_name, at, detail`) |
| `POST staff/payout-runs/<id>/refresh/` | | the detail |
| `POST staff/payout-runs/<id>/adjustments/` | `{teacher_id, amount_minor, reason}` | 201, the detail |
| `DELETE staff/payout-runs/<id>/adjustments/<adj_id>/` | | the detail; `carry_forward` adjustments cannot be removed |
| `POST staff/payout-runs/<id>/rates/` | `{teacher_id, amount_minor, effective_from}` | 201, the detail (refreshed); audited on the run |
| `POST staff/payout-runs/<id>/approve/` | `{revision}` | the detail |
| `POST staff/payout-runs/<id>/mark-paid/` | `{revision}` | the detail |
| `GET me/payouts/` | | the teacher's approved or paid rows: `period, status, payable_minor, currency, approved_at, paid_at` |

Status codes:

- 400 `validation_error` with `field`: a bad period, an amount of 0 or out of range, a blank
  or over-long reason, an unknown teacher, or a rate refusal from `set_teacher_rate`.
- 404: an unknown run or adjustment.
- 409: the conflicts named in the user flow, plus `payout_run_locked`.

Service names in `kaleem.billing.services`, implemented in a new `billing/payouts.py`:

- `prepare_payout_run`
- `refresh_payout_run`
- `add_payout_adjustment` and `remove_payout_adjustment`
- `set_rate_for_run`
- `approve_payout_run` and `mark_payout_run_paid`
- `list_payout_runs` and `get_payout_run`
- `teacher_payouts`
- `prepare_due_payout_runs`, for the nightly job

`earnings.py` gains `price_unpriced_lines(teacher_ids)`.

## Frontend

Feature code lives in `src/features/billing/payouts/`. Staff routes nest under the existing
`/_authed/staff` guard.

- **`/staff/payouts`** (staff): a table of runs, and *Prepare run* with a month picker
  offering only allowed months. States: loading, empty ("No payout runs yet"), error, list.
  It is linked from the Staff home page, so no nav entry is added.
- **`/staff/payouts/$runId`** (staff):
  - the status badge, the total, and "Automatic transfer: not configured";
  - per-teacher rows, with *Set rate* on each row that has unpriced lines;
  - the adjustment and rate dialogs;
  - *Refresh*, *Approve* and *Mark paid*, each with a confirmation dialog;
  - the activity list.
  Approve is disabled with its reason shown while lines are unpriced or the settle date has
  not passed. Every refusal from the server is shown with its translated message. A paid run
  shows no controls.
- **`/earnings`** (teacher): the monthly list from `GET me/payouts/`, with loading, empty,
  error and list states. A new nav entry *Earnings* is shown with `requires: "teacher"`.
  `pay-earnings-dashboard` extends this page later.
- **Text:** a new lazy namespace `payouts` (`locales/{en,ar}/payouts.json`, registered in
  `i18n-namespaces.ts`, loaded by both routes). Only the nav label goes in `common.json`.
- **Formatting:** money with `Intl.NumberFormat` in the UI language. Months and dates in the
  viewer's timezone. Full RTL. Styles from tokens only.
- **Bundle:** at most **+1,000 bytes of initial JS** (the owner's budget for this unit). The
  pages, dialogs and namespace are lazy. Initial JS grows only by the route-tree entries, the
  nav item and its label. Before and after are measured with `check-bundle-budget.mjs` and
  reported at hand-back. If the new icon pushes the total over budget, the nav item reuses an
  icon the entry chunk already imports.

## Module boundaries

- **billing** owns runs, adjustments, pricing and the audit trail.
- billing calls `identity.services` (`get_users`, `get_teacher_profile`), which is already
  allowed. It does not import scheduling.
- The 7-day settle window is a billing constant (`PAYOUT_SETTLE_DAYS`). A cross-module test
  in `backend/tests/` asserts it is at least scheduling's `CLOSE_OUT_WINDOW`, so the two
  cannot drift apart silently.
- **Import contracts:** no change.
- **Events:** none published. Notifying a teacher that they were paid is
  `ntf-billing-notifications`.
- **Beat:** a new task `kaleem.billing.tasks.prepare_payout_runs` ships in Part 1. Its
  `CELERY_BEAT_SCHEDULE` entry in `config/settings/base.py` ships in Part 2, one release
  later (blue-green rule), at a time slot the conductor allocates. It is idempotent under
  double dispatch: the run's period is unique, and the run row is locked during a refresh.

## Out of scope

- Automatic transfer (Stripe Connect or a bank file), bank details, and payout
  credentials: deferred, shown as "not configured" (checklist row 9).
- A per-teacher "paid" mark, reopening an approved run, and a payment reference field.
- Line-level teacher views, statements and the PDF: `pay-earnings-dashboard` and
  `pay-statement-pdf`.
- Paid notifications: `ntf-billing-notifications`.
- A rate history screen outside a run. Rates are set from a run's unpriced rows, or with the
  existing command.
- Tax and withholding (`hg-pay-tax-review`, with the statement).

## Test plan

**Services** (`billing/tests/test_payouts.py`):

- What a run claims:
  - a line whose lesson starts exactly at the month end is excluded; one second before is
    included;
  - an earlier month's unclaimed line is claimed;
  - a line claimed by another run is not;
  - a reversal of a line paid last month is claimed and subtracted.
- Net arithmetic: originals minus reversals, plus adjustments. A negative net pays 0 and
  carries forward exactly once, into the next run, as an adjustment that cannot be removed.
- Every refusal code in the user flow, each at its edge:
  - the settle window: approval refused at month end + 7 days − 1 second, allowed at + 7 days;
  - a revision mismatch;
  - a new eligible line arriving after the last refresh.
- Pricing:
  - fills an original from the rate at lesson start, and a reversal from its original;
  - never changes a priced line (asserted on the row, and mutation-checked by dropping the
    `rate IS NULL` condition);
  - with no rate yet, leaves the line unpriced.
- Locks: an approved or paid run refuses every write. A paid run's totals never change when
  later lines arrive.
- Audit: each action writes exactly one event, with its actor; a nightly-job action has a
  null actor.
- Concurrency: two `prepare_due_payout_runs` calls create one run (`transaction=True`).

**Models** (`test_payouts_models.py`): the constraints hold without the service:

- a line cannot be in two runs;
- an adjustment cannot be zero;
- `UNIQUE (run, teacher)` and `UNIQUE carried_from` hold.

**API** (`test_payouts_api.py`):

- every route answers 403 for a non-staff user and 401 for an anonymous one;
- `me/payouts/` answers 403 for a non-teacher and never shows a draft;
- every error carries its `error_code`, and its message has an Arabic translation;
- CSRF is enforced on the POSTs.

**Personal data:**

- the registry helpers pass for `billing.payouts`;
- the export is the user's own rows, without the staff author;
- erasure is refused while a line is unpaid, and allowed once the run is paid;
- the coverage guard lists `PayoutRun` in `NOT_PERSONAL`.

**Dashboard:** component tests for each state and every refusal message; RTL rendering; jsdom
axe on both pages; a route test that the guard redirects non-staff and the nav hides
*Earnings* from non-teachers.

**e2e** (`e2e/payouts.spec.ts`, seed `seed_e2e_payouts`). The seed gives its own teachers
lines in a month 24 months back, so no other seed's lines fall into the run:

1. **Unpriced line, set a rate, approve, mark paid, teacher sees paid.** Staff open the seeded
   draft. Approve is blocked, showing one unpriced line. Staff set the rate and refresh, and
   the count is 0. The net reflects one reversal. Staff approve, then mark paid. After a
   reload the run shows *Paid* and no controls. The priced teacher signs in, and `/earnings`
   shows the month *Paid* with the amount.
2. **A refusal both ways.** A teacher on `/staff/payouts` is sent home, and the API answers
   403. A staff user with no teacher profile does not see *Earnings*.
3. **Arabic sweep:** `/staff/payouts`, the run page and `/earnings` are added to
   `e2e/routes/billing.ts`.

Time budget: 45 s for the file. The flows are serial: flow 1 mutates the run.

## Open questions

**Answered 2026-11-22.** The owner approved this spec and answered all seven questions as
recommended below. That settles `dec-pay-schedule` (Q1) and `dec-pay-bank-details` (Q6). The
recommendations are kept as the record of what was decided.

1. Q1: calendar months in UTC; approval from the 8th of the next month (the settle window is
   7 days, equal to scheduling's `CLOSE_OUT_WINDOW`, and a cross-module test keeps them
   equal); staff aim to pay by the 10th; anything later rolls into the next run.
2. Q2: no minimum payout.
3. Q3: any staff user may do each step, and one person may prepare, approve and mark paid;
   every step is recorded with its actor.
4. Q4: teachers see approved and paid months only (status and amount) on a new `/earnings`
   page: no drafts, no line detail, no adjustment reasons, no notification.
5. Q5: a negative net pays 0 and carries forward as an automatic adjustment; never asked back.
6. Q6: kaleem stores no bank details; automatic transfer shows "not configured" (checklist
   row 9).
7. Q7: staff adjustments, positive or negative, with a required reason, kept as an
   accounting record and included in the teacher's data export.

The questions as first put:

1. **Run cadence (`dec-pay-schedule`).** Recommended: calendar months in UTC. A lesson counts
   in the month it **started**. A run can be approved from the **8th** of the next month, and
   staff aim to pay by the 10th.
   - The programme's recommended option says a 5-day dispute window. That is shorter than the
     7-day close-out and no-show report window in the code (`CLOSE_OUT_WINDOW`), so it would
     approve a month whose last lessons can still be closed out or reported.
   - Anything that arrives after approval goes into the next month's run.
2. **Minimum payout.** Recommended: none. Any positive balance is paid that month.
   - The alternative is a threshold below which the balance carries forward. That only matters
     once transfers cost money per payment, which is deferred.
3. **Who approves and who marks paid.** Recommended: any staff user can do each step, and the
   same person may prepare, approve and mark paid, because staff is one person today. Every
   step is recorded with its actor.
   - The alternative is a four-eyes rule: the approver must differ from whoever last changed
     the draft.
4. **What a teacher sees.** Recommended:
   - approved and paid months only, never drafts, with status and amount, on a new teacher
     page *Earnings*;
   - no adjustment reasons and no line detail yet (those come with `pay-earnings-dashboard`);
   - no notification in this unit.
5. **Negative balance.** Recommended: when reversals outweigh earnings, pay 0 and carry the
   negative balance into the next month as an automatic adjustment. A teacher is never asked
   to pay money back through kaleem.
6. **Bank details (`dec-pay-bank-details`).** Recommended: kaleem stores no bank details.
   - Staff pay through their own channel and then mark the run paid.
   - Automatic transfer is "not configured" until the setup step, where Stripe Connect would
     hold the details instead of kaleem (checklist row 9).
7. **Adjustments.** Recommended: staff may add a positive or negative amount to any teacher's
   draft row, with a required reason. The reason is kept as an accounting record and appears
   in the teacher's data export.
