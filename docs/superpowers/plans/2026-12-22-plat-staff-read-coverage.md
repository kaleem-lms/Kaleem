---
spec: 2026-12-22-plat-staff-read-coverage-design.md
status: built, awaiting landing
---

Repos: `backend` (code), meta (docs). No migration, setting, dependency, beat entry or dashboard
change.

The spec and this plan do not name the routes still to be covered. Step 2's failing test prints
them; that output is the work list for steps 3 and 4. Keep names out of commit messages until the
code lands.

## Steps

1. [x] **Worktree.** Create `backend-plat-staff-read-coverage` as runbook section 1 says.
   `pay-statement-pdf` is landing and changes the backend requirements, so merge `origin/main`
   once it is in, and always before the full gate. If the gate exits 3 there is
   no image for the new requirements: ask the conductor, do not build around it.

2. [x] **The check, first and red.** `backend/tests/test_staff_reads_cover_every_staff_get.py`:
   - Walk `get_resolver()` to `(path, callback.cls)`, skipping callbacks with no DRF `cls`.
   - `_is_staff_view(cls, path)`: `IsStaff` in `permission_classes`, looking inside combined
     permissions (`op1_class`, `op2_class`), or a `staff/` segment in the path.
   - `_records(cls)`: parse `get` with `ast` and `inspect.getsource`; resolve each call through the
     function's `__globals__` or `getattr(cls, name)` for `self.name`; true if one is
     `staff_reads.record`; follow only functions of the same module, with a visited set.
   - Tests:
     - `test_every_staff_get_records_the_read_or_says_why_not` (the message lists path and view, and
       names ADR-0069)
     - `test_the_allowlist_has_no_stale_entry`
     - `test_the_walk_finds_the_staff_routes` (three known audited views are in the result)
     - `test_the_check_refuses_a_view_that_does_not_record`, with small view classes defined in the
       test: no call; a call only in `post`; `IsStaff` inside a combined permission; found by path
       only. And accepts one that records through a module helper and one through a method.
   - Run it. Only the first test may fail. Compare its list with the staff `GET`s without a
     `staff_reads.record` call found by reading `*/api/*.py`; they must agree. If it lists a route
     nobody expected, cover it and add it to the hand-back.

3. [x] **First area.** Tests first, in that module's API tests, following
   `billing/tests/test_staff_family_billing.py`:
   - the detail view records one row with the actor, the action and exactly the people shown; a
     staff member who only acted is not in it; an unknown id is a 404 and writes nothing;
   - the list view records everyone behind its totals, once each; no rows, no record;
   - each write that answers with the detail body records the same read (parametrized);
   - a failed write (`monkeypatch` `staff_reads.record`): 500, no name in the body, and for one
     write, the change is not there afterwards.

   Then the code. Put the call in the helper that builds the shared detail body, passing `request`,
   so no route can answer without it. The list service returns the ids it totals, from the same
   query (`ArrayAgg`, empty when none), and the serializer leaves them out, so the response does
   not change (the existing key-set tests hold that).

4. [x] **Second area.** The same tests and shape: the list under each of its filters, an empty
   list, a 400 on a bad filter (no row), and the write that answers with one item. Add one test
   that a failed audit write leaves the item unchanged. Subjects are the people the body
   names, taken from the ids already on the DTO; no extra query.

   Step 2's first test is now green with only the two allowlist entries in the spec.

5. [x] **Course subject.** In `curriculum/tests/test_course_api.py`: `GET courses/` and
   `GET courses/<id>/` with `AR` give an Arabic `subject.name` and the same slug, without the header
   they give "Quran", and a subject with no catalogue entry keeps its name. See both Arabic tests
   red. Then use `subject_display_name` in the two dictionaries in `curriculum/services.py`
   (`list_courses` and the course tree).

6. [x] **Mutation checks**, each red and then restored: remove the call from each newly covered
   `GET` (the check and the route's test); remove it from the shared helper (the write tests); name
   one person too few; move a call to after the response is built with the write failing; add a
   made-up allowlist entry; revert each `subject_display_name`.

7. [x] **Gates.** Merge `origin/main`, then `_tools/backend-gate.sh <worktree>` in full and
   `_tools/gitleaks-range.sh`. Check that `makemigrations --check` finds nothing. Do not touch the
   coverage floor.

8. [x] **Docs, in the meta worktree**, landing with the code:
   - `docs/architecture/platform.md`: replace "Writers so far" with the rule, the check and the
     allowlist.
   - The two areas' architecture docs: the action names and who each names.
   - `docs/architecture/curriculum.md`: course answers carry the translated subject name.
   - ADR-0069: a dated note that CI now checks clause 7. The decision does not change.
   - `ISSUES.md`: reduce the staff-read line to the Django admin; delete the course-subject line
     (from `cur-phase-exit-walk`) if it is on `master` by then, otherwise say so in the hand-back.
   - This spec's and plan's status.

9. [x] **Hand back** the full list of staff `GET`s (recorded, or allowlisted with its reason), the
   mutation results and this D3 row for the conductor: `platform` — staff read coverage, ❌ by
   design; no user-facing behaviour; held by the URL-walk test and each route's tests; not covered:
   that the right people are named on a future route, staff writes, and the Django admin.

## Risks

- **Fail closed.** If `StaffRead` cannot be written, the newly covered pages stop answering, writes
  included. This is ADR-0069's intended cost and matches the other staff pages.
- **The check reads code.** A call behind a condition that is never true would pass. The route tests
  are the cover. A helper in another module reads as not recorded; the fix is to call `record` in
  the view's module, not to allowlist the view.
- **More rows than page visits.** Some staff queries in the dashboard refetch when the window gets
  focus, and each refetch is a real read with its own row. Correct but noisy; turning it off, as the
  other staff queries do, is a dashboard change for `ISSUES.md`.
- **Two releases during a deploy.** The old one keeps answering without the row until it stops. No
  schema or response change, so nothing breaks.
- **Conflict with `pay-statement-pdf`** in shared files: additive on both sides. Merge main, keep
  both.

## Verification

Each step by its tests; the whole by the backend gate, then CI, where the existing staff e2e specs
run over the changed routes. After deploy, on staging: open each newly covered page once as the pool
staff account, and the conductor confirms one new `StaffRead` row per page load in the Django shell;
load `/curriculum` in Arabic as the pool teacher and read the subject name.
