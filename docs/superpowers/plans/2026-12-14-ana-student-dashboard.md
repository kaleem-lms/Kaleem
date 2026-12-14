---
spec: docs/superpowers/specs/2026-12-14-ana-student-dashboard-design.md
status: approved
---

## Setup

Worktrees as runbook section 1 says, on `feat/ana-student-dashboard`:
`backend-ana-student-dashboard` and `dashboard-ana-student-dashboard` under
`/home/abdulkhalek/Projects/kaleem-worktrees`; this meta worktree exists. All three
dependencies (`ana-foundation`, `ana-scheduling-read-api`, `ana-session-outcomes`) are on
`origin/main` already, so there is nothing to pre-merge. Gates only through
`_tools/*-gate.sh`; brace every variable a colon follows. No migration in any app.

## Steps

### Backend

1. [x] **Window and counting (pure).** Write first, in
   `kaleem/analytics/tests/test_student_attendance.py`:
   - `test_each_outcome_lands_in_its_row` (held, student_absent, teacher_absent,
     cancelled, scheduled-and-ended, completed-with-no-outcome);
   - `test_a_lesson_ending_exactly_at_window_start_is_in` / `..._one_second_before_is_out`;
   - `test_a_lesson_in_progress_is_not_counted`;
   - `test_window_start_london_spring` (now 2027-04-10 12:00 BST: a lesson ending
     2027-01-16 23:30 UTC is out), `test_window_start_london_autumn` (now 2026-12-01: a
     lesson ending 2026-09-08 23:30 UTC is in), `test_window_start_santiago_missing_midnight`
     (start = 2026-09-06 04:00 UTC);
   - `test_an_unusable_zone_falls_back_to_utc_and_warns` (`caplog`).

   Then add `kaleem/analytics/student.py`: `ATTENDANCE_DAYS = 84`, `NEXT_LESSONS = 3`,
   `zone_for(name)`, `window_start(now, zone)` (local date − 83 days, `datetime.combine`
   with `tzinfo=zone`, to UTC), and `count_attendance(rows, start)`.
   **Mutation check:** compute the start with now's fixed offset; both London tests go red.

2. [x] **`get_student_dashboard`.** Write first, in
   `kaleem/analytics/tests/test_student_dashboard.py` (fixtures from the analytics
   `conftest.py` `world`, extended with a second teacher and a child where needed):
   - `test_next_lessons_are_the_students_own_three_soonest_scheduled`;
   - `test_lessons_taught_and_childrens_lessons_are_excluded` (a student who also teaches
     and also has a child);
   - `test_an_in_progress_lesson_is_a_next_lesson`;
   - `test_130_lessons_in_the_window_are_all_counted`;
   - `test_query_count_is_the_same_for_2_and_30_lessons` (`django_assert_num_queries`
     measured once, compared);
   - `test_the_dashboard_cannot_write` (runs under `refuse_writes`; the contract test in
     `test_services_contract.py` stays green).

   Then add `Attendance`, `StudentDashboard` and the `read_only` wrapper to
   `kaleem/analytics/services.py` (one `__all__` entry), paging `session_history(role=
   "student", before=now, limit=100)` until the oldest row's `ends_at < start`.
   **Mutation check:** drop `role="student"` and the exclusion test goes red.

3. [x] **Endpoint.** Write first, `kaleem/analytics/tests/test_student_dashboard_api.py`:
   exact keys and values for a seeded student; 403 `permission_denied` for teacher,
   parent and staff-without-student accounts; 403 `not_authenticated` signed out; 405 on
   `POST`; the URL starts `/api/v1/analytics/`. Then add `StudentDashboardView` (profile
   check through `identity_services.get_profile_types`), `StudentDashboardSerializer` and
   `path("student/dashboard/", ...)` in `kaleem/analytics/api/urls.py`. The API
   versioning test stays green.

4. [x] **e2e fixture.** Add three accounts to `identity/management/commands/seed_e2e.py`
   (`e2e.learning.teacher@`, `e2e.learning.student@`, `e2e.learning.empty@kaleem.test`;
   a `_seed_learning_accounts` method next to `_seed_closeout_family`) and extend
   `test_seed_e2e.py`. Write `scheduling/tests/test_seed_e2e_learning.py` first (refuses
   with `DEBUG=False`; exact rows per state; a re-run converges; the empty student has no
   session and no open match request), then
   `scheduling/management/commands/seed_e2e_learning.py`: the teacher/assignment set-up
   `seed_e2e_close_out` uses, then the spec's 12 lessons created directly, with the
   generated ones removed. Append `seed_e2e_learning` to `config/e2e_seeds.txt`.

