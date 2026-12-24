# billing — architecture

Stripe-backed monthly subscriptions and the single entitlement gate the rest of the
system checks before letting a user book a session. `billing` mirrors Stripe's state via
webhooks; it never decides pricing or payment logic itself — Stripe does, and `billing`
records what Stripe reports.

Spec: `docs/superpowers/specs/2026-07-09-billing-subscriptions-design.md` · Status:
shipped (Phase B, B1). Later: `docs/superpowers/specs/2026-10-19-lb-billing-state-gaps-design.md`
(paid-through, resume, dunning banner, price drift) and
`docs/superpowers/specs/2026-11-22-ntf-billing-notifications-design.md` (payer notices).

## Data model

```mermaid
erDiagram
    User ||--o| BillingCustomer : has
    User ||--o{ Subscription : "pays for (over time)"
    SubscriptionPlan ||--o{ Subscription : "sold as"
```

- **SubscriptionPlan** — admin-CRUD via Django admin. `plan_type` (`individual` |
  `family`), `sessions_per_cycle` (per-student for Individual, per-child for Family),
  `stripe_price_id` (the recurring Stripe Price — charge source of truth),
  `display_amount` (minor units) + `currency`, `is_active`. Display copy (name,
  description) is **not** stored here — the frontend supplies bilingual copy keyed on
  `plan_type`.
- **BillingCustomer** — `OneToOneField` `user` → `stripe_customer_id`. Created lazily on
  a user's first checkout (`_ensure_customer`), never eagerly.
- **Subscription** — many-over-time per user (`ForeignKey`, not `OneToOne` — a user can
  resubscribe after lapsing). `stripe_subscription_id` (unique), `status` (mirrors
  Stripe: `active` / `past_due` / `canceled` / `incomplete` / `incomplete_expired` /
  `unpaid`), `current_period_end` (nullable — see below), `cancel_at_period_end`,
  `last_event_at` (nullable — the provider timestamp of the newest event applied to the
  row). Indexed on `(user, status)`. At most one row is *live* per user, enforced by a
  partial `UniqueConstraint` (`unique_live_subscription_per_user`, on `user` where
  `status IN ('active', 'past_due', 'unpaid', 'incomplete')`) **and** by a pre-write check in
  `services`. The
  service check alone is not enough: `create_checkout`'s guard is a TOCTOU read, so two
  browser tabs both completing checkout would otherwise produce two live rows — and the
  second would bill monthly while being invisible in the UI, which only ever shows and
  cancels the newest live row.
- **StripeEventLog** — `stripe_event_id` (unique), `event_type`, `received_at`,
  `processed_at` (nullable). The idempotency ledger: a webhook whose event id is already
  present and processed is a no-op (`billing/services.py:160-173`).

`current_period_end` is nullable because `checkout.session.completed` activates a
subscription with `status=active` before Stripe has reported a period end; the follow-up
`customer.subscription.updated` / `invoice.paid` events fill it in. Entitlement treats a
bare `active` status as paid-through regardless, so there is no coverage gap during that
window.

## Public service API (`billing/services.py`)

All inter-module and API-layer access goes through here.

| Function | Signature | Purpose |
| --- | --- | --- |
| `list_active_plans` | `() -> QuerySet[SubscriptionPlan]` | Active plans, `id` order. |
| `create_checkout` | `(user, plan_id: int) -> str` | Validates buyer role fits the plan and that they have no current subscription, ensures a `BillingCustomer`, returns a Stripe-hosted checkout URL. |
| `get_current_subscription` | `(user) -> Subscription \| None` | The user's live subscription or, failing that, a `canceled` one still inside its paid period (see below). |
| `cancel_subscription` | `(user) -> Subscription` | Sets `cancel_at_period_end` via the provider and locally. Acts only on a *live* row: `NotFoundError` if there is none (a paid-through `canceled` row has nothing left upstream to cancel). |
| `resume_subscription` | `(user) -> Subscription` | Takes back a cancel-at-period-end that has not taken effect: clears the flag via the provider and locally. `NotFoundError` with no live row; `ValidationError` ("Your subscription is not set to cancel.") when the row is not flagged or is not `active`/`past_due`. |
| `detect_price_drift` | `() -> None` | Nightly, inside `tasks.reconcile_subscriptions`: records a `price_drift` incident per active plan whose Stripe Price disagrees with `display_amount`/`currency`, is archived, or is missing. Flags, never repairs. |
| `handle_webhook` | `(payload: bytes, signature: str) -> None` | Verifies the signature, de-duplicates via `StripeEventLog`, applies the event. Raises `ValidationError` on a bad signature. |
| `Capability` | `StrEnum` (`BOOK_SESSION`) | What a subscription entitles a user to. Only one member exists; the enum exists so call sites don't change when more are added. |
| `get_session_allowance` | `(user) -> tuple[int, datetime] \| None` | How many sessions this cycle (the plan's, plus the student's applied credits) and which cycle, identified by its end. Writes once per credit; see "Session credits". |
| `reverse_lesson_earning` | `(*, session_id, recorded_at) -> bool` | Reverses a lesson's earning line with a new line. See "Teacher rates and the earnings ledger". |
| `lesson_pay_states` | `(session_ids) -> dict[int, str]` | `earned`, `reversed` or `none` per lesson, one query. |
| `grant_session_credit` | `(*, student_id, source_session_id, after_cycle_end, granted_by_id) -> SessionCredit` | Owes a student one lesson, in the caller's transaction. See "Session credits". |
| `is_entitled_to` | `(user, capability: Capability) -> bool` | The entitlement gate other modules call. `capability` is currently unused (every capability resolves to the same subscription check) — kept for a stable signature. |
| `render_statement` | `(teacher, period, *, now=None) -> Statement(filename, content)` | A teacher's statement for one **paid** month as a PDF; any other month is the `NotFoundError` of the month page. See **The statement PDF**. |
| `count_open_incidents` | `() -> int` | How many `BillingIncident` rows are unresolved (`resolved_at` null), in one `COUNT`. A recurring incident is one row with a rising `occurrences`, so it counts once. Read by `analytics.get_admin_overview` for the staff overview; no row, no id, no personal data. |

