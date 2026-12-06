---
spec: docs/superpowers/specs/2026-11-22-sched-teacher-no-show-design.md
status: approved
---

The owner approved the spec on 2026-11-22 and answered its questions (spec, Decisions).
Every answer matched the recommendation except Q6: a credit never lapses and is applied
exactly once, so step 3 below builds `SessionCreditApplication` and no 45-day window.

## Before starting (conductor)

- **Allocations:** migrations `scheduling/0015` and `billing/0009`, branch
  `feat/sched-teacher-no-show` in backend and dashboard, the e2e fixture
  `seed_e2e_absence`, its accounts (`e2e.absence.{teacher,student,parent}@kaleem.test`) and
  the locale namespace `absence`.
- **Serialization:**
  - `booking.py` and `test_close_out_matrix.py` are shared (`ntf-booking-notifications` adds
    its close-out step to the same sequence). Never run both through the freshness step at
    once.
  - The unit merges only after `inf-stripe-clock-harness-red` is green, with a green dispatch
    of the clock harness on this branch (billing-unit rule).
- **Worktrees:** `/home/abdulkhalek/Projects/kaleem-worktrees/backend-sched-teacher-no-show` and
  `/home/abdulkhalek/Projects/kaleem-worktrees/dashboard-sched-teacher-no-show`, per runbook §1.

## Steps

Each backend step starts with its failing test, run with
`_tools/backend-gate.sh "${WT}" <test file>`. Each dashboard step starts the same way with
`_tools/dashboard-gate.sh "${WT}" <test file>`.

1. [ ] **Billing: the reversal constraints.** First write these tests in
   `billing/tests/test_earnings_models.py`:
   - `test_a_second_original_line_for_a_session_is_refused`
   - `test_one_reversal_per_earning`
   - `test_reversal_basis_requires_reverses_and_back` (both directions are `IntegrityError`)
   - `test_reversed_line_is_protected`

   Then change `TeacherEarning`: drop `unique=True`, add the `Basis` value and `reverses`, and
   add the three constraints. Generate `billing/0009`.

   Also write `billing/tests/test_migration_0009.py`: after migrating, an old-style duplicate
   original is still refused. Rename `test_earning_is_unique_per_session` to match the new
   rule rather than deleting it.
2. [ ] **Billing: `reverse_lesson_earning` and `lesson_pay_states`.** First write these tests in
   `billing/tests/test_earnings.py`:
   - `test_reversal_copies_teacher_session_start_and_money`
   - `test_reversal_of_an_unpriced_line_is_unpriced`
   - `test_reverse_with_no_line_returns_false`
   - `test_record_lesson_earning_refuses_the_reversal_basis` (`ValueError`; this pins
     `PAYING_BASES`)
   - `test_pay_states_earned_reversed_none`

   Then implement them in `billing/earnings.py` and re-export from `billing/services.py`.
