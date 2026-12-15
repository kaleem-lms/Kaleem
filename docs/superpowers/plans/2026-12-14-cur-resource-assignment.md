---
spec: docs/superpowers/specs/2026-12-14-cur-resource-assignment-design.md
status: approved
---

# Plan: cur-resource-assignment

Starts once the owner approves the spec (`dec-spec-approval`: children's data and new
product behaviour).

Branch `feat/cur-resource-assignment` in `backend-cur-resource-assignment` and
`dashboard-cur-resource-assignment` (runbook section 1, from `origin/main`), plus this meta
worktree. Bases: backend 7790060 or later (has `Resource`, `content/0004` and the teaching
port), dashboard `origin/main` (has `/resources` and the curriculum picker).

One migration (`content/0005_resourceassignment`). No dependency change, no floor edit
(dec-floor-ownership), no import-linter change, no env var, no beat slot.
`kaleem/content/services.py` is a shared file: append a new section after the resource
section; above it, touch only `delete_resource`'s docstring. Tests run only through
`_tools/*-gate.sh`.

## Steps

### Backend

1. [x] **Red: model.** New `kaleem/content/tests/test_resource_assignment_models.py`:
   `test_pair_is_unique` (`IntegrityError`), `test_deleting_the_resource_removes_its_assignments`,
   `test_deleting_the_student_removes_their_assignments`.
2. [x] **Green: model and migration.** `ResourceAssignment` as the spec says. Generate with
   `makemigrations content -n resourceassignment` inside the gate compose (runbook
   section 2); the full gate's `makemigrations --check` proves nothing is missing.
3. [x] **Red: services.** New `kaleem/content/tests/test_resource_assignment_services.py`.
   Add a `links` fixture to `kaleem/content/tests/conftest.py`, copied from
   `kaleem/curriculum/tests/conftest.py` (monkeypatch `teaching._provider`, register a fake):
   - `test_assign_creates_pairs`, `test_assign_twice_is_idempotent`,
     `test_withdraw_removes_only_named_pairs`, `test_withdraw_absent_pair_is_a_no_op`.
   - `test_assign_to_untaught_student_is_not_found_and_writes_nothing` and the withdraw
     twin; the same for an id that is not an account.
   - `test_another_teachers_resource_is_not_found` (list, assign, withdraw).
   - `test_empty_and_oversized_student_lists_are_refused` (0 and 51).
   - `test_roster_lists_only_current_students_sorted_with_their_pairs`.
   - `test_student_keeps_resource_after_teacher_change`: drop the pair from the fake;
     `list_student_resources` and `student_resource_download_url` still work; the teacher's
     three services no longer see the student.
   - `test_student_list_newest_first_with_teacher_name` and
     `test_student_list_query_count` (`django_assert_num_queries`, two resources from two
     teachers).
   - `test_download_of_unheld_resource_or_link_is_not_found`.
   - `test_deleting_the_resource_empties_the_students_list`.
4. [x] **Green: services.** Append `MAX_ASSIGN_STUDENTS = 50`,
   `list_resource_assignments`, `assign_resource`, `withdraw_resource`,
   `list_student_resources`, `student_resource_download_url`. Writes: in one
   `transaction.atomic()`, `select_for_update` the owned resource, validate the ids, check
   them `<= teaching.student_ids_taught_by(teacher_id)` (`NotFoundError` "Student"), then
   `bulk_create(..., ignore_conflicts=True)` or one filtered delete; return the roster.
   Student list: one query with `select_related("resource__category", "resource__upload")`
   plus one `identity_services.get_users` for the teachers' names. Messages via gettext:
   reuse content's `_RESOURCE`, and add `pgettext_lazy("error resource", "Student")` to
   content's own catalogue.
5. [x] **Red then green: API.** New `kaleem/content/tests/test_resource_assignment_api.py`:
   403 for a non-teacher on the three roster routes; 404 bodies equal for a foreign and a
   missing resource, and for an untaught and a missing student; 400 for `[]` and 51 ids on
   `students`; `test_writes_require_csrf` (`APIClient(enforce_csrf_checks=True)`); student
   routes 200 for self and a linked parent, 404 with equal bodies for an unrelated user and
   an unknown id; download returns an absolute URL; exact keys of the roster and of
   `AssignedResource`. Then `ResourceAssignmentWriteSerializer` (shape only),
   `AssignedResourceSerializer`, five views in `api/views.py` (reuse `_teacher`), routes in
   `api/urls.py`.
6. [x] **Registry.** In `kaleem/content/personal_data.py`: `content.resource_assignments`
   export and erase at order 700, registered in `register()`. In `test_personal_data.py`:
   the contract test (its `seed` makes the counterpart teacher and resource), erasing one
   student leaves another's rows, and erasing a teacher removes their students' rows in one
   `erase_user` run with no `ProtectedError`.
7. [x] **Seed.** New `kaleem/content/management/commands/seed_e2e_resource_assignment.py`:
   `DEBUG` guard, then empty `e2e.teacher@kaleem.test`'s library through
   `services.delete_resource` (the CASCADE takes the assignments) and remove that teacher's
   orphan uploads, as `seed_e2e_resources` does. Append one line to
   `config/e2e_seeds.txt` at the end. Test in `test_seed_e2e_resource_assignment.py`:
   refuses `DEBUG=False`, idempotent, leaves another teacher's resources alone.
