---
name: sched-teacher-no-show
phase: v1 (wave 4, scheduling stream)
modules: [scheduling, billing, identity, notifications, dashboard]
status: approved
created: 2026-11-22
closed: null
---

## Goal

The product spec's Flow 5 says: when a teacher does not come, the student reports it, staff
are told, staff either reschedule the lesson or add one lesson to the next billing cycle, and
the teacher is not paid (BR-05, BR-13). None of this exists. `Session.Outcome.TEACHER_ABSENT`
is in the enum, but nothing writes it (`booking.mark_student_absent` says so), and nothing
reverses an earning line.

This unit adds:

- a family's **report** of a missed lesson;
- a **staff queue** where staff uphold or reject the report;
- on an upheld report, in one transaction:
  - the lesson becomes `teacher_absent`;
  - any earning line gets a **reversing line**;
  - the family gets their remedy;
  - a new event is published;
  - the people involved are notified.

It implements `dec-lesson-outcomes` (answered: `teacher_absent` is set by staff only and is
never paid) and `dec-teacher-no-show` (option 1, which the owner approves with this spec;
see Decisions). Read for this spec: backend `origin/main` e543505 (the
`pay-earnings-ledger` merge), dashboard `origin/main` 756146c.

## User flow

**The family reports (student, or a parent linked to the student).**

1. On `/schedule`, the disclosure **Report a missed lesson** lists the student's lessons that
   can still be reported, newest first. A lesson can be reported when it:
   - has started;
   - is inside the close-out window (`starts_at <= now < starts_at + CLOSE_OUT_WINDOW`, 7
     days, `services.close_out_window`);
   - is `scheduled`, or `completed` as `held` or `student_absent`;
   - has no report yet.

   A lesson the teacher already marked `held` can be reported. That is the case the earning
   reversal exists for.
2. They choose **Report**, then confirm in a dialog that says staff will review it. One report
   per lesson, with no free text (Open question 3).
3. The report is stored as `open`, and every staff user gets an in-app and email notice. The
   row moves to **Your reports** with the status "Waiting for review".
4. Refusals:
   - Not the family (a teacher, a stranger or an unknown id): 404, the same body as an unknown
     lesson.
   - Not started: 409.
   - Window over: 409.
   - Cancelled, or already `teacher_absent`: 409.
   - Already reported: 409.

**Staff decide.** Staff use `/staff/absence-reports`, under the `adm-staff-shell` guard. Open
reports come first, oldest first.

5. Each row shows:
   - the lesson's time, subject, teacher and student;
   - who reported it (student or parent);
   - the outcome the teacher recorded, if any;
   - whether a call room was ever opened for the lesson;
   - the teacher's pay state for the lesson (`earned`, `reversed` or `none`).
