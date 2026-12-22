---
spec: docs/superpowers/specs/2026-12-17-asm-admin-oversight-design.md
status: built, awaiting landing
---

Worktrees: `backend-asm-admin-oversight` and `dashboard-asm-admin-oversight` on
`feat/asm-admin-oversight` (runbook section 1). Gates run only through `_tools/backend-gate.sh`
and `_tools/dashboard-gate.sh`. No coverage floor is edited (`dec-floor-ownership`). Every
regression test below is mutation-checked: revert the fix, see red, restore.

## Steps

### Backend (`backend-asm-admin-oversight`)

1. [x] **Scheduling read `held_session_ids_between(start, end)`.**
   - Tests first, in `kaleem/scheduling/tests/test_held_session_ids_between.py`: held lessons
     starting in `[start, end)` are in, the end instant is out; `scheduled`, `student_absent`,
     `teacher_absent` and cancelled are out; naive instants, `end <= start` and more than 31
     days raise `ValidationError`.
   - Then the function in `scheduling/services.py`, beside `held_session_ids_in_window`.
2. [x] **Migration 0003: `StaffChange` and `SessionReport.corrected_at`.**
   - Tests first, in `kaleem/assessment/tests/test_staff_change_model.py`: each `CHECK` at the
     database (`IntegrityError`): a rating action with a report, a correction without
     `previous_content`, an empty reason, a 501-character reason; a valid row of each kind saves;
     deleting the rating or the report deletes its rows; deleting the actor sets `actor` NULL.
   - Then the model, the field and `makemigrations assessment` (`0003_staff_changes`); the gate's
     `makemigrations --check` must be clean.
3. [x] **`ReportInfo.corrected_at`.**
   - Tests first: `corrected_at` is `None` on a new report and present in the bodies of
     `GET sessions/<id>/report/`, `reports/` and the Home `latest_reports` path
     (`tests/test_api_reports.py`, `tests/test_api_report_views.py` additions).
   - Then the DTO field (last, default `None`), `_report_info`, and `ReportSerializer`.
3a. [x] **Staff read reports only through the audited staff routes.**
   - Tests first (`tests/test_staff_read_rule.py`, and the existing tests that listed staff as a
     reader of the family routes are changed to expect the refusal): a staff-only account gets
     403 from `GET sessions/<id>/report/`, an empty 200 from `GET reports/?student=` and nothing
     from `latest_reports`/`can_read_report`/`reports_for_student`, as `stranger` does; a staff
     user who is the lesson's teacher or the student still reads. Watch them fail.
   - Then drop `is_staff` from `_sees_every_report_of` and from `latest_reports`. Mutation-check
     each by restoring the clause.
4. [x] **Staff reads in services.**
   - Tests first, in `kaleem/assessment/tests/test_staff_services.py`:
     - `staff_unreported(now=)`: the 30-day bounds, reported sessions left out, `window_open`
       on both sides of the 7-day edge, oldest first, 200 rows plus `truncated`;
     - `staff_rating_summaries()`: distribution, `count`, `students`, `hidden`, `average`
       `None` when every rating is hidden, `teacher_sees_average` false at a child plus parent
       plus one other student and true at 3 students, teacher-to-student ratings ignored;
     - `staff_teacher_ratings(teacher_id, before=, limit=)`: newest first, keyset, `rated_by`,
       `has_report`, the comment returned, `limit` outside 1 to 100 refused, a user without a
       teacher profile `NotFoundError`;
     - `staff_report(session_id)`: `NotFoundError` with no report; corrections newest first;
     - a constant query count at 1 and 5 rows for each list (`django_assert_num_queries`).
   - Then the four services and their frozen DTOs.
5. [x] **Staff writes in services.**
   - Tests first, in `kaleem/assessment/tests/test_staff_writes.py`:
     - `staff_set_rating_hidden`: hide writes one `rating_hidden` row with actor and stripped
       reason; show writes `rating_shown`; the same state writes nothing; a teacher-to-student
       rating and an unknown id are `NotFoundError`; a blank or 501-character reason is
       `ValidationError` with nothing written; `teacher_rating_summary` drops the hidden rating
       (**mutation-check:** the service not saving `hidden` turns it red); a family's later
       `record_rating` keeps it hidden;
     - `staff_correct_report`: succeeds 30 days after the lesson, where `save_report` raises
       `ConflictError`; the row's `previous_content` equals the old content; `corrected_at` set;
       `author_id` unchanged; invalid content or reason writes nothing; identical content writes
       nothing (**mutation-check:** storing the new content as `previous_content` turns it red).
   - Then both services, each in `transaction.atomic()` with `select_for_update()` on the row.