8. [x] **i18n.** `makemessages -l ar` through the gate image; Arabic for every new string in
   `kaleem/content/locale/ar/LC_MESSAGES/django.po`; a test renders one new message under
   `ar`.
9. [x] **Mutation checks**, each red with the line reverted, then restored: the teaching
   check (assign, withdraw), the parent check (list, download), the owner filter on the
   roster, the "held by this student" filter on download. Record the failing lines for the
   hand-back.
10. [x] **Full backend gate**, then commit (`feat(content): assign resources to students`).

### Dashboard

11. [x] **Red: schemas and API.** `src/features/resources/schemas.test.ts` parses the roster
    and `AssignedResource`; `api.test.ts` hits the five paths.
12. [x] **Green: schemas, api, queries.** `rosterSchema`, `assignedResourceSchema`;
    `resourcesApi.assignments`, `assign`, `withdraw`, `studentResources`,
    `studentDownload`; hooks `useResourceAssignments`, `useAssignResource`,
    `useWithdrawResource`, `useStudentResources`.
13. [x] **Red then green: `AssignResourceDialog`.** Tests: checked state from `assigned`;
    save sends exactly the diff (only assign, only withdraw, both, neither); no-students
    state; a 404 refetches the roster; the "Assignments saved" announcement; focus returns
    to the Assign button. `ResourceRow` gains Assign (accessible name includes the title);
    `DeleteResourceDialog` gains the new sentence.
14. [x] **Red then green: the student side.** `AssignedResourceList`/`AssignedResourceRow`
    (loading, empty, error with retry, success; newest first; Download for a file, Open for
    a link with `rel="noopener noreferrer"`; no write control), `ResourcesForPicker`
    (hidden with one option), `AssignedResourcesSection` (parent with no child shows the
    `/family` link).
15. [x] **Page and nav.** `ResourcesPage` per profile mix (teacher, student, parent,
    teacher+student, none) with tests; `nav.ts` Resources to `requiresAny: ["teacher",
    "student", "parent"]` and the nav test updated. Copy in
    `src/locales/{en,ar}/resources.json`, including the new heading description. RTL
    render and jsdom axe tests.
16. [x] **Mutation checks**: the diff computation in the dialog and the "no write controls
    for a parent" branch, each red when reverted.
17. [x] **e2e.** New `e2e/resource-assignment.spec.ts` (the four flows in the spec, serial,
    `retries: 0`, 40 s; reads after a reload; download bytes compared through
    `page.request`). `e2e/routes/content.ts` adds `/resources` as `booked` and `guardian`.
    `e2e/shell.spec.ts`: the parent now sees Resources. Grep the suite for other
    assumptions that Resources is teacher-only. Optionally run in an e2e port slot; CI is
    the authority.
18. [x] **Full dashboard gate**, then commit (`feat(resources): assign resources and show
    them to students and parents`).

### Meta

19. [x] `docs/architecture/content.md`: the model, services, routes and visibility rule. The
    D3 row and spec closure are the conductor's close-out (runbook step 12).
20. [x] Before hand-back: `git merge --no-edit origin/main` in both worktrees (never
    rebase), re-run both full gates, `gitleaks-range.sh`, the floor-untouched check, and the
    hand-back block (runbook section 3).

## Risks

- **Shared files at freshness.** `content/services.py`, `content/api/urls.py`,
  `config/e2e_seeds.txt`, `nav.ts`, `e2e/routes/content.ts` and `shell.spec.ts` may move
  under other units (`cur-lesson-resources`, `cur-content-moderation`). Append-only edits
  keep the conflicts mechanical; the migration number is the conductor's.
- **The e2e teacher is shared.** `e2e.teacher` also drives curriculum and scheduling specs.
  This unit only writes `content` rows for it, and the seed only removes its resources, so
  no other spec's state moves. If a future seed gives `e2e.teacher` resources, the seed
  here would delete them; its docstring says so.
- **The port is a runtime dependency** import-linter cannot see (ADR-0049). The services
  tests use the fake provider; one API test runs over the real scheduling provider so the
  wiring is exercised.
- **Storage not configured on staging.** File assignment works, but download answers 503
  until the bucket credentials are set (owner decision: credentials deferred). The staging
  click-through uses a link resource and checks the 503 message for a file.
- **Nav change reaches every parent and student.** Covered by the shell e2e and the sweeps;
  the empty state is the common case on staging.

## Verification

- Each step's named tests go red first, then green; the mutation checks in steps 9 and 16
  are recorded with their failure lines.
- `_tools/backend-gate.sh` and `_tools/dashboard-gate.sh` full runs green on the final head
  after the `origin/main` merge; coverage at or above the floors without editing them.
- CI's e2e job lists the four new flows by name, and the sweeps include the two new route
  entries.
- Staging click-through (`dec-d9-substitute`) as teacher, student and parent pool accounts,
  both themes, Arabic RTL, 320 px.
- Owed, not blocking: `hg-arabic-review` for the new copy and `hg-phone-pass`.
