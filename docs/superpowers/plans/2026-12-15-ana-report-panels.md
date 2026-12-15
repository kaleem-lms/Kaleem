---
spec: docs/superpowers/specs/2026-12-15-ana-report-panels-design.md
status: approved
---

## Setup

Worktrees as runbook section 1 says, on `feat/ana-report-panels`:
`backend-ana-report-panels` and `dashboard-ana-report-panels` under
`/home/abdulkhalek/Projects/kaleem-worktrees`. This meta worktree exists. Every dependency
is on `origin/main`: the three dashboards, asm-report-api and asm-e2e-fixtures (backend
48687e5, dashboard a75a8d8). Nothing needs pre-merging. Run gates only through
`_tools/*-gate.sh`, and brace every variable a colon follows. **No migration** in any app,
so `makemigrations --check` must stay clean. Do not touch any coverage floor.

## Steps

### Backend

1. [ ] **`assessment.services.latest_reports`.** Write these tests first, in the new
   `kaleem/assessment/tests/test_latest_reports.py`:
   - `test_newest_report_per_student_by_id` (two students, two reports each);
   - `test_student_with_no_report_is_absent`;
   - `test_parent_gets_own_children_only` (another family's child id passed in is dropped);
   - `test_student_gets_self_only`;
   - `test_teacher_only_viewer_gets_nothing`, even for their own current student;
   - `test_staff_get_any_student`;
   - `test_anonymous_gets_nothing`;
   - `test_query_count_same_for_1_and_5_students` (measure once, then compare).

   Then add `latest_reports(viewer, student_ids) -> dict[int, ReportEntry]`. It reads
   allowed ids through one `identity_services.get_children(viewer.id)` read plus self, or
   any id for staff. It makes one `SessionReport` query with
   `order_by("student_id", "-id").distinct("student_id")` and one
   `scheduling_services.sessions_by_id`.
   **Mutation check:** drop the allowed-ids filter, and `test_parent_gets_own_children_only`
   goes red.

2. [ ] **Analytics reads.** Write these tests first:
   - `test_student_dashboard.py`: `test_last_report_is_the_newest`,
     `test_last_report_none_without_reports`,
     `test_report_on_a_lesson_the_user_taught_is_not_theirs`. The existing query-count test
     keeps its "same for 2 and 30" shape.
   - `test_family_overview.py`: `test_each_child_has_own_last_report`,
     `test_other_familys_report_never_appears`, `test_co_parents_see_the_same_report`.
     Update `test_query_count_constant_one_vs_three_children` to the new constant: 4 + 3,
     with the number confirmed by measurement.
   - `test_teacher_dashboard.py`: `test_reports_due_matches_assessment`,
     `test_filed_report_leaves_reports_due`,
     `test_student_absent_scheduled_and_expired_are_not_due`,
     `test_teacher_parent_gets_teaching_rows_only`.

   Then extend `StudentDashboard`, `ChildOverview` and `TeacherDashboard` in
   `kaleem/analytics/services.py`. `get_family_overview` makes one `latest_reports` call
   for all children. All three stay `@read_only`, so `test_services_contract.py` stays
   green unchanged.
   **Mutation check:** pass `[]` to `latest_reports` in the family read, and
   `test_each_child_has_own_last_report` goes red.

3. [ ] **Wire shapes.** Write these tests first, in `test_student_dashboard_api.py`,
   `test_family_overview_api.py` and `test_teacher_dashboard_api.py`:
   - The exact keys of the new fields.
   - Student content is exactly `{schema_version, covered, focus}`, with no
     homework, plan or passage.
   - Family `last_report` is exactly `{session_id, starts_at, subject_name}`.
   - `subject_name` is translated under `HTTP_ACCEPT_LANGUAGE="ar"`, using a subject whose
     name has an entry in curriculum's catalog.

   Then, in `kaleem/analytics/api/serializers.py`, add a local `SubjectNameField`
   (`pgettext("subject name", …)`, as assessment's), `LastReportSerializer` (row shape,
   content cut), `ChildLastReportSerializer` and `ReportDueSerializer`, and wire them into
   the three existing serializers. Add one `ISSUES.md` line in meta: the Today agenda's
   `subject_name` is sent untranslated.

4. [ ] **Backend full gate:** `"${R}/_tools/backend-gate.sh" "${WT}"`. That runs migrate,
   `makemigrations --check`, coverage at the floor, ruff, ruff format and lint-imports. No
   contract change is expected.

### Dashboard

5. [ ] **Schemas.** Write tests first in `src/features/analytics/{student,family,teacher}/api.test.ts`.
   Each schema accepts the new field, both populated and null/empty, and refuses its
   absence. Then extend the three zod schemas. The student `last_report` is parsed into
   `ReportEntry` from `@/features/assessment/schemas`.

6. [ ] **Student block.** Write tests first in `StudentDashboardPanel.test.tsx`:
   - the Last session report h3 follows Attendance;
   - `ReportRow` links to `/assessments/reports/<id>?student=<me.id>`;
   - the empty state shows "No session reports yet".

   Then add the block, reusing `ReportRow` in a one-item `ul`. In
   `src/routes/_authed/index.tsx`, load `assessment` for a student. The test for that goes
   in `index.test.tsx`: a student loads it, and a teacher-only or parent-only account does
   not.

7. [ ] **Parent line.** Write tests first in `src/features/home/FamilyChildren.test.tsx`:
   the date and subject show; the link targets the report with `?student=<childId>`; its
   accessible name includes the child's name; "No report yet" shows when there is none.
   Then extend `ChildCard.tsx`.

8. [ ] **Teacher block.** Write tests first in the new
   `src/features/analytics/teacher/ReportsDue.test.tsx`:
   - the count is in the h3;
   - five rows show, oldest first, each with `<time dateTime>`;
   - "and 2 more" shows for seven rows;
   - "No reports waiting" shows at zero;
   - Arabic plural forms render through `Intl.NumberFormat`.

   Then add `ReportsDue.tsx` and mount it after To close in `TeacherDashboardPanel.tsx`.

9. [ ] **Copy.** Add the keys to `src/locales/{en,ar}/learning.json`, `familyHome.json` and
   `teacherDashboard.json`, with full plural sets. The parity, terminology ("session") and
   key-usage tests must pass. Mark the Arabic as a draft for `hg-arabic-review`.

10. [ ] **e2e.** Write the new `e2e/report-panels.spec.ts`, serial, with the three flows in
    the spec. Use the accounts from `e2e/accounts/assessment.ts` and the filed text
    `"E2E panel report notes"`, which contains no fixture text. Follow these rules:
    - Find the teacher's row by the `heldUnreported` `starts_at` taken from the
      `analytics/teacher/dashboard/` response.
    - Send the PUT with `page.request`, with `X-CSRFToken` taken from the cookie.
    - Never count a list.
    - Flows 2 and 3 assert on the report id the response names, which must be at least the
      PUT's id.
    - Run axe in both themes on `/` as `asmStudent`, and assert that `color-contrast` ran.

    If the local e2e slot is free, run it (runbook section 2). CI is the authority.
    **Mutation checks**, on a rebuilt stack:
    - Analytics returning `last_report=None`: flows 2 and 3 go red.
    - Teacher `reports_due` ignoring the reported filter: flow 1 goes red.

11. [ ] **Dashboard full gate:** `"${R}/_tools/dashboard-gate.sh" "${WT}"`. That runs tsc,
    lint, coverage, build and the built-CSS check. Report the
    `check-bundle-budget.mjs` before and after.

### Meta

12. [ ] **Docs.**
    - `docs/architecture/analytics.md`: the three new fields.
    - `docs/architecture/assessment.md`: `latest_reports` and its audience subset.
    - The CLAUDE.md D3 table: one `analytics`/`assessment` report-panels row, stating what
      is covered and what is not (as the spec's e2e section says).
    - The `ISSUES.md` line from step 3.
    - The spec status goes to in-progress, then shipped at /ship.

13. [ ] **Hand-back.** `git merge origin/main` (never rebase) in both submodule worktrees,
    re-run both full gates, run `gitleaks-range.sh`, then the floor-touch grep and the
    hand-back block (runbook section 3).

## Risks

- **`DISTINCT ON` is Postgres-only.** The gate and CI run Postgres 18, as production
  does, so this is acceptable. If review objects, the fallback is a `Subquery` of
  `Max("id")` per student, which is still constant in queries.
- **Coupling with asm-teacher-report-ui.** That unit will file a report on `toClose`, which
  is newer than ours. Flows 2 and 3 compare report ids rather than texts, so they hold
  whichever unit lands first. Its spec must add the write link to `ReportsDue` and
  invalidate the teacher dashboard key after a save. Both are noted in this spec's Out of
  scope.
- **e2e re-runs.** After the first run, `heldUnreported` stays reported until the next
  `seed_e2e_all`, because `seed_e2e_assessment` deletes reports on the teacher's lessons.
  Flow 1 treats a missing row as its own earlier write.
- **Rollback window.** A new-bundle tab during a rollback shows each panel's error state
  (the spec's expand/contract). Making the fields `.optional()` would hide a real contract
  break, so they stay required, as the teacher dashboard's do.
- **Home loader.** Loading `assessment` for students adds one lazy catalogue fetch on `/`.
  It stays inside the existing `Promise.all`.

## Verification

- Every step's tests are red before its code and green after. Each mutation check named
  above is red with its fix reverted and green with it restored, and is recorded in the
  hand-back block.
- Both full gates pass on the merged-with-main HEAD. The meta CI run includes
  `report-panels.spec.ts` (grep the run log for the file name).
- After deploy, the D9 click-through on staging uses the agent Playwright substitute
  (dec-d9-substitute). Sign in as the pool teacher, student and parent and see the three
  blocks.