6. [x] **Routes.**
   - Tests first, in `kaleem/assessment/tests/test_api_staff.py`, with
     `APIClient(enforce_csrf_checks=True)` for the PUTs:
     - 403 for a teacher, a parent and a student on all six (the server's `IsStaff`), 403
       without a CSRF token on the PUTs;
     - each body's shape, Arabic `subject_name`, 400/404/415;
     - per ADR-0069 decision 7: each GET writes one `StaffRead` with the action and the subjects
       named in the spec; an empty list writes none; with `staff_reads.record` patched to raise,
       the request fails and no body is sent; the visibility PUT writes no `StaffRead`.
   - Then `api/staff_views.py`, serializers, and the six paths in `api/urls.py` under `staff/`.
     `test_api_versioning_is_enforced.py` must stay green.
7. [x] **Personal data.**
   - Tests first, in `tests/test_personal_data.py`: the export rows for the report's student and
     author and for the rater (no staff id anywhere), nothing about hidden ratings in the
     teacher's export, erase cascades and the actor's `SET_NULL`, and the contract helper
     (`assert_hooks_honour_contract`) with `StaffChange` seeded.
   - Then `personal_data.py` and `MODELS`.
8. [x] **e2e fixture.**
   - `identity/management/commands/seed_e2e.py`: `e2e.oversight.teacher@kaleem.test`,
     `e2e.oversight.student@kaleem.test`.
   - `scheduling/management/commands/seed_e2e_oversight_lessons.py`, modelled on
     `seed_e2e_assessment_lessons`: four held lessons at now minus 4, 3, 2 and 1 days, on a
     weekly window no other seed uses (grep every `WINDOW` in the seeds first).
   - `assessment/management/commands/seed_e2e_oversight.py`: reports on the first three lessons,
     family ratings 5 and 1 on the first two, and the reset of `hidden`, `corrected_at`, report
     text and `StaffChange` rows for these sessions only. Both DEBUG-guarded.
   - Append both to `config/e2e_seeds.txt`. Tests: `tests/test_seed_e2e_oversight_lessons.py`
     and `tests/test_seed_e2e_oversight.py` (states, idempotent on a second run, nothing outside
     these accounts touched).
9. [x] **Full backend gate** (`backend-gate.sh <wt>`): migrate, `makemigrations --check`, pytest
   with coverage at or above the floor, ruff, ruff format, `lint-imports` (no contract change).

### Dashboard (`dashboard-asm-admin-oversight`)

10. [x] **API layer.** Tests first: `src/features/admin/assessment/schemas.test.ts` (each response
    parses; a bad shape fails) and `queries.test.tsx` (the invalidations named in the spec). Then
    `api.ts`, `queries.ts`, `schemas.ts`, `test-fixtures.ts`; `corrected_at` added to the
    assessment report schema as `nullable().optional()`.
11. [x] **Catalogue.** `src/locales/{en,ar}/staffAssessment.json`; the parity gate must pass;
    `staffAssessment` added to the `/staff` layout loader and the namespace registry.
12. [x] **`/staff/assessment`.** Tests first: `UnreportedList.test.tsx` and
    `TeacherRatingsTable.test.tsx` (loading, empty, error and retry, rows, truncated note, the
    window label both ways, "Teacher sees" both ways, accessible star labels); then the
    components, `StaffAssessmentPage.tsx` and `src/routes/_authed/staff/assessment/index.tsx`.
13. [x] **Teacher page.** Tests first: `TeacherRatingList.test.tsx` and
    `VisibilityDialog.test.tsx` (Hidden badge, Hide vs Show, reason required and its 500 limit,
    a 400 under the field, the toast, focus back to the trigger, Show more); then the components
    and `staff/assessment/teachers.$teacherId.tsx`.
14. [x] **Correction page.** Tests first: `ReportForm.test.tsx` gains staff-mode cases (no stars,
    never locked, reason required, the reason's 400 placement, save calls the staff PUT) while
    every teacher-mode test stays unchanged; `ReportCorrection.test.tsx` (no-report state,
    history, 404). Then the `mode` prop, the component and `staff/assessment/reports.$sessionId.tsx`.
15. [x] **Links and marker.** Tests first: `ReportDetail` shows "Corrected by kaleem staff on
    {date}" only with `corrected_at`; `StaffOverviewPanel`'s unreported tile is a link to
    `/staff/assessment`; `StaffSessionsTable` has a Report link on held rows only; the staff home
    card. Then the changes.
16. [x] **e2e.** `e2e/accounts/oversight.ts` (must match the seed's emails);
    `e2e/assessment-oversight.spec.ts`, the four serial flows in the spec; `/staff/assessment`
    in `e2e/routes/admin.ts`, the two detail routes in `NOT_SWEPT` with their covering flow.
    Mutation-check flow 1 against a build whose hide service does not save `hidden`.
17. [x] **Full dashboard gate** (`dashboard-gate.sh <wt>`): tsc, lint, coverage, build, the
    built-CSS colour check; `routeTree.gen.ts` committed.

### Meta (this worktree)

18. [x] `docs/architecture/assessment.md` (staff routes, `StaffChange`, `corrected_at`, the
    personal-data points; remove the "not here yet" line) and `scheduling.md` (the new read);
    status of this spec and plan. The D3 row for `CLAUDE.md` is handed to the conductor with
    the unit.

## Risks

- **A shared seed window.** A weekly window that overlaps another entitled student turns into a
  match offer (the manifest's rule 2). Grep every `WINDOW` before choosing, and assert in the seed
  test that the oversight teacher has exactly one assignment.
- **Parallel e2e workers.** Flow 1 reads an average; only the oversight accounts' ratings can move
  it, and no other spec uses them. Flow 1 restores the rating it hides so a retry converges; the
  seed resets everything else.
- **`ReportForm` grows a mode.** Teacher-mode tests are not edited, so a regression there goes
  red. If the staff mode needs more than the prop and the save path, stop and raise it rather
  than refactor the form (D10).
- **The unreported read** loads up to a month of held-session ids. Fine at today's volume; if it
  grows, the scheduling read can take a teacher filter later (ISSUES.md, not here).
- **The migration** is additive and the previous release never touches the new table or column,
  so the blue-green window is safe.

## Verification

- Each step: its focused tests red first, then green (`backend-gate.sh <wt> <test path>`,
  `dashboard-gate.sh <wt> <test path>`), and the named mutation checks red with the fix reverted.
- Whole unit: both full gates green; `gitleaks-range.sh` clean over `origin/main..HEAD` in each
  repo; e2e green in CI (the authority), the spec's file named in the run log.
- D9: staging deploy, then the agent click-through as staff in both themes, Arabic RTL and 320px
  (`dec-d9-substitute`); `hg-arabic-review` and `hg-phone-pass` stay owed.

## Mutation checks run

Each change below was made to the built code, the named test seen red, and the code restored.

| Change | Red |
| --- | --- |
| Staff audience clause restored on the one-lesson and list reads | `test_staff_read_rule.py` (3 tests) |
| Staff audience restored in `latest_reports` | `test_staff_read_rule.py`, `test_latest_reports.py` (3) |
| The hide does not save `hidden` | `test_staff_writes.py` (6); e2e flow 1 (average stayed 3.0) |
| A correction keeps the new content as `previous_content` | `test_staff_writes.py`, `test_api_staff.py` (3) |
| `corrected_at` not set, or not read into the report | `test_staff_writes.py`, `test_api.py`, `test_api_staff.py` |
| Reported sessions left in the unreported list | `test_staff_services.py` |
| Hidden ratings counted in the summaries | `test_staff_services.py` (3) |
| Held ids ignore the outcome | `test_held_session_ids_between.py` (4) |
| A staff read not recorded (teacher ratings; report) | `test_api_staff.py` |
| The visibility route open to any signed-in user | `test_api_staff.py`: the route-refuses-before-the-service test (added because the service's own refusal kept the other tests green) |
| A staff actor not cleared on erasure | `test_personal_data.py` (2) |
| The ratings table's box not containing its hidden labels | `reflow.spec.ts` and `arabic-sweep.spec.ts`, staff, 320px |
