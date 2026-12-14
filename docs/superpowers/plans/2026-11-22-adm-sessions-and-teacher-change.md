---
spec: docs/superpowers/specs/2026-11-22-adm-sessions-and-teacher-change-design.md
status: approved
---

Worktrees are created per runbook section 1:

- `backend-adm-sessions-and-teacher-change`
- `dashboard-adm-sessions-and-teacher-change`

Both are on branch `feat/adm-sessions-and-teacher-change`.

**Before the first code step:**

- **`adm-families-and-subscriptions` must have merged.** `platform.staff_reads` comes from
  it. Until it has, escalate rather than stub it.
- **Owner answers to spec Q1 to Q6 must be recorded.** A different answer to Q1 or Q2
  changes steps 3 and 4.

**Each step** starts with a failing test, then the code. Every regression test is
mutation-checked: revert the fix and see it go red.

## Steps

### Backend

1. [x] **Model and migration.**
   - Test first: `TeacherAssignment.ended_by` is nullable and goes to NULL when the
     staff user is deleted.
   - Add the field and `scheduling/0015_teacherassignment_ended_by`, which is additive.
   - Prove it with `makemigrations --check`.
2. [x] **`curriculum.services.teacher_ids_for_subject`.** Test first in
   `kaleem/curriculum/tests/test_services.py`: it returns only teachers of that subject,
   in one query.
3. [x] **`booking.cancel_with_unit_returned`.**
   - Test first in `test_booking_cancel.py`. A staff actor cancels a lesson 2 hours ahead,
     and the result is:
     - `consumes_quota=False` and `cancelled_by` set to staff;
     - no billing earning line;
     - the rooms ended;
     - one `session_cancelled` published.
   - Then add a keyword to `_apply_cancellation`, so the refund happens when
     `is_teacher or unit_returned`.
4. [x] **`matching.end_assignment(actor, assignment_id, *, now=None)`.**
   - Tests first, in a new `tests/test_teacher_change.py`. These are every
     `end_assignment` bullet in the spec's test plan:
     - the slot regression: the same teacher can claim the same time again;
     - a started lesson is untouched, and it can still be closed out;
     - quota rises;
     - no generation afterwards;
     - 404 and 409;
     - a non-staff actor gets `PermissionDeniedError`;
     - `sync_match_requests` reopens the request.
   - Then implement, under one `transaction.atomic`:
     - lock the student's ACTIVE assignments ordered by id, the `generate_sessions`
       device;
     - re-check the status;
     - end the slot and the lessons through step 3;
     - set the status.
5. [x] **`matching.change_teacher(actor, assignment_id, teacher_id, *, now=None)`.**
   - Tests first:
     - it creates the new assignment;
     - `list_assignments_for` shows it;
     - a later `claim_slot` generates lessons up to the returned units;
     - the four 400 refusals leave the old assignment ACTIVE.
   - Then implement it on top of `end_assignment` in the same transaction, re-checking
     `is_eligible(teacher, old.source_request, today)` inside the transaction.
6. [x] **Notification kinds.**
   - Tests first:
     - the four kinds are registered in `SchedulingConfig.ready()`;
     - `end_assignment` and `change_teacher` call `notify` with the right recipients
       (`identity.get_parent_user_ids`), `subject` and `dedupe_key`;
     - under `django_capture_on_commit_callbacks`, nothing is sent on a rollback.
   - `apps.py` is a shared file: keep `sched-teacher-no-show`'s kinds on merge.
7. [x] **`matching.teacher_candidates(assignment_id, reference_date)`.**
   - Tests first: eligible teachers only, never the current one, sorted by overlap and
     then name.
   - Then implement: `teacher_ids_for_subject` → `_passes_hard_filters` per teacher, the
     same rule as `is_eligible`.
8. [x] **`services.staff_sessions` and `services.staff_search_assignments`.**
   - Tests first:
     - the window, filter and 200-row truncation;
     - `cancelled_by_role` for each of the four actors;
     - search on name and email for both sides, case-insensitive, active only;
     - `upcoming_count` and `weekly_slot`;
     - 20 rows and `truncated`.
9. [x] **Staff API** (`api/staff_views.py`, `api/staff_serializers.py`, `api/urls.py`).
   - Tests first, in `tests/test_staff_api.py`:
     - the permission matrix on all five routes;
     - one `StaffRead` per GET that names people, with the exact subjects, and none for
       an empty result;
     - a patched `staff_reads.record` that raises gives a 500 with no body leak;
     - `q` bounds; the 201 and 204 bodies; 409 on a second change.
   - `test_api_versioning_is_enforced` covers the routes with no change to it.
10. [x] **Django admin.** Tests first in `test_admin.py`: the listed fields are read-only
    on change and editable on add, for `TeacherAssignmentAdmin` and `RecurringSlotAdmin`.
11. [x] **i18n.** Add the Arabic entries to `scheduling/locale/ar/LC_MESSAGES/django.po`
    for every new message and kind title, then run `compilemessages`. The existing
    server-strings test proves the entries are present.
12. [x] **e2e seed.** Write `seed_e2e_teacher_change` and add it to `config/e2e_seeds.txt`.
    - Add three accounts to `identity/seed_e2e.py`: `e2e.change.student`,
      `e2e.change.teacher.old` and `e2e.change.teacher.new`.
    - The seed converges, deleting the previous run's assignments.
    - Tests first: the seeded state, and that the seed is idempotent.
13. [x] **Full backend gate.** Run
    `_tools/backend-gate.sh <backend worktree>`, then commit with explicit paths.

### Dashboard