Errors are typed (`platform.exceptions.NotFoundError` / `ValidationError` /
`PermissionDeniedError`), never bare `Exception`.

### Fixture subscriptions: `grant_dev_subscription`

Fixtures only (the e2e seeds and the staging pool seed). It manufactures a subscription with
no charge behind it, so it refuses unless one of two cases holds:

1. `settings.DEBUG` (local development and CI), as it always has; or
2. the deployment is staging (`staging_pool.is_staging()`, the host of `FRONTEND_URL`) **and**
   the user's address is a pool address (`pool.<unit>.<role>@pool.kaleem.test`,
   `staging_pool.is_pool_email`), added by ci-staging-pool-seed.

Production is refused for every address; staging is refused for every non-pool address. The
fixture row is unpaid and has no `BillingCustomer`, so the nightly Stripe reconciler never
sees it. Both refusals are tested and mutation-checked
(`billing/tests/test_entitlement.py::TestGrantDevSubscriptionOnStaging`).

### `LIVE_STATUSES` vs. entitlement — read this before touching either

Two different questions, two different answers, both deliberate:

- **`get_current_subscription`** is "which row is this user's *current* subscription": a
  row in `LIVE_STATUSES` (`active`, `past_due`, `unpaid`, `incomplete`) — still has a claim
  on them — or, when there is none, a `canceled` row still inside its paid period (the
  **paid-through** row). This is what the `/billing` UI shows and what `create_checkout`
  guards on. `past_due` counts as current because the user still has a subscription to
  see, manage, or have retried. `cancel_subscription` and
  `resume_subscription` use the *live* lookup only, never the paid-through fallback.
- **`is_entitled_to`** (via `_is_paid_through`) answers "can this user book a session
  right now" — `active` and `past_due` ⇒ yes (access continues while Stripe retries a failed
  renewal; hardening spec `2026-08-13-billing-hardening-design.md`, R8); `canceled` ⇒ yes only
  while `current_period_end` is still in the future (access continues through the paid month);
  every other status ⇒ no.

So an `unpaid` or `incomplete` subscription is "current" (shows up in `/billing`) and "not
entitled" (can't book), and a paid-through `canceled` row is entitled but not live. Don't unify
these into one status set — that's the whole point of having two separate checks.

### Paid-through, resume and what "current" means

A subscription cancelled immediately (in the Stripe portal, say) reads `canceled` while
the customer is still paid up. It used to be invisible to `get_current_subscription`, so
`/billing` showed the plan list and `create_checkout` sold a second, overlapping
subscription. Now `get_current_subscription` returns that row too (live row first), so:

- `GET me/subscription/` reports it as `current`; the dashboard shows "Active until
  {date}" and "Your subscription won't renew. You can choose a plan again after {date}.",
  with no plan list, no Cancel and no Resume.
- `POST checkout/` is refused with the usual 400 until `current_period_end` passes, when
  the row stops being current and the plan list returns. Entitlement is unchanged: it
  already ended at the same instant.
- **Resume** means one thing: undoing a *period-end* cancellation (`cancel_at_period_end`
  on a live `active`/`past_due` row). The provider cannot revive a subscription it has
  already cancelled, so a `canceled` row is not resumable.
- The cancel and resume idempotency keys carry the row's `updated_at`
  (`cancel:<sub>:<ts>` / `resume:<sub>:<ts>`): Stripe replays a cached response for a
  repeated key for 24 hours, so a key built from the subscription alone would answer a
  second cancel with the first one's response. A double click reads the same
  `updated_at` and still collapses into one call.

### Entitlement matrix

| Subscription status | `current_period_end` | Entitled? |
| --- | --- | --- |
| `active` | any (may be null right after checkout) | Yes |
| `canceled` | in the future | Yes (paid through) |
| `canceled` | in the past / null | No |
| `past_due` | any | Yes (while Stripe retries) |
| `incomplete` / `incomplete_expired` / `unpaid` | any | No |
| *(none — no subscription row)* | — | No |

**Family chaining:** a student with no qualifying subscription of their own is entitled
if **any** parent (`identity_services.get_parent_user_ids(user.id)`) holds a paid-through
subscription on a **Family** plan (`_has_paid_through(parent_id,
plan_type=SubscriptionPlan.PlanType.FAMILY)`). An Individual plan held by someone else
never chains.

## Teacher rates and the earnings ledger (`billing/earnings.py`)

What kaleem owes each teacher, lesson by lesson (ADR-0066). Re-exported from
`billing/services.py`.

```mermaid
erDiagram
    User ||--o{ TeacherRate : "is paid at"
    User ||--o{ TeacherEarning : "earns"
    TeacherRate ||--o{ TeacherEarning : "priced"
```

- **TeacherRate** — `teacher`, `amount_minor` (a fixed amount per 60-minute lesson, not
  hourly), `currency` (three lowercase letters; one currency for everyone), `effective_from`.
  Unique on `(teacher, effective_from)`, `amount_minor >= 1` at the database. Append-only: a
  correction is a new rate from a later instant. `PROTECT` on the teacher.
- **TeacherEarning** — one line per lesson that earns. `session_id` is a **plain integer, not
  a foreign key** (billing may not import scheduling; the ledger must outlive the session
  row). `basis` is `held`, `student_absent`, `late_cancellation` or the reversal basis
  `teacher_absent_reversal` (below);
  `lesson_starts_at` and `recorded_at` hold both instants. `rate`, `amount_minor` and
  `currency` are copied from the rate that priced the line and are **all null or all set**
  (a database `CHECK`): a null set is an *unpriced* line. No column names the student.
  Unique per session among **original** lines (`one_earning_per_session`, `WHERE reverses IS
  NULL`); `reverses` is a nullable self-FK, `PROTECT`, unique where set
  (`one_reversal_per_earning`), and `reversal_basis_matches` ties it to the basis in both
  directions.