6. **Reject.** The report becomes `rejected` and nothing else changes. The family is notified.
7. **Uphold** with a remedy. **Rebook** is offered only while the lesson's cycle has more than
   24 hours left and its assignment is active. Otherwise only **Credit next cycle** can be
   chosen, and the server refuses `rebook` with 409. In one transaction:
   - The lesson becomes `status=completed`, `outcome=teacher_absent`, `outcome_recorded_at=now`.
     The outcome it had before is copied onto the report.
   - If an earning line exists, `billing.services.reverse_lesson_earning` writes its reversing
     line.
   - **Rebook:** `consumes_quota=False`. The unit is back in the lesson's own cycle, and the
     lesson appears in the existing rebook card (`sessions/to-rebook/`), where the family
     spends it as with any refunded unit. As today, the nightly generator may spend it first
     on a later weekly occurrence in that cycle (`reschedule_session`'s docstring).
   - **Credit next cycle:** `consumes_quota` stays true, and `billing.services.grant_session_credit`
     adds one lesson to the student's next cycle.
   - The lesson's rooms end, `scheduling.teacher_absence_upheld` is published, and the family
     and the teacher are notified.
8. After a reload, the staff row shows "Upheld", the remedy and pay `reversed` (or `none`). The
   family's **Your reports** shows "Upheld" and the remedy. For a rebook, the lesson is also in
   the rebook card.
9. Staff refusals:
   - Not staff: 403.
   - Already decided: 409.
   - `rebook` when it is unavailable: 409.
   - A missing or unknown decision or remedy: 400 (`field`).

   Staff can decide at any time; only the report has a window.

The teacher's own close-out is unchanged. While a report is open, the teacher can still close
the lesson. An upheld report then reverses what that close-out earned. Once the lesson is
upheld, it is `completed`, so a later close-out gets the existing 409.

## Data model delta

Two migrations, both additive (expand/contract). The conductor allocates the numbers.

**`scheduling/0015`: a new table.**

```
Session 1──0..1 TeacherAbsenceReport
  session          FK Session, CASCADE, UNIQUE (one report per lesson)
  reported_by      FK User, SET_NULL, null
  reported_at      datetime
  status           open | upheld | rejected
  remedy           rebook | credit_next_cycle | NULL
  previous_outcome held | student_absent | NULL   (the outcome when upheld)
  decided_by       FK User, SET_NULL, null
  decided_at       datetime, null
  CHECK  remedy IS NOT NULL  <=>  status = 'upheld'
  CHECK  decided_at IS NULL  <=>  status = 'open'
  INDEX  (status, reported_at)
```

- The link is a FK with a unique constraint, not a `OneToOneField` (CLAUDE.md "don't" #7). If a lesson
  can ever be reported twice, only the constraint changes.
- CASCADE follows `Room` and `CallDiagnostic`: a report has no meaning without its lesson.

**`billing/0009`: the reversal, plus a new credit table.**

`TeacherEarning` changes as follows:

- `session_id` loses `unique=True`.
- New basis `teacher_absent_reversal`.
- New column `reverses`: FK self, PROTECT, null.
- New constraints:
  - `one_earning_per_session`: UNIQUE `session_id` WHERE `reverses IS NULL`;
  - `one_reversal_per_earning`: UNIQUE `reverses` WHERE `reverses IS NOT NULL`;
  - `reversal_basis_matches`: CHECK `(basis = 'teacher_absent_reversal') = (reverses IS NOT
    NULL)`.

ADR-0066 named this change ("a conditional unique key"). A reversing line copies the teacher,
session, lesson start, rate, amount and currency from the line it reverses. `amount_minor`
stays positive, and the line's direction is the `reverses` link. Nothing is ever updated or
deleted.

```
SessionCredit
  student            FK User, CASCADE
  source_session_id  PositiveBigInteger, UNIQUE  (no FK: billing may not import scheduling)
  after_cycle_end    datetime  (the cycle the missed lesson counted against)
  granted_by         FK User, SET_NULL, null
  created_at

SessionCreditApplication                       (one row = one credit spent)
  credit             FK SessionCredit, CASCADE, UNIQUE  (a credit is applied at most once)
  cycle_end          datetime  (the cycle the credit was added to)
  applied_at
```

A credit never lapses (owner decision, Q6). It waits until the student has a paid cycle that
ends later than the cycle of the missed lesson, and is then **applied to the first such cycle
it is read for**, exactly once. "Once" is the unique key on `SessionCreditApplication.credit`,
not a check in code: two readers racing both insert, one insert is a no-op
(`ON CONFLICT DO NOTHING`), and a second application of the same credit is refused by the
database even from a shell. Nothing is updated or deleted, so the ledger of credits is
append-only like the earnings ledger.

**Blue-green safety.** The old release writes only original lines, and the partial unique
still forbids a second one. It never reads `reverses` or `SessionCredit`. Swapping the unique
index for the partial one happens in one transaction in Postgres. There is no backfill.

**Personal data (ADR-0023).**

- **What:** that a student or parent said a teacher missed a lesson, who said it, the staff
  decision and who made it; and a student's lesson credits. The reporter may be a child.
- **Why:** BR-05 and BR-13, the family's remedy and the teacher's pay.
- **How long:**
  - Reports live as long as their lesson (`scheduling.lessons`; lessons are kept as both
    people's record).
  - Reversal lines follow the earnings rule, the statutory period (`dec-retention-new-domains`).
  - A credit is kept until it is applied, however long that takes, and then for the life of
    the account (Decision 6).
- **Who sees it:**
  - The student and linked parents see their own reports and remedies.
  - Staff see every report.
  - The teacher sees only the `teacher_absent` outcome and, later, their pay. They never see
    who reported.
- **Registry:**
  - `TeacherAbsenceReport` joins `scheduling.lessons`. Export: the reporter's own reports;
    for a teacher, the reports on their lessons with status and decision but no reporter.
    Erase: kept, because the report is the teacher's pay record too.
  - `SessionCredit` and `SessionCreditApplication` join `billing.subscriptions`. Export: the
    student's own credits, each with whether and when it was applied. Erase: deleted (the
    application goes with its credit).
  - The reversal lines are already covered by `billing.earnings`.

## API delta

All routes are under `/api/v1/scheduling/`. Errors use the platform's `error_code`s
(`not_found`, `permission_denied`, `conflict`, `validation_error` with `field`). Every message
goes through gettext with an Arabic entry.

| Method and path | Who | Body or query | Returns |
| --- | --- | --- | --- |
| `GET sessions/to-report/` | student, or parent with `?student=` (`booking.student_for`) | | session payloads |
| `POST sessions/<id>/report-teacher-absent/` | the same | none | 201, report payload |
| `GET absence-reports/` | the same | `?student=` | the student's reports, newest first, at most 50 |
| `GET staff/absence-reports/` | `IsStaff` | `?status=open` (default) or `decided` | staff report payloads; `decided` at most 50, newest first |
| `POST staff/absence-reports/<id>/decide/` | `IsStaff` | `{"decision": "upheld" \| "rejected", "remedy": "rebook" \| "credit_next_cycle"}`; `remedy` only with `upheld` | staff report payload |

- **Report payload:** `id`, `status`, `remedy`, `reported_at`, `decided_at`, and `session` (the
  existing session payload).
- **Staff payload** adds:
  - `teacher_name`, `student_name`;
  - `reported_by_role` (`student` or `parent`);
  - `previous_outcome`;
  - `room_opened`;
  - `teacher_pay` (`earned`, `reversed` or `none`);
  - `rebook_available`.
- The existing `POST sessions/<id>/no-show/` (the teacher's "student absent") is unchanged.
  The new path's name says what it does so the two cannot be confused.

**New public services:**

- `billing.services`:
  - `reverse_lesson_earning(*, session_id, recorded_at) -> bool`: True when a line was
    reversed, False when there was none to reverse. Runs in the caller's transaction.
  - `grant_session_credit(*, student_id, source_session_id, after_cycle_end, granted_by_id)`.
  - `lesson_pay_states(session_ids) -> dict[int, str]`.
  - `get_session_allowance` adds the student's credits to the cycle's limit:
    1. A credit is **due** when `cycle_end > after_cycle_end + CREDIT_MARGIN` (one day). The
       margin absorbs the period-end rewrites that `_consumed` documents, so the cycle the
       lesson was in never counts as "the next cycle". There is no upper bound: a family that
       lapses and returns months later still gets the lesson.
    2. Every unapplied due credit of that student gets its application row, which pins it to
       this `cycle_end`, but only when that cycle has not ended: a paid-through row can carry a
       past `current_period_end` while a renewal is late, and a credit pinned there would be
       lost to the unique key. This is the one write on a read path; it is idempotent and
       concurrency-safe by the unique key above.
    3. The limit is the plan's plus the credits whose application's `cycle_end` equals this
       cycle's or is still in the future (the rule `_consumed` uses, for the same reason).
       A cycle that has ended stops counting its credits on its own, so a credit is spent in
       exactly one cycle.

    `PAYING_BASES` excludes the reversal basis, so `record_lesson_earning` can never write
    one.
- `identity.services.get_staff_user_ids() -> list[int]`: active users with `is_staff`.

## Frontend

All new UI sits in lazy chunks. The entry chunk is at 579,631 of 580,000 bytes until
`rch-dashboard-code-splitting` lands.

- **Catalogue:** a new lazy namespace `absence` (`locales/{en,ar}/absence.json`, registered in
  `FEATURE_CATALOGUES`). The `/schedule` loader and the `/staff/absence-reports` loader both
  await `loadNamespace("absence")`. Nothing goes into `common.json`.
- **Code:** `src/features/absence/`, with `api.ts`, `schemas.ts`, `queries.ts` and
  `components/`. It is imported only from route components (`autoCodeSplitting`), never from
  the shell.
- **`/schedule` (student, parent):** `MissedLessonCard` sits below the session list, with the
  `StudentPicker`'s chosen student.
  - It has two parts: a collapsed disclosure **Report a missed lesson** (the to-report rows,
    each with **Report** and a confirm dialog), and **Your reports**, which shows each report's
    status and remedy.
  - States: loading (a skeleton), an error alert, and nothing rendered when both lists are
    empty. On a successful report it announces through `role="status"` and invalidates both
    queries.
  - A teacher sees nothing. The server answers 404 and the card is not offered without a
    student choice.
- **`/staff/absence-reports` (staff):**
  - `src/routes/_authed/staff/absence-reports.tsx` holds `AbsenceReportsPage`.
  - It has Open and Decided tabs, with a row per report showing the staff payload.
    **Decide** opens a dialog: a radio group (Uphold: rebook / Uphold: credit next cycle /
    Reject). The rebook option is disabled, with a reason, when `rebook_available` is false.
  - States: loading, empty ("No reports waiting"), error, and a 409 shown inline.
  - `StaffHomePage` gains a link to the page. The route joins `e2e/routes/admin.ts` for the
    Arabic and reflow sweeps.
- Styles use only existing primitives and tokens, with logical properties for RTL. The Arabic
  copy goes through `hg-arabic-review`, which holds closure, not the merge.

## Module boundaries

- **scheduling** owns the report and the adjudication. It calls `billing.services`,
  `identity.services` and `notifications.services`, edges that ADR-0033 and ADR-0059 already
  allow. No import contract changes.
- **billing** owns what a reversal and a credit mean. Scheduling passes facts.
- **The close-out sequence.** The uphold is a second entry into `booking._close_out`'s ordered
  steps, written as `booking.uphold_teacher_absence`. It has its own authorization (staff) and
  state rule (scheduled, held or student_absent, at any time). Step 6 becomes "reverse the
  earning". The steps that follow (rooms, publish, notices) keep their order. The combined
  matrix `test_close_out_matrix.py` gains a `staff` actor and `report`, `uphold` and `reject`
  actions. Its test `test_no_case_ever_yields_teacher_absent` is replaced by one that pins the
  only cell that does: `uphold` by `staff`.
- **New event:** `scheduling.teacher_absence_upheld` v1 (`session_id`, `student_id`,
  `teacher_id`, `starts_at`, `previous_outcome`; user fields: student and teacher). It is not
  a second `session_completed`, so a lesson already published as `held` is never counted twice.
  Per `eng-points-levels`' owner decision, **student points are not reversed**: no points
  handler may subscribe to this event to take points back.
- **New notification kinds**, registered in `SchedulingConfig.ready()`. Their parameters are
  only `session_id` and `starts_at`, with no names.
  - `scheduling.absence_reported`, to staff, linking to `/staff/absence-reports`;
  - `scheduling.absence_upheld` and `scheduling.absence_rejected`, to the student and linked
    parents, linking to `/schedule`;
  - `scheduling.absence_recorded`, to the teacher on uphold, linking to `/schedule`.

  Dedupe key: `absence-report:<id>:<step>`.

## Out of scope

- Staff filing a report for a family (for example after an email), and families editing or
  withdrawing a report.
- Free text and attachments in a report.
- A read-audit log for staff (no facility exists yet; `adm-families-and-subscriptions` brings
  one). The decision itself is recorded (`decided_by`, `decided_at`).
- Netting reversals in a payout: `pay-payout-runs` must sum lines minus reversals, and the
  billing architecture doc says so.
- The teacher's earnings page (`pay-earnings-dashboard`) and points (`eng-points-levels`).
- Staff moving the lesson to a specific time themselves. Rebook hands the unit to the family's
  existing rebook flow.

## Test plan

**Backend (pytest, written first):**

- **Report rules:**
  - each refusal in order, including a teacher or stranger getting 404 with the unknown-id
    body;
  - the window edges: at start, at `start+7d-1s` and at `start+7d`;
  - reportable from `scheduled`, `held` and `student_absent`; refused from `cancelled` and
    `teacher_absent`;
  - the second report gets 409, with the database unique holding without the service.
- **Uphold:**
  - for each prior state, the outcome, `previous_outcome`, rooms, event and notices;
  - from `held`: exactly one reversing line, which copies the money;
  - from `scheduled`: no line;
  - rebook: `consumes_quota` is false and the lesson is in `sessions_to_rebook` and can be
    rebooked;
  - rebook refused at or under 24 hours of cycle left, and when the assignment has ended;
  - credit: `consumes_quota` stays true and exactly one `SessionCredit` exists;
  - a second decide gets 409;
  - a failure in billing rolls everything back (mutation-checked).
- **Reject:** nothing changes except the report row and the family's notice.
- **Billing:**
  - a reversal is never written through `record_lesson_earning`;
  - the three new constraints hold without the service;
  - `reverse_lesson_earning` is a no-op with no line;
  - the credit: not in the cycle of the missed lesson (including a +1 s period-end rewrite);
    in the next cycle it adds one lesson; after a lapse of any length it still waits and then
    adds one lesson to the first cycle the family has; it never adds a second time (the cycle
    after, a repeated read, two readers racing: `transaction=True`); a second application row
    for one credit is refused by the database without the service; only that student's quota
    changes (a family plan's other child gets nothing).
- **The close-out matrix** extended as described under Module boundaries.
- **API:**
  - each endpoint's status codes and payload keys;
  - `IsStaff` refuses non-staff on both staff routes;
  - `?student=` follows `student_for`.
- **Personal data:** the registry contract helpers for both entries; the teacher's export
  never names the reporter.
- **Migrations:** the `billing/0009` test shows an old-style duplicate original line is still
  refused after it runs.

**Dashboard (vitest):** `MissedLessonCard` and `AbsenceReportsPage`. For each: every state,
the confirm and decide dialogs, the disabled rebook option, the 409 message, and the query
invalidation. The namespace loader test, and the `parity` and `terminology` tests for `ar`.

**e2e (Playwright, `e2e/teacher-absence.spec.ts`, budget 30 s).** Seeded by a new
`seed_e2e_absence`: its own teacher, student and parent; two lessons that started 2 hours ago,
one closed as `held` with a priced line, one still scheduled.

1. The parent reports the `held` lesson. Staff see it, uphold with **credit next cycle**, and
   after a reload see "Upheld" and pay `reversed`. The parent, after a reload, sees "Upheld"
   and the credit.
2. The student reports the scheduled lesson. Staff uphold with **rebook**. The student, after
   a reload, sees the lesson in the rebook card.

**Not covered by e2e:** the notification emails (`ntf-mail-e2e-harness` covers mail
generally), and the credit actually raising the next cycle's quota. That needs a renewal,
which Playwright cannot drive (D3 `billing` row), so it is a backend unit test.

## Decisions

The owner approved this spec on 2026-11-22 (commit 43e84f6) and answered the questions it
raised, which settles `dec-teacher-no-show`. Each answer, in the order asked:

1. **Both remedies, staff choose.** *Rebook this cycle* is offered only while more than 24
   hours of the cycle remain. *One extra lesson in the next cycle* is always available.
2. **A family may dispute a lesson already closed.** A student or a linked parent may report
   from the lesson's start until 7 days later, including a lesson marked `held` or
   `student_absent`.
3. **No free text in v1.**
4. **The window** is the lesson's start to 7 days after it (as the teacher's close-out).
   Staff may decide at any time.
5. **Who is told.** Staff when a report opens; the student and linked parents, and the
   teacher, when it is **decided**. The teacher is **not** told when a report opens.
   (The teacher is told on an upheld report only; a rejection concerns the family alone.)
6. **CHANGED FROM THE RECOMMENDATION: a credit never lapses.** It is kept until the family
   next has an active subscription, however long that is, and is then applied to that
   cycle. It is consumed exactly once, enforced in the database (see the data model). It is
   never paid out as money, and a child's credit counts against that child's quota only.
7. **Student points are not reversed** (`eng-points-levels`).
8. **No automatic false-report rule.** Staff decide each report, with the room and outcome
   signals on the row.