5. [x] **Backend full gate:** `_tools/backend-gate.sh <wt>` (migrate, makemigrations
   --check, pytest with coverage, ruff, format, lint-imports). Add one `ISSUES.md` line
   (meta) for the duplicated `zone_for`.

### Dashboard

6. [x] **API and query.** Write first `src/features/analytics/student/api.test.ts`
   (parses the payload; refuses a missing key, a negative count, a non-integer id) and
   `queries.test.tsx` (key `["analytics", "student-dashboard"]`, `retry: false`). Then
   `api.ts` (zod schema, `api.get("analytics/student/dashboard/")`) and `queries.ts`.

7. [x] **Panel.** Write first `StudentDashboardPanel.test.tsx`: cards for the listed ids
   only, in id order, unknown id skipped; a lesson the API did not list is not shown;
   attendance sentence with formatted numbers; unrecorded line present at 1 and absent
   at 0; both empty states (with the `/schedule` link); one alert whose retry refetches
   both queries; skeletons with `aria-busy`; two `h3`s; `onCancelled` invalidates the
   dashboard key. Then `StudentDashboardPanel.tsx` and `locales/{en,ar}/learning.json`
   (all six Arabic plural forms), and register `learning` in `FEATURE_CATALOGUES`.

8. [x] **Mount.** Extend `src/routes/_authed/index.test.tsx`, which already covers
   `homeContent` and `HOME_SECTIONS` (the student entry renders the panel; teacher and
   parent sections do not), and `src/lib/i18n-namespaces.test.ts` (the Home loader loads
   `learning`, `booking`, `reschedule` for a student and none of them for a
   teacher-only account). Then set `Panel` in `sections.ts` and extend the loader in
   `src/routes/_authed/index.tsx`.

9. [x] **e2e.** `e2e/accounts/learning.ts` (emails equal the seed's constants) and
   `e2e/home-learning.spec.ts` with the spec's two flows; register the accounts where
   `fixtures.ts` collects them. Confirm `home.spec.ts`, `arabic-sweep.spec.ts` and
   `reflow.spec.ts` still pass for `/` as the base student (the panel now renders there).
   Optional local run in an e2e slot; CI is the authority.

10. [x] **Dashboard full gate:** `_tools/dashboard-gate.sh <wt>` (tsc, lint, coverage,
    build, built-CSS check, bundle budget).

### Hand-back

11. [x] Merge `origin/main` into each feature branch (never rebase), re-run both full
    gates, then the runbook section 3 checks: clean tree, `gitleaks-range.sh` CLEAN, no
    floor touched. Commit with explicit paths, `PIP_CONFIG_FILE=/dev/null`. Hand-back
    block names the mutation checks from steps 1 and 2.

Close-out notes for the conductor: a D3 row (`analytics` — student Home: 2 flows; DST
not in e2e), `docs/architecture/` analytics section, journal line, spec `shipped`.
**hg-arabic-review** and the phone pass are owed to the final pass.

## Risks

- **Parallel ana units.** `ana-teacher-dashboard` and `ana-parent-dashboard` edit the
  same `analytics/services.py`, `api/urls.py`, `sections.ts`, the Home loader and
  `FEATURE_CATALOGUES`. All edits here are one-entry appends, and the logic sits in
  `student.py`; resolve by keeping both sides at freshness.
- **The id join.** Two queries can disagree for a moment (a cancel between fetches). The
  panel skips unknown ids and the cancel invalidates both keys; a briefly short list is
  the worst case.
- **Base student's Home changes.** The seeded `student` now gets a panel; if it carries
  lessons, `home.spec.ts`'s axe and the Arabic sweep see new content. Expected; fix the
  copy, not the sweep.
- **Seed clock.** The fixture is relative to the seed run and uses UTC, so a lesson 13
  weeks back is outside the window whatever the hour; the future lesson is 2 days out, so
  a CI run never sees it start.

## Verification

Each step's tests are red first, then green. Steps 1 and 2 are mutation-checked as
stated. Full backend and dashboard gates green before hand-back; CI's e2e job runs
`home-learning.spec.ts` and the existing Home sweeps. Staging click-through under the
programme's D9 substitute (Playwright, both themes, Arabic RTL, 320px).
