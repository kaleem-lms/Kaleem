---
spec: docs/superpowers/specs/2026-11-22-adm-overview-design.md
status: draft
---

## Setup

Worktrees are created as runbook section 1 says, on `feat/adm-overview`:

- `backend-adm-overview` and `dashboard-adm-overview` under
  `/home/abdulkhalek/Projects/kaleem-worktrees`;
- the meta worktree `meta-adm-overview`, which exists already.

Before writing any code, merge the dependency branches into `feat/adm-overview`. Never
rebase. Skip any branch that `origin/main` already contains (check with
`git merge-base --is-ancestor`).

- backend: `feat/ana-foundation`, then `feat/adm-manual-match`. The second already
  contains no-show, families and onboarding.
- dashboard: `feat/ana-foundation`, `feat/adm-manual-match`, then
  `feat/sched-teacher-no-show`. The third is needed for `/staff/absence-reports`.

Resolve conflicts by keeping both sides. If a conflict lands in a migration or in another
unit's logic, escalate. Run gates only through `_tools/*.sh`, and brace every variable
that a colon follows.

## Steps

### Backend

1. [ ] **scheduling count service.**

   Write these tests first, in `kaleem/scheduling/tests/test_staff_queue_counts.py`:

   - `test_counts_open_match_requests_only`: open counts; matched and cancelled do not.
   - `test_counts_open_absence_reports_only`: open counts; upheld and rejected do not.
   - `test_unclosed_counts_a_scheduled_lesson_once_its_window_has_ended`: at exactly
     `starts_at + CLOSE_OUT_WINDOW`.
   - `test_unclosed_ignores_a_lesson_one_second_inside_its_window`.
   - `test_unclosed_ignores_cancelled_and_completed`.
   - `test_requires_an_aware_now`.
   - `test_three_queries`.

   Then add the frozen dataclass `StaffQueueCounts` and
   `staff_queue_counts(*, now)` to `kaleem/scheduling/services.py`. Build fixtures with
   the scheduling conftest and the seed helpers the absence tests use.

2. [ ] **held sessions in their window.**

   Write `test_held_session_ids_in_window.py` first:

   - held and in the window: in;
   - `student_absent`: out;
   - `scheduled`: out;
   - held and past the window: out;
   - held and starting exactly at `now`: in;
   - a naive `now`: `ValidationError`.

   Then add `held_session_ids_in_window(*, now) -> frozenset[int]` to
   `scheduling/services.py`. The filter is `outcome="held"`, `starts_at__lte=now` and
   `starts_at__gt=now - CLOSE_OUT_WINDOW`, the same open window as `close_out_window`.

3. [ ] **billing count.**

   Write `kaleem/billing/tests/test_count_open_incidents.py` first: an open incident
   counts, and a resolved one does not. Then add `count_open_incidents() -> int` to
   `billing/services.py`.

4. [ ] **analytics service.**

   Write `kaleem/analytics/tests/test_admin_overview.py` first. Analytics tests may build
   fixtures through any module.

   - every field equals the seeded rows;
   - unreported excludes a reported lesson;
   - everything is zero on an empty database;
   - the function is in `__all__` and carries the read-only mark (the existing contract
     test then covers it);
   - 6 queries with one held lesson, 5 with none;
   - `now` defaults to `timezone.now()`.

   Then add the frozen dataclass `AdminOverview` and `@read_only get_admin_overview` to
   `analytics/services.py`, and list it in `__all__`. Imports come from
   `<module>.services` only; `test_boundaries.py` enforces that.

5. [ ] **endpoint.**

   Write `kaleem/analytics/tests/test_staff_overview_api.py` first:

   - staff get 200 with exactly the five keys and the seeded values;
   - a teacher, a parent and an anonymous user get 403, and the body carries `error_code`;
   - `StaffRead.objects.count()` is unchanged after a staff GET;
   - POST is refused (405).

   Then add `analytics/api/serializers.py` (`AdminOverviewSerializer`),
   `analytics/api/views.py` (`StaffOverviewView`, `permission_classes = [IsStaff]`) and
   the path `staff/overview/` in `analytics/api/urls.py`. The URL-versioning test then
   covers the route.

6. [ ] **mutation checks.** Each regression test must fail when its rule is broken:

   - flip `<=` to `<` on the unclosed boundary;
   - drop the `reported_session_ids` subtraction;
   - drop `@read_only`;
   - swap `IsStaff` for `IsAuthenticated`.

   Each must turn a test red. Restore, then run the full `backend-gate.sh`: ruff, mypy,
   `lint-imports`, `makemigrations --check` (no migration expected) and coverage. Never
   edit the floor.

### Dashboard

7. [ ] **API and query.**

   Write `src/features/admin/overview/api.test.ts` and `queries.test.tsx` first:

   - the schema parses the five integers;
   - it rejects a missing key and a string count;
   - the path is relative (`analytics/staff/overview/`).

   Then write `api.ts` and `queries.ts`, using `staffOverviewQueryKey` and
   `retry: false`.

