---
spec: docs/superpowers/specs/2026-12-14-ana-teacher-dashboard-design.md
status: in-progress
---

Paths use `R=/home/abdulkhalek/Projects/kaleem-worktrees`. Worktrees `${R}/backend-ana-teacher-dashboard`
and `${R}/dashboard-ana-teacher-dashboard` on `feat/ana-teacher-dashboard` (runbook §1); meta
work in `${R}/meta-ana-teacher-dashboard`. Gates only through `${R}/_tools/*.sh`. No migration,
no ADR, no floor edit, no dependency change. Merge `origin/main` (never rebase) before hand-back.

## Steps

### Backend

1. [x] **Service: tests first.** `kaleem/analytics/tests/test_teacher_dashboard.py`, using the
   existing `world` fixture (extend it with a second teacher and a parent of the student where
   needed). Write and see red:
   - `test_seven_days_start_on_the_local_today` (Kiritimati vs Pago_Pago at one `now`);
   - `test_a_lesson_across_midnight_counts_on_both_days`, `test_cancelled_is_not_counted_completed_is`;
   - `test_day_spans_on_clock_changes` parametrized: London 2026-03-29 (23 h), 2026-10-25
     (25 h), Santiago 2026-09-06 (starts 01:00 local), Cairo 2026-04-24, each with a lesson
     one minute inside and one outside the boundary;
   - `test_today_is_every_status_oldest_first`, `test_today_includes_a_lesson_running_since_yesterday`,
     `test_today_excludes_tomorrow_other_teachers_and_own_children`;
   - `test_may_complete_per_row` (started/scheduled true; future, completed, cancelled false);
   - `test_to_close_counts_the_window` (3 days old in, 8 days old out);
   - `test_naive_now_is_refused`; `test_query_count_does_not_grow_with_lessons`
     (`django_assert_num_queries` equal for 1 and 20 lessons).
   Then `TeachingDay`, `AgendaLesson`, `TeacherDashboard` and `@read_only get_teacher_dashboard`
   in `kaleem/analytics/services.py`, added to `__all__`.
   Gate: `"${R}/_tools/backend-gate.sh" "${R}/backend-ana-teacher-dashboard" kaleem/analytics`.

2. [x] **Endpoint: tests first.** `kaleem/analytics/tests/test_teacher_dashboard_api.py`: exact
   keys and values; 403 for student, parent, staff-only (`permission_denied`) and signed out
   (`not_authenticated`); 400 with field `timezone` for missing and `Mars/Olympus`; 405 on POST;
   URL under `/api/v1/analytics/`. Then `TeacherDashboardView` (`IsAuthenticated`, profile check,
   `validate_timezone`), nested serializers in `api/serializers.py` (explicit fields, as
   `AdminOverviewSerializer`), and `path("teacher/dashboard/", ...)` in `api/urls.py`.

3. [x] **Arabic catalogue.** The view's 403 string makes analytics a gettext app. Add
   `kaleem/analytics/locale/ar/LC_MESSAGES/django.po`, following the newest app catalogue
   (`kaleem/engagement/locale/ar/`) for header and committed files. `tests/test_translation_catalogs.py`
   proves it is complete and matches the source. The Arabic joins the `hg-arabic-review` batch.

4. [x] **Mutation checks**, each reverted after seeing red: bucket by start date only (the
   midnight test fails); drop `role="teacher"` (own-children test); build day starts with a
   fixed 24 h step (DST tests); drop the profile check (403 tests); count cancelled.

5. [x] **Full backend gate:** `"${R}/_tools/backend-gate.sh" "${R}/backend-ana-teacher-dashboard"`.
   Commit: `feat(analytics): teacher dashboard read and endpoint`.

### Dashboard

6. [x] **API and schema: tests first.** `src/features/analytics/teacher/api.test.ts`: parses a
   full body; rejects six days, a missing `may_complete`, an unknown outcome; `get("Africa/Cairo")`
   calls `analytics/teacher/dashboard/` with `params.timezone`. Then `api.ts`.

7. [x] **Query: tests first.** `queries.test.tsx`: the key is `["sessions", "teacher-dashboard", zone]`;
   `invalidateQueries({ queryKey: ["sessions"] })` refetches it; no retry on error. Then `queries.ts`
   and the exports in `features/analytics/index.ts`.