14. [x] **Data layer.** Add `features/admin/lessons/schemas.ts`, `api.ts` and
    `queries.ts`.
    - Tests first: schema parsing of every payload in the spec, the query keys, and
      invalidation of both lists after each mutation.
15. [x] **Catalogue.** Add `locales/{en,ar}/staffLessons.json` and the
    `FEATURE_CATALOGUES` entry (a shared file). The existing parity and no-static-import
    tests go red first, then green.
16. [x] **`StaffSessionsTable`.**
    - Tests first: loading, empty, error-with-retry and truncated states; week stepping in
      the viewer's zone; the status filter; the card layout below `sm`; RTL; axe.
17. [x] **`AssignmentSearch`.**
    - Tests first:
      - the 3-character inline error sends no request;
      - the results, truncated and empty states;
      - the "Lessons" link builds `?student=`;
      - emails sit in `bdi`.
18. [x] **`ChangeTeacherDialog` and `EndAssignmentDialog`.**
    - Tests first:
      - the candidate list, and the no-candidate state with no confirm;
      - the lesson count in the confirmation text;
      - 409 and 400 shown inline by `error_code`;
      - focus trap and restore;
      - the status message announced on success.
19. [x] **Route and page.** Add `routes/_authed/staff/lessons.tsx` (plain
    `validateSearch`, and the loader awaits the namespace) and
    `-pages/StaffLessonsPage.tsx`. Add the `StaffHomePage` link and the global
    `staff.lessons` key.
    - Tests first: the search-param round-trip, the tab switch, and the guard inherited
      from `staff.tsx`.
    - Regenerate `routeTree`.
20. [x] **e2e.**
    - Add the accounts to `e2e/accounts/admin.ts` and `/staff/lessons` to
      `e2e/routes/admin.ts`.
    - Write `e2e/staff-teacher-change.spec.ts` with the spec's three flows. Follow
      `rebook.spec.ts`'s pattern for a flow that changes state.
    - Mutation-check flow 1 against a build where `end_assignment` skips the slot
      (the claim card must not appear).
21. [x] **Full dashboard gate.** Run `_tools/dashboard-gate.sh <dashboard worktree>`
    (it forces Node 22), then `scripts/check-bundle-budget.mjs`. Record the initial JS
    before and after: at most +3,000 B. If it is over, cut copy from the global
    catalogue first, as adm-families did. Commit.
22. [ ] **Hand-back.**
    - Merge `origin/main` into both branches (never rebase) and re-run both gates.
    - Report the bundle figures and the migration number used.
    - The meta follow-ups belong to the conductor's landing PR:
      - the ISSUES.md "end_assignment will strand" line is removed;
      - a new ISSUES line says erasure could call `end_assignment`;
      - `docs/architecture/scheduling.md` gets a teacher-change section;
      - the CLAUDE.md D3 table gets a row: `admin — lessons/teacher change ✅ 3 flows`.

## Risks

- **Migration number clash** with `sched-teacher-no-show` (both want 0015). The conductor
  renumbers at freshness, and the field stays additive.
- **Shared files** (`matching.py`, `booking.py`, `admin.py`, `apps.py`,
  `StaffHomePage.tsx`, `i18n-namespaces.ts`): keep both sides on merge. The change to
  `booking._apply_cancellation` is one keyword with its default unchanged, so the
  existing cancellation tests must stay green untouched.
- **A family claims a weekly time on the old assignment while staff change it.**
  `claim_slot` locks the student's ACTIVE assignments, as `end_assignment` does, so the
  two are serialised. A test asserts that a claim after the change resolves to the new
  assignment. A two-thread test is not written; this joins ISSUES' existing note on
  untested claim races.
- **An open absence report** (`sched-teacher-no-show`) on a lesson of the ended
  assignment. If that unit's "rebook" remedy requires an ACTIVE assignment, staff must
  choose "credit next cycle". This is noted in the arch doc. It is not handled here.
- **Bundle:** one route plus a catalogue measured 1,524 B on adm-families, and the two
  mutations may pull in react-query's mutation chunk. The fallback is to trim global
  catalogue copy. If it is still over, escalate. The allowance is never raised silently.
- **The e2e flow changes seeded state.** A Playwright retry starts from the changed
  state. As in `rebook.spec.ts`, flow 1 runs once (`test.describe.serial`), and a retry
  is reported as a finding.
- **Eligibility counts availability, not free time.** A candidate can pass `is_eligible`
  yet have every shared hour already booked, and the family then sees no claimable
  times. The dialog shows `overlap_minutes`, so staff can judge. A better rule is
  follow-up work.

## Verification

- **Per step:** the named tests go red before the code and green after. Each regression
  test is mutation-checked, the slot test in step 4 above all.
- **Gates:**
  - backend: `backend-gate.sh`, which runs migrate, `makemigrations --check`,
    `pytest --cov=kaleem --cov=signaling` at the repo floor, ruff, format and
    `lint-imports`, plus mypy as in CI;
  - dashboard: `dashboard-gate.sh`, which runs tsc, lint, `test:coverage`, build and
    the built-CSS check;
  - the bundle budget.
  - Floors are never edited (dec-floor-ownership).
- **e2e:** the three flows green in CI, with each new spec name read in the e2e log.
- **Staging (D9 substitute, dec-d9-substitute):**
  - The conductor runs a Playwright click-through with pool accounts in both themes,
    Arabic RTL and 320px: change a teacher, then check the student's `/account` and
    `/schedule` and the old teacher's schedule.
  - Arabic copy goes to `hg-arabic-review`, which holds spec closure.