3. [ ] **Billing: `SessionCredit` and its application.** First write
   `billing/tests/test_session_credit.py`:
   - `test_grant_is_unique_per_source_session`
   - `test_credit_does_not_count_in_its_own_cycle`
   - `test_credit_survives_a_one_second_period_end_rewrite_without_counting`
   - `test_credit_counts_in_the_next_cycle`
   - `test_credit_after_a_long_lapse_still_counts_in_the_first_cycle_back`
   - `test_credit_counts_once_never_in_the_cycle_after`
   - `test_a_repeated_read_applies_a_credit_once`
   - `test_two_readers_racing_apply_a_credit_once` (`transaction=True`)
   - `test_a_second_application_row_is_refused_by_the_database`
   - `test_credit_is_the_students_only` (a family plan's sibling gets nothing)
   - `test_allowance_without_credits_is_unchanged`

   Then add both models to `billing/0009` (same migration: one billing migration per unit),
   `grant_session_credit`, and change `get_session_allowance` as the spec says, with the one
   constant `CREDIT_MARGIN` in billing.
4. [ ] **Billing: personal data.** Add `SessionCredit` to `billing.subscriptions` `MODELS`.
   First extend `billing/tests/test_personal_data.py`:
   - the contract helpers pass;
   - export is exactly the student's own credits;
   - erase deletes them and is idempotent.
5. [ ] **Scheduling: the report.**
   - First write `scheduling/tests/test_teacher_absence_models.py`: the unique report per
     session, and the two CHECKs, each tested without the service.
   - Then add `TeacherAbsenceReport` and generate `scheduling/0015`.
   - Then write `scheduling/tests/test_teacher_absence.py` for `booking.report_teacher_absence`:
     - each refusal in the spec's order;
     - the window edges (`at start`, `start+7d-1s`, `start+7d`);
     - reportable priors `scheduled`, `held` and `student_absent`; refused `cancelled` and
       `teacher_absent`;
     - a parent may report and a teacher gets 404.
   - Add `services.sessions_to_report(student_id, *, now)` and
     `services.absence_reports_for(student_id)` with their tests in `test_read_api.py`.
6. [ ] **Identity and notifications.**
   - `identity/tests/test_services.py::test_get_staff_user_ids` (active staff only), then
     `get_staff_user_ids`.
   - Register the four kinds in `SchedulingConfig.ready()`, then write
     `test_teacher_absence.py::test_report_notifies_every_staff_user_once`, asserting the
     dedupe key and that the params carry no name.
7. [ ] **Scheduling: uphold and reject.** First write these tests in `test_teacher_absence.py`:
   - `test_uphold_from_<prior>` (parametrised): the outcome, `previous_outcome`, rooms ended,
     the event, the notices to family and teacher;
   - `test_uphold_from_held_writes_one_reversing_line`;
   - `test_uphold_from_scheduled_writes_no_line`;
   - `test_rebook_refunds_and_lists_the_lesson_to_rebook`, then rebooks it through
     `reschedule_session`;
   - `test_rebook_refused_at_24h_of_cycle_left` and
     `test_rebook_refused_for_an_ended_assignment`;
   - `test_credit_keeps_the_unit_spent_and_grants_one_credit`;
   - `test_second_decision_conflicts`;
   - `test_reject_changes_only_the_report`;
   - `test_failing_billing_rolls_the_uphold_back`. Mutation-check it: move the billing call
     outside the atomic block and see red.

   Then implement `booking.uphold_teacher_absence` and `booking.reject_teacher_absence`.
   Widen `_rebookable_source` and `sessions_to_rebook` to accept `completed` +
   `teacher_absent` + `consumes_quota=False`. Add `TeacherAbsenceUpheld` to `events.py` and
   update its docstring.
8. [ ] **The close-out matrix.** Extend `scheduling/tests/test_close_out_matrix.py`; never write
   a second matrix:
   - add the `staff` actor and the actions `report`, `uphold_rebook`, `uphold_credit` and
     `reject`;
   - add the columns `report` and `credit` to `_observed()`, and spell out their rules in
     `_expect()`;
   - replace `test_no_case_ever_yields_teacher_absent` with
     `test_only_a_staff_uphold_yields_teacher_absent`.

   Keep the cell count printed in `test_the_matrix_covers_every_combination` honest.
9. [ ] **Scheduling: personal data.** Add `TeacherAbsenceReport` to `MODELS`. First write the
   tests in `test_personal_data.py`:
   - the contract helpers pass;
   - the reporter's export holds their own reports;
   - the teacher's export holds reports on their lessons without `reported_by`;
   - erase keeps the reports.
10. [ ] **API.** First write `scheduling/tests/test_teacher_absence_api.py`:
    - every route's codes and payload keys;
    - `IsStaff` refuses non-staff (403) and anonymous users;
    - `?student=` is checked through `student_for`;
    - a `decided` list is limited to 50;
    - `remedy` is required with `upheld` and refused with `rejected` (400, `field`).

    Then add the serializers, views and URLs. Then run `manage.py makemessages` for `ar`,
    write the Arabic entries, and run `test_server_strings.py`.
11. [ ] **e2e seed.** First write `scheduling/tests/test_seed_e2e_absence.py`:
    - converges on the declared state;
    - is idempotent;
    - the `held` lesson has a priced line;
    - only runs under `DEBUG`.

    Then write `seed_e2e_absence` and register it in `seed_e2e_all`.
12. [ ] **Dashboard: the feature and the catalogue.**
    - Write `src/features/absence/{schemas,api,queries}.ts` with tests: the zod schemas
      against fixture payloads, and query invalidation on report and decide.
    - Add `locales/{en,ar}/absence.json` and register the namespace in `FEATURE_CATALOGUES`.
      `i18n-namespaces.test.ts` must stay green (no static import).
13. [ ] **Dashboard: `MissedLessonCard`** on `SchedulePage`, plus `loadNamespace("absence")` in
    the `/schedule` loader. Tests: loading, error, both empty (renders nothing), the confirm
    dialog, the success announcement, the status and remedy labels, and the 409 message.
14. [ ] **Dashboard: `/staff/absence-reports`.** Add the route file, `AbsenceReportsPage`, and
    the link from `StaffHomePage`. Tests: the tabs, the row fields, the decide dialog, the
    disabled rebook option with its reason, the inline 409, and the empty state. Add the
    route to `e2e/routes/admin.ts`.
15. [ ] **e2e.** Write `e2e/teacher-absence.spec.ts` (two flows, the spec's Test plan) and the
    accounts file. Mutation-check each flow against a build with its fix reverted, then
    restore:
    - flow 1: skip the reversal call, and the "pay reversed" assertion goes red;
    - flow 2: leave `consumes_quota` true, and the rebook-card assertion goes red.
16. [ ] **Docs (meta, at close-out).** Update:
    - `docs/architecture/scheduling.md`: the uphold as a close-out entry, the event, the kinds;
    - `docs/architecture/billing.md`: reversals, credits, and payout netting for
      `pay-payout-runs`;
    - the CLAUDE.md D3 e2e table row;
    - the journal and `STATE.md`.

## Gates

- **Backend, before hand-back:** `_tools/backend-gate.sh "${WT}"`, the full gate: migrate,
  `makemigrations --check`, pytest with coverage, ruff, format and `lint-imports`. Backend CI
  also runs mypy (`plat-mypy-gate`), so the new services must be typed.
- **Dashboard, before hand-back:** `_tools/dashboard-gate.sh "${WT}"`, the full gate,
  including the bundle budget.
  - If the budget check fails only because the entry chunk is over 580,000 bytes, report the
    measured size and hand back anyway (conductor instruction).
  - Any other failure blocks.
- **Hand-back checks (runbook §3):**
  - Merge `origin/main` (never rebase) right before hand-back.
  - `gitleaks-range.sh` over `origin/main..HEAD`.
  - No floor edit (`dec-floor-ownership`).
  - Report each mutation check in the hand-back block.

## Risks

- **Bundle.** A static import from the shell, `common.json` or Home would add to the entry
  chunk. *Mitigation:* the feature lives in its own directory, imported only from route
  components; check the gate's per-chunk report.
- **"Next cycle" is a heuristic; "once" is not.** Cycles have no stored start, so a credit is
  due when a cycle ends more than a day after the missed lesson's cycle end. A plan change
  that resets the billing anchor can make it due a little earlier than a calendar "next
  cycle", but never twice: `SessionCreditApplication.credit` is unique, so the database
  refuses a second application. *Mitigation:* the rule is recorded in `billing.md`. The
  allowance read now writes (the application row); it is idempotent and tested under a race.
- **The rebook unit can be spent by the generator first.** This is existing behaviour for every
  refunded unit. The family still gets their lesson, just at the next weekly time. It is
  stated in the spec, not fixed.
- **Shared close-out files.** A conflict with `ntf-booking-notifications` lands in the same
  `_observed()`. *Mitigation:* the serialization rule above; merge `origin/main` and re-run
  the matrix.
- **Size.** Two repos, two migrations and five endpoints is the top of M. If the dashboard half
  outgrows its steps, escalate rather than cut tests. A split into two PRs per repo is the
  fallback, still inside this unit.

## Verification

- **Each step:** its failing test first, then green; the focused gate run.
- **The whole:**
  - the full backend and dashboard gates;
  - the two e2e flows green in CI, plus their mutation checks;
  - a staging click-through by the conductor: a parent reports, staff uphold each remedy, and
    the rebook card and pay state look right after a reload;
  - `hg-arabic-review` holds the spec's closure for the `absence` catalogue and the server
    strings.