| Function | Signature | Purpose |
| --- | --- | --- |
| `record_lesson_earning` | `(*, teacher_id, session_id, lesson_starts_at, basis, recorded_at) -> None` | Writes the line in the caller's transaction, at the rate in effect when the lesson **started**. `teacher_absent` writes nothing; an unknown basis raises `ValueError`; a second line for a session raises `IntegrityError` (inside a savepoint, so the caller's transaction stays usable if it catches). With no rate in effect the line is unpriced and `billing.earning_unpriced` is logged at WARNING. |
| `set_teacher_rate` | `(teacher, *, amount_minor, currency, effective_from) -> TeacherRate` | Refuses (`ValidationError` naming its field) an amount outside `1..2147483647`, a currency that is not three lowercase letters, a naive datetime, a currency different from the rates already set, and a second rate at the same instant. A user without a teacher profile is a `NotFoundError`. |

The owner enters rates with `manage.py set_teacher_rate --teacher <id> --amount-minor <n>
--currency <iso> --effective-from <ISO-8601 with offset>`, or from a payout run's page (see
**Monthly payout runs** below; ADR-0057 rules out the Django admin). Real amounts are entered
on the server and never committed.

**What earns** (`dec-lesson-outcomes`, the owner's answers of 2026-10-26): `held`,
`student_absent` and a family cancellation inside the 24-hour notice (the unit is spent) earn
the full rate; a teacher's cancellation, a cancellation 24 hours or more ahead and
`teacher_absent` earn nothing. A rebooked lesson earns once, when it is closed out: its source
was refunded.

**Where it is called from.** Scheduling calls `record_lesson_earning` from `booking._close_out`
step 6 and from `booking._apply_cancellation` when `consumes_quota` is set (which includes
`end_slot` inside the notice period). Both are inside the caller's `atomic()`, so a failure
rolls the close-out or cancellation back. The close-out matrix
(`scheduling/tests/test_close_out_matrix.py`) carries the `earning` column.

**Reversals** (`sched-teacher-no-show`, `billing/0009`). When staff uphold a report that the
teacher did not come, a lesson already paid as `held` or `student_absent` is reversed by a NEW
line, never an edit or a delete (ADR-0066). `reverse_lesson_earning(*, session_id,
recorded_at) -> bool` writes it in the caller's transaction: `basis =
teacher_absent_reversal`, `reverses` naming the line, and the same teacher, session, lesson
start, rate, amount and currency. **The amount stays positive and the direction is the
`reverses` link.** It returns False when there was no line (the lesson was never closed out)
or the line is already reversed. `record_lesson_earning` can never write a reversal
(`PAYING_BASES` excludes the basis). `lesson_pay_states(session_ids) -> {id: "earned" |
"reversed" | "none"}` is one query, for the staff screen.

**For `pay-payout-runs`: net the reversals.** A payout sums a teacher's original lines and
SUBTRACTS their reversal lines (`reverses IS NOT NULL`); the two share a session id, so group
by the original. A reversal of an unpriced line is unpriced. A line already paid out and then
reversed is a clawback that unit must decide how to recover. Corrections are always new
lines, never updates or deletes.

## Session credits (`SessionCredit`, `SessionCreditApplication`)

One lesson a student is owed after a teacher no-show whose remedy was "one extra lesson next
cycle" (`sched-teacher-no-show`, owner decision Q6). Granted by `grant_session_credit(*,
student_id, source_session_id, after_cycle_end, granted_by_id)`; `source_session_id` is a plain
integer (billing may not import scheduling) and unique, so one missed lesson grants one credit.

**A credit never lapses, and is applied exactly once.** It waits until the student has a paid
cycle that ends more than `CREDIT_MARGIN` (one day) after the cycle of the missed lesson
(`after_cycle_end`), however many months that is, and is then added to that cycle's allowance.
The one-day margin absorbs the one-second period-end rewrites `scheduling.services._consumed`
documents, so a lesson's own cycle never reads as "the next cycle". "Exactly once" is the
database's: `SessionCreditApplication.credit` has a unique key, so a second application of a
credit is refused even from a shell.

`get_session_allowance(user)` adds `applied credits` to the plan's `sessions_per_cycle`:

1. Every due, unapplied credit of that student gets an application row pinning it to this
   cycle's end, by `bulk_create(ignore_conflicts=True)` (`ON CONFLICT DO NOTHING`): two readers
   racing, or a reader repeating, apply a credit once. **This is the one write on a read path**;
   it is idempotent and race-tested (`scheduling/tests/test_credit_race.py`). A credit is
   only ever pinned to a cycle that has **not yet ended**: a paid-through row can carry a past
   `current_period_end` while a renewal is late, and applying there would spend the credit's one
   application on a cycle nobody can use. It waits for the renewal instead.
2. The limit adds the credits whose application's `cycle_end` is this cycle's, or has not yet
   passed (the rule `_consumed` uses for sessions, for the same reason). A cycle that has ended
   stops counting its credits on its own, so a credit is spent in one cycle and never the next.

A credit is the student's: a family plan's other child's quota does not change. "Next cycle" is
a heuristic because cycles have no stored start; a plan change that resets the billing anchor
can make a credit due slightly early, but never twice.

Personal data: both models join `billing.subscriptions`. Export: the student's own credits,
with when each was granted and applied, and no session id and no staff id. Erase: deleted
(the application goes with its credit). `grant_dev_subscription` also clears the fixture
student's credits, so a re-seed converges.

**Personal data.** `billing.earnings` covers both models. The export is the teacher's own
rates and lines (amounts, currency, basis, the two instants; no ids, no session reference).
The erase hook is a deliberate no-op: the rows hold no name or free text and are kept for the
statutory accounting period (`dec-retention-new-domains`). It refuses erasure while a line is
unpaid: see **Monthly payout runs**.

## Monthly payout runs (`billing/payouts.py`)

Turns the ledger into money paid, once a month, with a record of who did what
(`pay-payout-runs`; spec `docs/superpowers/specs/2026-11-22-pay-payout-runs-design.md`,
Flow 8, BR-05/07/13). Re-exported from `billing/services.py`. Money moves **outside kaleem**:
staff pay through their own channel and mark the run paid. Automatic transfer (Stripe Connect
or a bank file) is **not configured** (setup checklist row 9) and kaleem stores no bank
details.

```mermaid
erDiagram
    PayoutRun ||--o{ TeacherPayout : "has a row per teacher"
    PayoutRun ||--o{ PayoutRunEvent : "audit trail"
    TeacherPayout ||--o{ PayoutLine : claims
    TeacherEarning ||--o| PayoutLine : "claimed by at most one run"
    TeacherPayout ||--o{ PayoutAdjustment : "adjusted by"
    TeacherPayout ||--o| PayoutAdjustment : "carried_from (once)"
```

- **PayoutRun** — `period_start` (the first of a UTC month, unique), `status` `draft` ->
  `approved` -> `paid`, `revision`. At most **one run is open** (draft or approved) at a time,
  a partial unique index. A paid run is never deleted or changed.
- **TeacherPayout** — one row per teacher per run, with `lines_minor`, `adjustments_minor`,
  `net_minor` (may be negative) and `payable_minor` (`max(net, 0)`, a `CHECK`). Recomputed on
  every draft write, frozen at approval.
- **PayoutLine** — a ledger line a run has claimed; unique on `earning`, so **one run per
  line** is a fact of the database. **PayoutAdjustment** — a signed non-zero amount with a
  required reason (`manual`, by staff) or the system's `carry_forward`. **PayoutRunEvent** —
  append-only: action, actor (null for the nightly job), instant, counts and ids.

**The claim rule.** A run claims every ledger line no run has claimed whose **lesson started
before the month ended**. That one rule handles a lesson closed out late (it lands in the next
run), a reversal of a line paid last month (it copies its original's lesson start, so it lands
in the next run and is subtracted there) and "paid once". A teacher's net is their original
lines, minus their reversals (`TeacherEarning.reverses`), plus or minus adjustments.

**The one permitted ledger write.** `earnings.price_unpriced_lines` fills a line written before
its teacher had a rate: an original takes the rate in effect when its lesson started, a
reversal takes its original's price. It is a conditional update on `rate IS NULL`, so a priced
line is never changed (ADR-0073, which amends ADR-0066 clauses 3 and 4). Everything else about the ledger stays
append-only.

**The settle window.** A run can be approved from **7 days after the month ends**
(`PAYOUT_SETTLE_DAYS`), when every close-out and every no-show report for the month is in. It
equals scheduling's `CLOSE_OUT_WINDOW`; `tests/test_payout_settle_covers_close_out.py` fails if
they drift. Staff aim to pay by the 10th; anything later rolls into the next run.

**Refusals** (all 409 with an `error_code`, translated): `payout_period_not_ended`,
`payout_run_exists`, `payout_run_open`, `payout_period_before_latest`, `payout_unpriced_lines`,
`payout_period_not_settled`, `payout_run_stale` (the revision staff saw, or a new eligible
line), `payout_run_locked` (any write to an approved or paid run), `payout_not_approved`,
`payout_adjustment_not_removable` (a carry-forward).

**Negative net.** When reversals outweigh earnings the teacher is paid 0 and the negative
balance carries into the next run as an automatic `carry_forward` adjustment (once; unique on
`carried_from`). A teacher is never asked to pay money back through kaleem.

**Who sees what.** Staff (`IsStaff`) see every run and act through `/api/v1/billing/staff/payout-runs/`
(list, prepare, detail, refresh, adjustments, rates, approve, mark-paid). Any staff user may do
each step, one person may do all of them, and every step is recorded with its actor. A teacher
reads their **approved and paid** months, status and amount, at `me/payouts/` (never a
draft), and their own lines, adjustment reasons and rate through the two routes below. The
dashboard has `/staff/payouts[/<id>]` and `/earnings[/<YYYY-MM>]`.

**Staff reads of a run are audited** (ADR-0069). The list writes
`billing.staff_payout_runs_listed`, naming every teacher behind the totals
(`list_payout_runs` returns them as `teacher_ids`, which the serializer leaves out). The
detail, and every write that answers with it (prepare, refresh, adjustment add and remove,
rate, approve, mark paid), writes `billing.staff_payout_run_viewed`, naming the teachers with
a row and those the run's trail names by id. Staff who only acted are not named. No teacher,
no row; a failed audit write is a 500 and the write is rolled back.

**A teacher's own earnings** (`pay-earnings-dashboard`; spec
`docs/superpowers/specs/2026-12-15-pay-earnings-dashboard-design.md`). Two read-only routes,
both needing a teacher profile (otherwise 403 `permission_denied`), next to `me/payouts/`
(unchanged):

| Endpoint | Returns |
| --- | --- |
| `me/earnings/` | `{ currency, current_rate, total_minor, line_count, unpriced_count, truncated, lines[] }`: every line of this teacher no **approved or paid** run holds (a line in a draft run is still listed; a draft's totals and adjustments never are), newest 200, with the totals over all of them. `current_rate` is `{ amount_minor, currency, effective_from }` for the rate in effect now, or `null` (the page says "not set yet", never a zero) |
| `me/payouts/<YYYY-MM>/` | `{ period, status, approved_at, paid_at, currency, lines_minor, adjustments_minor, net_minor, payable_minor, lines[], adjustments[] }` for this teacher's row in an approved or paid run. A draft month, a month with no row for this teacher, an unknown month and a malformed period are the **same** 404 `not_found`, naming no identifier |

A line is `{ id, basis, lesson_starts_at, amount_minor, currency, student_name }`. `amount_minor`
is **signed** (a reversal is negative, so no client does the sign) and null while the line has
no rate. An adjustment is `{ kind, amount_minor, reason, carried_from_period, created_at }`:
the reason staff wrote, never who. Services `teacher_unpaid_earnings(teacher, now=)` and
`teacher_payout_month(teacher, period)` (in `payouts.py`, re-exported by `services.py`) and
`earnings.current_teacher_rate(teacher_id, at=)`; each is a fixed number of queries whatever
the line count.

**The student's name** on a line crosses the module boundary through the platform port
`kaleem.platform.session_students` (the pattern of `platform.teaching`, ADR-0049), not an
import: billing may not import scheduling and the ledger names no student. Scheduling
registers `services.student_names_for_sessions(teacher_id, session_ids)` from
`SchedulingConfig.ready()`: one query, only sessions whose assignment names that teacher (an
ended assignment still counts), and a blank name (an erased account) is omitted, so a line
carries `null`. No provider registered raises `ImproperlyConfigured`. The name is shown to the
teacher who taught the session, is never stored in billing, and is **not** in billing's
personal-data export (scheduling's export deliberately names the other person by id only).

**The statement PDF** (`billing/statements.py`, pay-statement-pdf; spec
`docs/superpowers/specs/2026-12-22-pay-statement-pdf-design.md`, ADR-0079).
`GET me/payouts/<YYYY-MM>/statement/` returns `application/pdf` as an attachment named
`kaleem-statement-<YYYY-MM>.pdf`, with `Cache-Control: no-store`, for the signed-in teacher's
own **paid** month. No teacher profile is 403 `permission_denied`; an approved, draft, another
teacher's, unknown or malformed month is the same 404 `not_found`. Rate limited to 30 an hour
(scope `pay-statement`). One log line per file: user id, month, size.

- **Informational, not a tax document**, and says so under the heading and in every page's
  footer. It holds the sessions, the adjustments with the reason staff wrote, and the totals.
  No id, staff name, bank detail or statement number.
- **Students are named by given name and one initial** (`short_student_name`: "Sara Khan" is
  "Sara K."), because the file leaves kaleem. A given name that starts with a prefix which
  cannot stand alone (Abd, Abdul, Abdel, Abu, Umm, عبد, أبو, أم) is two words.
- **Language and time zone come from the account** (`identity.services.get_recipient_locale`;
  English if none was chosen), not from the request. Money is `USD 8.00` in both languages.
- **Never stored.** Drawn from the frozen payout on each request, so a later copy can lose an
  erased student's name while the amounts cannot change.
- **The renderer** is WeasyPrint, loaded only when a statement is drawn. Its URL fetcher serves
  the two bundled IBM Plex Sans Arabic files and refuses every other address. Loading the
  library switches a process-wide Pillow flag on that `content`'s upload check depends on
  being off; `statements` puts it back, and a test holds that. Import WeasyPrint only there.
- Every statement string has the gettext context `statement`, so another app's catalogue
  cannot answer for a short word such as "Sessions".

**The nightly job.** `tasks.prepare_payout_runs` prepares the month just ended if no run is
open and refreshes an open draft; idempotent under double dispatch (the period is unique, one
run is open at a time, the run row is locked while refreshed). Its beat entry
(`billing-prepare-payout-runs`, 05:23 UTC) shipped one release after the task, per the blue-green
rule, and landed in meta #366 on 2026-12-15.

**Personal data.** `billing.payouts` covers the four row models: a teacher's export is their own
payout rows (every status) and adjustments with reasons but without the staff author; a staff
member's is their own run actions. The erase hook is a no-op (statutory retention).
`PayoutRun` is `NOT_PERSONAL`. The `billing.earnings` erase hook now **refuses** (409
`earnings_unpaid`) while the teacher has a ledger line that no **paid** run holds.

## Provider abstraction (`billing/providers/`)

`PaymentProvider` (`providers/__init__.py`) is a `Protocol`:

```python
class PaymentProvider(Protocol):
    def ensure_customer(self, user) -> str: ...
    def create_checkout_session(self, request: CheckoutRequest) -> str: ...
    def cancel_at_period_end(self, subscription_id: str, *, intent_at: datetime) -> datetime | None: ...
    def resume(self, subscription_id: str, *, intent_at: datetime) -> datetime | None: ...
    def get_price(self, price_id: str) -> ProviderPrice | None: ...
    def delete_customer(self, customer_id: str) -> bool: ...   # retention purge only
    # plus retrieve_checkout_session, create_portal_session, get_subscription,
    # list_subscriptions, verify_and_parse_webhook
```

`get_provider()` instantiates `settings.BILLING_PAYMENT_PROVIDER` (a dotted path,
`django.utils.module_loading.import_string`) — currently
`kaleem.billing.providers.stripe_provider.StripeProvider`, the only implementation.
`WebhookEvent` and `CheckoutRequest` are provider-neutral dataclasses; `services.py` only
ever sees these, never a raw Stripe object. **`stripe_provider.py` is the only file in
`billing` that imports the `stripe` SDK** — everything else, including `services.py`, is
provider-agnostic.

To add a second provider (OQ-06, local payment methods): implement the `PaymentProvider`
Protocol in a new `providers/<name>_provider.py`, point
`DJANGO_BILLING_PAYMENT_PROVIDER` at it, and translate that provider's webhook payload
into `WebhookEvent` — no change needed in `services.py`.

## HTTP endpoints (`billing/api/`)

Session auth + CSRF like the rest of the API, **except the webhook**. Mounted at
`/api/v1/billing/` (`config/api_router.py`).

| Endpoint | Method | Auth | Response |
| --- | --- | --- | --- |
| `plans/` | GET | session | `[{ id, plan_type, sessions_per_cycle, display_amount, currency }]` |
| `checkout/` | POST `{ plan_id }` | session | `{ checkout_url }`; 400 if already subscribed (a paid-through row counts); 403 on role/plan mismatch |
| `me/subscription/` | GET | session | `{ current: {...} \| null, history: [...] }`, each item `{ id, plan_type, sessions_per_cycle, status, current_period_end, cancel_at_period_end }` |
| `me/subscription/cancel/` | POST | session | the updated subscription (same shape as above); 404 if no *live* subscription |
| `me/subscription/resume/` | POST | session | the updated subscription; 404 if no live subscription; 400 if it is not set to cancel or is not `active`/`past_due` |
| `staff/families/<parent_user_id>/` | GET | **staff** (`IsStaff`) | `{ current, history, children: [{ user_id, covered_by: "family" \| "own" \| null }], open_incidents: [{ kind, severity, occurrences, first_seen_at, last_seen_at }] }`; 404 `not_found` when identity has no live parent for the id |
| `me/earnings/` | GET | session, teacher profile | the teacher's unpaid ledger lines and current rate; see **A teacher's own earnings** |
| `me/payouts/<YYYY-MM>/` | GET | session, teacher profile | one approved or paid month in full; 404 `not_found` otherwise |
| `me/payouts/<YYYY-MM>/statement/` | GET | session, teacher profile | a paid month as a PDF attachment; 404 `not_found` otherwise; 30 an hour. See **The statement PDF** |
| `webhook/` | POST | **Stripe signature only** | `{ received: true }` |

`GET me/subscription/` history is `request.user.subscriptions.select_related("plan")`
ordered newest-first; `current` reuses `get_current_subscription` (see the
`select_related` note in `ISSUES.md` — it costs one extra query there).

### Staff read of a family's billing (adm-families-and-subscriptions)

`services.staff_get_family_billing(parent_user_id)` backs the staff endpoint above. It is
read-only: no refund, comp, plan change or cancel (each is a later, separately approved
unit). It asks identity for the family (`staff_get_family_user_ids`, which raises the same
`NotFoundError` as identity's own family view) and returns a `StaffFamilyBilling`:

- `current` and `history` are the parent's own rows, in the existing `SubscriptionSerializer`
  shape (`current` is the live row, else a `canceled` row still inside its paid period, as
  for `me/subscription/`).
- `children[].covered_by` follows `is_entitled_to`: `own` when the child has a paid-through
  subscription of their own, else `family` when a linked parent has a paid-through **family**
  plan, else `null`. A test agrees with `is_entitled_to` for every combination.
- `open_incidents` are the unresolved `BillingIncident` rows for the parent and the children,
  most severe first, as `StaffIncident` (kind, severity, occurrences, first and last seen).
  The incident's `detail` payload, its event id and every provider object id are not fields
  of the type, so they cannot reach the response.

The view writes `billing.staff_family_billing_viewed` (the parent and the children as
subjects) to the platform audit log before it answers (ADR-0069).

## Webhook: signature auth and CSRF exemption (ADR-0025)

`POST /api/v1/billing/webhook/` is server-to-server: no browser, no session, no CSRF
token. `StripeWebhookView` carries `@method_decorator(csrf_exempt, name="dispatch")`,
`authentication_classes = []`, `permission_classes = [AllowAny]` — one of **two**
CSRF-exempt endpoints in the codebase (the other is one-click unsubscribe, ADR-0075). In place
of CSRF, `handle_webhook` verifies the
`Stripe-Signature` header as an HMAC against `STRIPE_WEBHOOK_SECRET` **before** touching
any row; a bad signature raises `ValidationError` → HTTP 400 with no state change.
`StripeEventLog` makes every handler idempotent against Stripe's at-least-once retries.
Full reasoning, threat model, and the "never copy this pattern" warning:
`docs/adr/0025-stripe-webhook-csrf-exemption.md`.

Handled event types (unknown types are logged and acked 200, no effect):

- `checkout.session.completed` → create/activate the `Subscription` (`status=active`).
  Ignored (logged, acked) when the plan id or user id in the session metadata does not
  resolve, or when the session carries no subscription at all (a `mode=payment` session,
  or another integration sharing the Stripe account). If the user already has a *live*
  row with a different `stripe_subscription_id`, nothing is written and nothing is
  cancelled upstream: the handler logs at **CRITICAL** and acks 200. Deciding which
  subscription to void and whether to refund is a money decision for an operator — see
  `docs/runbook/stripe-billing.md`, "Duplicate live subscription".
- `customer.subscription.updated` → sync `status` (only if it maps onto
  `Subscription.Status`; an unrecognised value is logged and dropped rather than
  written), `current_period_end`, `cancel_at_period_end`. Never moves a row *out of*
  `canceled`.
- `customer.subscription.deleted` → `status=canceled`, **hardcoded** from the event type
  rather than read from the payload (symmetrically with `checkout.session.completed`
  hardcoding `active`). Trusting the payload's `status` here meant a missing or unmapped
  value wrote no status at all, leaving a deleted subscription `active` — i.e. still
  entitled, for free. `current_period_end` / `cancel_at_period_end` are still mirrored.
- `invoice.paid` → `status=active`, refresh `current_period_end`.
- `invoice.payment_failed` → `status=past_due`, except on a row already `unpaid` or
  `canceled`: Stripe sends the last retry's failure in the same second as the update that
  marks the row unpaid, and moving it back would restore access and repeat the on-hold notice.

**Ordering.** Stripe does not guarantee delivery order, so every event carries its
provider timestamp (`WebhookEvent.created`) and each applied event stamps
`Subscription.last_event_at`. An event older than the stored value is discarded: without
this, a late-delivered `customer.subscription.updated` (`status=active`) landing after
the `deleted` that superseded it would resurrect a dead subscription — an `active` row
with no upstream subscription behind it, i.e. free access forever. The "never leave
`canceled` on an `updated`" rule above is the floor beneath that guard, for when
timestamps cannot help (missing or equal `created`).

**Payload versioning.** Webhook payload shapes are versioned, and an endpoint registered
without an explicit version inherits the Stripe *account* default — so a Stripe-side
upgrade can reshape our inbound payloads with no deploy on our side. `2025-03-31.basil`
did exactly that: it moved a subscription's `current_period_end` onto
`items.data[].current_period_end` and an invoice's `subscription` to
`parent.subscription_details.subscription`. Two defences: `StripeProvider.__init__` pins
`stripe.api_version` from `settings.STRIPE_API_VERSION` (default read off the installed
SDK's own outbound pin, override with `DJANGO_STRIPE_API_VERSION`), and the parser reads
the new locations first with the legacy fields as fallback. Both shapes are covered by
tests. The Stripe dashboard endpoint must be pinned to the same version — see the
runbook.

**Failures never become retry loops.** Everything reachable from a webhook that could
raise is handled and acked: unresolvable metadata, non-numeric metadata, a session with
no subscription, and `IntegrityError` from the live-subscription constraint (on both the
`checkout.session.completed` insert and the `_apply_to_existing` save, each inside a
savepoint so the surrounding transaction and the `StripeEventLog` write survive). An
unhandled 500 here would make Stripe retry the same doomed event for three days.

## Reconciliation: what it will and will not adopt, and the drift check

`reconcile_subscriptions` (nightly) asks Stripe what is true and makes kaleem agree, but
it will **not create** a local row for an upstream subscription kaleem did not sell. Our
checkout stamps `user_id` onto the subscription's metadata
(`ProviderSubscription.metadata_user_id`); when a subscription with no local row does not
carry the customer's own user id — one an operator made by hand in the Stripe dashboard,
or whose metadata names someone else — nothing is created and an `unknown_subscription`
incident (`source=reconcile`) is recorded. That row would otherwise grant entitlement no
kaleem checkout sold. A *lost* kaleem checkout completion still carries the metadata, so it
is still recovered as before. Rows kaleem already holds are reconciled whatever their
metadata says.

`detect_price_drift` runs in the same nightly task (no new task name, no beat change). For
each active plan it asks Stripe for the Price (`PaymentProvider.get_price`; a price Stripe
does not know is `None`) and records one open `price_drift` incident (WARNING) naming the
plan and price — never a user — when the amount or currency differs, the price is
archived, or it is missing. A provider error on one plan skips that plan, not the rest. It
flags, never repairs: which side is right is a money decision. `amount_mismatch` stays the
CRITICAL signal raised at a real charge.

## Payer notices (`billing/notices.py`)

billing is a **notifications producer** (ADR-0059). When a subscription's status crosses
into a dunning or ended state, the payer is told in the same transaction that saved the
status. kaleem is the **only** sender of these notices (`dec-dunning`: Stripe's own
failed-payment customer emails are switched off; Stripe keeps sending receipts), so each
one is an in-app item plus a bilingual email (`ntf-email-foundation`), both linking to
`/billing`, where the existing **Update payment method** button opens the Stripe portal.

The three kinds register from `BillingConfig.ready()` (`notices.register_kinds()`), all
**mandatory** (`D-ntf-mandatory-kinds`: a payer cannot switch off the news that their
lessons are at risk) on the default channels:

| Transition (the local row) | Kind | Body |
| --- | --- | --- |
| `active` → `past_due` | `billing.payment_failed` | the payment did not go through; lessons continue during the retries |
| `active` or `past_due` → `unpaid` | `billing.access_paused` | the retries ran out; the subscription no longer covers lessons |
| `active`, `past_due` or `unpaid` → `canceled` | `billing.subscription_ended` | lessons are covered until `access_until` (the row's `current_period_end`, or the transition time when it has none) |

- **The recipient is the payer** (`Subscription.user`). A child covered by a parent's family
  plan is told nothing: only the payer can fix the payment. The banner follows the same rule.
- **One notice per transition.** `notices.kind_for(previous, new)` is the table above, and
  the dedupe key is `subscription:<id>:<status>:<period end as a Unix timestamp, or 0>`.
  Stripe's retries (every one sends another `invoice.payment_failed`), the
  `customer.subscription.updated` that follows the same failure, a redelivered webhook and a
  repeated reconciler correction therefore add nothing: the status does not change, or
  the key repeats. A later billing period that fails again has a new period end, so it
  gets a new notice.
- **No notice** for: a row created by checkout or by the reconciler (no previous status);
  `incomplete` → `canceled` (never paid for); an event dropped by `_is_out_of_order` or by
  `keep_canceled`; a save that fails on the live-subscription constraint; an ended row
  whose payer already holds another live subscription (a guard the constraint makes
  unreachable today, kept as the spec's rule); and recovery to `active`, which Stripe's
  receipt covers.
- **Wiring.** `_apply_to_existing` records the status before the update and calls
  `notices.notify_transition` only after the save succeeded (the `else` of the
  `IntegrityError` handler). `_reconcile_one` calls it inside the `atomic()` block that
  applies the upstream state, for rows that already existed. Both run inside the caller's
  transaction, so a rollback writes and dispatches nothing; the email goes to the worker on
  commit.
- **A notice bug never blocks billing state.** `notify()` runs in its own savepoint, and
  only `UnknownKindError` and `InvalidNotificationError` (programming errors) are caught
  and logged at ERROR as `billing.notice.failed kind=<k> subscription=<id>`. Anything else
  propagates. A send failure is a terminal `Delivery` row with an `error_code`, handled in
  `ntf-email-foundation`.
- **Copy** is in code (`D-ntf-template-ownership`): the titles are `pgettext_lazy("billing
  notice", ...)`, the bodies are `templates/notifications/email/kinds/billing.<name>.{txt,html}`
  (the override files the email adapter looks up), and the Arabic is in
  `locale/ar` (a draft until `hg-arabic-review`).

**Personal data (ADR-0023):** which payer received which billing notice and when, kept for 90
days by the notifications purge. The link is `/billing` and the only parameter is a datetime;
no amount, plan name or card detail is stored or sent. The address, language and zone are
read when the email is sent and not stored.

**Expand/contract and the blue-green window:** there is no migration. During a blue-green
window a webhook served by the old colour saves its status without a notice and nothing
later re-sends it; the window is minutes long and the banner still shows. Accepted.

**Not here:** a reminder between `past_due` and `unpaid`, a "payment recovered" notice,
receipts and renewal reminders (Stripe's), a deep link that opens the portal from the email
(portal sessions are short-lived, and `notify()` links must be app-relative), notifying a
family plan's children, and bilingual Stripe emails.

## Module boundaries

`billing` may import `kaleem.platform`, call `kaleem.identity.services`
(`get_parent_profile`, `get_student_profile`, `get_parent_user_ids`,
`staff_get_family_user_ids`) and, as a notifications producer (ADR-0059), call
`kaleem.notifications.services` — nothing else. A mirror contract keeps it off
`kaleem.notifications.models`, so its tests read the rows a notice leaves through the app
registry.
Two of the import-linter `forbidden` contracts in `pyproject.toml` cover identity: "billing
imports no business modules except identity" lists the business modules billing may not call,
and "billing does not reach past identity's public API" names
`kaleem.identity.models` specifically — D4's headline rule is only actually enforced if
the models package is listed. The second contract needs `allow_indirect_imports` (and so
its own contract) because `billing` legitimately imports `kaleem.identity.services`,
which of course imports its own models; `kaleem.billing.tests.*` is exempted, since test
fixtures build identity rows directly. `scheduling` (and later modules) call `billing.services.
is_entitled_to` directly for gating — `billing` never imports `scheduling` (its one need to
read a lesson, the student's name on an earnings line, goes through the
`platform.session_students` port; no contract changed). Scheduling also
calls `billing.services.record_lesson_earning` (ADR-0066); the arrow is the same.

`identity.services.get_parent_user_ids(student_user_id: int) -> list[int]` was added for
this module: resolves every parent linked to a student, empty list if none, used for
Family entitlement chaining. Identity also uses it for `GET /api/v1/identity/me/`'s
`is_linked_child` (derived, never stored, returned only to the user it describes), which
the dashboard uses to hide the Billing nav entry from a child covered by a parent's plan;
identity does not import billing.

## Personal-data export

`billing.subscriptions` (`personal_data.py`, registered from `BillingConfig.ready()`) exports
the customer-since date, each subscription's plan type, sessions per cycle, amount, currency,
status and dates, and the user's incidents as `{kind, first_seen_at, resolved_at}`. Withheld:
every Stripe id and the provider's event clock, and an incident's detail, severity,
occurrences and resolver (staff-only). `SubscriptionPlan` and `StripeEventLog` are listed
`NOT_PERSONAL`.

## Personal-data erasure

The erase hook (`billing.subscriptions`, order 100, the first to run) **refuses** while the
user has a subscription in `LIVE_STATUSES`: it raises `SubscriptionStillActiveError` (a
`ConflictError`, `error_code` `subscription_active`, 409) and the whole erasure rolls back.
A live subscription can still bill upstream, so erasure never cancels, prorates or refunds;
the person cancels first. Otherwise it blanks each incident's `detail` (free text staff
wrote). `Subscription` and `BillingCustomer` rows stay unchanged: they hold no name or email
and are kept 12 months after closure (lb-dec-retention); the nightly retention purge below
deletes them, and the provider's customer record, on that clock.

### Retention purge (`billing/retention.py`, lb-gdpr-retention-jobs)

`billing.tasks.purge_erased_customers` (a thin wrapper over
`services.purge_erased_customers(*, now=None, limit=100) -> int`) runs nightly at **03:47** UTC (beat entry `billing-purge-erased-customers`),
after the 03:17 reconcile. For each user whose `erased_at` is 365 days or more ago it deletes
the provider customer first, then the user's `BillingIncident`, `Subscription` and
`BillingCustomer` rows, in one transaction per user. The anonymised user and profile rows stay
as anchors for other people's records. `TeacherRate`, `TeacherEarning` (statutory period,
`dec-retention-new-domains`), `StripeEventLog` and incidents with no user are never touched.

- **Provider first.** A failure after the provider call leaves the rows in place, so the next
  night asks the provider again, gets `resource_missing`, and finishes. The other order would
  orphan a provider customer. `PaymentProvider.delete_customer(customer_id) -> bool` is `True`
  when the provider deleted it and `False` when it had no such customer; both count as done.
  Any other provider failure is a mapped `KaleemError`, caught per user: that user is skipped,
  logged as `billing.retention.skipped user_id=<id> reason=<why>`, and retried the next night.
- **What waits.** A user with a subscription in `LIVE_STATUSES` (erasure already refuses
  those, so this is a guard) or an unresolved `BillingIncident` is skipped, so an open money
  problem is never deleted unseen. Both are excluded in the selection query, before the
  100-user limit, so a user skipped every night cannot take a batch slot, and re-checked
  under the row lock. A user with a provider call that fails every night does count against
  the limit.
- **Double dispatch.** Both blue-green colours run beat. Each user's customer, subscription
  and incident rows are locked with `select_for_update(skip_locked=True)`, and a user whose
  rows another worker holds is skipped. The purge is idempotent.
- **Reads identity only through its API:** `identity.services.erased_before(user_ids,
  cutoff)` returns the given ids erased at or before the cutoff.
- **Rollout.** The task name shipped one release before its beat entry (blue-green rule).