8. [x] **`CloseOutTarget` (booking, type only).** Narrow the prop, export the type from
   `features/booking/index.ts`, extend `index.test.ts`; a `CloseOutControl.test.tsx` case
   renders it with a bare `{ id, subject_name, may_complete }`. `pnpm tsc` proves every caller.

9. [x] **Catalogue.** `locales/{en,ar}/teacherDashboard.json` (Arabic plurals `_zero` … `_other`),
   one `FEATURE_CATALOGUES` line, update the sorted list in `i18n-namespaces.test.ts`. The Home
   loader (`routes/_authed/index.tsx`) awaits it for a teacher only; a loader test checks a
   parent never downloads it.

10. [x] **Components: tests first.**
    - `WeekStrip.test.tsx`: seven items in order, `aria-current="date"` on the first, each item's
      full accessible text, en and ar plurals (1, 2, 3, 11), and under `TZ=America/Los_Angeles`
      a `2026-12-14` cell still reads the 14th.
    - `TodayAgenda.test.tsx`: empty state; per row the control (only when `may_complete`), each
      outcome chip, Completed for a null outcome, Cancelled, nothing for a future lesson; the
      polite status after a close survives the row's refetch.
    - `TeacherDashboardPanel.test.tsx`: skeleton; error + Try again refetches; to-close link to
      `/schedule` when N > 0 and "Nothing to close" at 0; refetch at the next local midnight with
      fake timers.
    Then the three components.

11. [x] **Home.** Set the teacher `Panel` in `sections.ts`; delete `features/home/TeacherToClose.tsx`.
    Rewrite `routes/_authed/index.test.tsx` "Home To close panel" as "Home teacher dashboard":
    rendered in the Teaching region with h3 parts; requested for teacher and teacher-and-parent;
    never requested for student, parent, staff-only (with the teacher as positive control).

12. [x] **Mutation checks**, each reverted after seeing red: move the key out of `["sessions"]`;
    format the strip date without `timeZone: "UTC"`; show the control on status instead of
    `may_complete`; drop the midnight timer; mount the panel for every profile.

13. [x] **e2e.** (Written; not run locally, memory is tight and CI is the authority.)
    - New `e2e/teacher-dashboard.spec.ts` as the spec's flow 1, logging in `closeoutTeacher`,
      reading the API response with `page.waitForResponse`, expected dates computed in-page with
      an explicit `timeZone`. Header comment states what it does and does not prove.
    - `e2e/close-out.spec.ts`: rewrite flow 3 (Home agenda instead of the To close heading) and
      the header bullets; keep the retry-safe branch.
    - Optional local run in an e2e slot (runbook §2); CI is the authority.

14. [x] **Full dashboard gate:** `"${R}/_tools/dashboard-gate.sh" "${R}/dashboard-ana-teacher-dashboard"`.
    Commit: `feat(analytics): teacher dashboard on Home`.

### Meta

15. [x] `docs/architecture/analytics.md`: the new read and endpoint (committed). The
    `CLAUDE.md` D3 table row (`analytics` — teacher dashboard: 1 new flow, close-out flow 3
    rewritten) is handed to the conductor in the hand-back, and `CLAUDE.md` is not edited
    on this branch.

16. [ ] Merge `origin/main` into each feature branch, re-run both full gates, hand back.

## Risks

- **Skipped or doubled local midnights.** Covered by the four clock-change cases; zoneinfo's
  `fold=0` maps a skipped midnight to the transition instant, verified for Santiago and Cairo.
- **The `["sessions"]` prefix** also refetches the dashboard after session mutations that are
  not about teaching, such as a teacher-and-parent cancelling a child's lesson. That costs one
  extra GET; the reason is written down in `queries.ts`.
- **close-out.spec timing:** `absent` must still be running when flow 3 runs, as flows 2 and 3
  already require today. No new constraint.
- **Shared e2e teacher:** the strip flow reads the close-out teacher while `close-out.spec.ts`
  closes lessons. Closing changes no count, and the flow asserts against the response it captured.
- **Arabic plurals:** six forms; a missing one falls back silently. The parity test plus an
  explicit `_two`/`_few` case catch it.

## Verification

Each step's focused gate goes red before its code and green after. Both full gates are green,
mutation checks recorded in the commit bodies, CI green including both e2e shards, and the
D9 staging click-through (`dec-d9-substitute`): close-out teacher on `/` in light and dark,
Arabic RTL and 320 px.