8. [ ] **catalogue.**

   - Add `src/locales/{en,ar}/staffOverview.json` and one `FEATURE_CATALOGUES` entry.
   - Add `home.sections.staff` to both `common.json` files.
   - Update the "what stays in the entry chunk" list in `i18n-namespaces.test.ts`.
   - The parity test covers both locales.

9. [ ] **panel.**

   Write `StaffOverviewPanel.test.tsx` first:

   - loading tiles carry `aria-busy`;
   - the error state's "Try again" refetches;
   - success shows five labelled numbers;
   - `0` renders;
   - only "Waiting students" and "Teacher no-show reports" are links, with the right
     hrefs;
   - Arabic renders with `dir="rtl"` and Arabic-locale digits;
   - axe (jsdom) passes.

   Then build the panel with `ui` primitives and token utilities only.

10. [ ] **registry and loader.**

    Extend `src/routes/_authed/index.test.tsx` and the `sections.ts` tests first:

    - staff see a "Staff" `h2` after Shortcuts;
    - a non-staff user and `is_staff` absent both mean no section;
    - the staff section claims no Shortcuts tiles;
    - the loader loads `staffOverview` for staff only.

    Then append the entry to `HOME_SECTIONS`, and add a loader to `routes/_authed/index.tsx`
    that calls `ensureAuthed` and loads the namespace only when `is_staff === true`.

11. [ ] **e2e.** Add `e2e/home-staff.spec.ts` with the COVERED and NOT COVERED header the
    other specs carry. It needs no new seed. Three flows:

    - Read the endpoint, open Home, and assert the five numbers. Follow "Waiting
      students", count the rows, return to Home, reload, and assert the number equals the
      rows. Do the same for "Teacher no-show reports".
    - Axe on Home as staff, light and dark.
    - A teacher sees no "Staff" heading, and the endpoint answers them 403.

    Read the API base off a real app request, as `staff-matching.spec.ts` does.

12. [ ] **mutation checks.**

    - Render a constant instead of the count, and drop the `is_staff` check: both must
      fail vitest.
    - Point the waiting-students link at the wrong route: the e2e must fail.

    Then run the full `dashboard-gate.sh` (Node 22): tsc, lint, coverage, build, the
    bundle budget and built colours. Initial JS may grow by at most 3,000 bytes; read the
    budget line in the output.

### Docs (meta)

13. [ ] Update `docs/architecture/analytics.md`: `get_admin_overview`, the endpoint, the
    count definitions, and why no `StaffRead` row is written. Note the two new public
    services in `scheduling.md` and `billing.md`. Draft the CLAUDE.md D3 row as
    `_ops/d3-adm-overview.md` for the conductor; this unit does not edit CLAUDE.md. Add a
    journal line.

Finally, merge `origin/main` into each feature branch (never rebase), re-run both full
gates, and commit with explicit paths.

## Migrations

None. `makemigrations --check` must stay clean.

## e2e budget

The three flows should take about 20 s in CI. The suite runs on one worker, so nothing
else changes the queues mid-flow.

## Risks

- **R1: dependency branches move or conflict.** The three dashboard branches all edit
  `staff/index.tsx`, the locale lists and `routeTree.gen.ts`. Fallback: regenerate the
  route tree, resolve the locale lists by script, and escalate a logic conflict. If
  `feat/sched-teacher-no-show` cannot be merged cleanly, ship the absence tile without a
  link, and add the link when that branch lands.
- **R2: the match count disagrees with the waitlist.** The waitlist reconciles on open
  and the overview cannot (spec, "The match count may run behind the list"). The e2e
  compares the two only after the reconcile and a reload, so it does not flake.
- **R3: the write guard trips.** A service used here might take a row lock or write.
  Tests in step 4 run under the real guard, so this fails in CI rather than in
  production. Do not bypass the guard; change the service, or escalate.
- **R4: bundle growth.** The panel's copy lives in a lazy namespace. If initial JS
  still grows by more than 3,000 bytes, lazy-load the panel component before asking for
  room.
- **R5: query cost.** The counts use the existing indexes:
  `MatchRequest(status, subject)`, `TeacherAbsenceReport(status, reported_at)` and
  `Session(status, starts_at)`. `held_session_ids_in_window` is bounded by 7 days of
  lessons.

## Verification

- Backend:
  - `backend-gate.sh` is green;
  - the contract and boundary tests stay green with the new service;
  - every step-6 mutation turns a test red.
- Dashboard:
  - `dashboard-gate.sh` is green within the budget;
  - every step-12 mutation turns a test red.
- e2e: green in CI. Read the log for `home-staff.spec.ts`.
- Staging (conductor, dec-d9-substitute):
  - as the staff pool account, Home's Staff section in both themes, in Arabic RTL and at
    320px;
  - both links reach their pages;
  - a non-staff pool account sees no section.
