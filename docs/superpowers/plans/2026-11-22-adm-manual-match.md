---
spec: docs/superpowers/specs/2026-11-22-adm-manual-match-design.md
status: built (awaiting landing)
---

Worktrees: `backend-adm-manual-match` and `dashboard-adm-manual-match` on
`feat/adm-manual-match` (runbook §1). Gates go only through `_tools/*.sh` (runbook §2).
Commit with explicit paths. Merge `origin/main` (never rebase) before hand-back. Do not
start until the owner has answered Q1-Q3. If an answer differs from the recommendation,
amend the spec first.

## Steps

### Backend

1. [x] **Base on StaffRead.**
   - If `platform.staff_reads` is on `origin/main`, use it.
   - Otherwise merge the local branch `feat/adm-families-and-subscriptions` into the
     unit branch (R1).
   - Gate: `backend-gate.sh <wt> kaleem/platform/tests/test_staff_reads.py` is green.
2. [x] **Public reads.** Write these tests first:
   - `curriculum/tests/test_services.py::test_teacher_ids_for_subject_lists_only_that_subject`
   - `identity/tests/test_services.py::test_get_teacher_genders_is_sparse_and_keeps_undeclared`.
     An absent id means no profile, and `""` stays `""`.

   Then add `curriculum.services.teacher_ids_for_subject` and
   `identity.services.get_teacher_genders`.
3. [x] **Column.** Write
   `test_matching_models.py::test_assignment_assigned_by_defaults_null_and_survives_staff_delete`
   first. Then add `TeacherAssignment.assigned_by` (nullable, `SET_NULL`,
   `related_name="+"`) and migration `0015`. `makemigrations --check` must be clean.
4. [x] **`assign_by_staff` and a shared `_match()`.** Write these first, in
   `scheduling/tests/test_matching_staff.py`:
   - `test_assign_marks_request_matched_and_creates_active_assignment_with_assigned_by`
   - `test_assign_refuses_ineligible_teacher_and_writes_nothing`, parametrised over gender
     mismatch, undeclared gender, no overlap, a teacher who does not teach the subject and
     a user with no teacher profile. Each expects a `ValidationError` with
     `field="teacher_id"` and zero new rows.
   - `test_assign_non_open_request_conflicts`
   - `test_assign_unknown_request_or_teacher_is_not_found`
   - `test_assign_allows_a_teacher_who_declined` (the Q2 default)
   - `test_accept_offer_leaves_assigned_by_null` (regression for the `_match()` extraction)
   - `test_staff_assign_and_teacher_accept_race_yields_one_assignment`. Two threads and a
     barrier, the same pattern as the existing accept-race test. The losing side must fail
     because of the row lock, not the unique index: assert on the message.
     **Mutation-check:** drop `select_for_update` and see the test go red.
5. [x] **`list_waitlist` and `list_candidates`.** Write these first:
   - `test_waitlist_lists_only_open_requests_oldest_first`
   - `test_waitlist_row_uses_full_name_never_email`
   - `test_waitlist_unknown_preference_is_null_not_no_preference`
   - `test_waitlist_eligible_count_equals_is_eligible_over_every_teacher`. This
     set-equality test fails whichever side drifts. **Mutation-check:** bypass
     `_passes_hard_filters` and see it go red.
   - `test_candidates_lists_every_subject_teacher_with_reason_declined_and_active_students`
   - `test_candidates_for_non_open_request_conflicts`
   - `test_waitlist_query_count_is_constant`: two requests and six requests must cost the
     same number of queries.

   Batch the reads: teachers by subject, genders, preferences, users, and
   `to_utc_intervals_for` for both sides.
6. [x] **API.** Write these first, in `scheduling/tests/test_matching_staff_api.py`:
   - `test_each_endpoint_refuses_anonymous_student_parent_teacher`: 403 for each role;
     anonymous gets whatever the repo's existing staff-endpoint tests assert.
   - `test_list_writes_staff_read_naming_listed_students`
   - `test_empty_list_writes_no_staff_read`
   - `test_candidates_writes_staff_read_naming_student_and_teachers`
   - `test_failed_staff_read_write_fails_the_request`: patch `record` to raise, expect a
     500 with no body data (ADR-0069 §7).
   - `test_assign_201_shape`, then `test_assign_400_error_code_validation_error`,
     `test_assign_409_conflict` and `test_assign_missing_teacher_id_400`
   - `test_assign_post_requires_csrf` (`enforce_csrf_checks=True`)
   - `test_student_and_parent_see_teacher_after_staff_assign`, through `GET assignments/`

   Then add the views (`IsStaff`, `_today()` seam), the serializers and the three URLs in
   `scheduling/api/urls.py`. Add `test_api_versioning_is_enforced` too; it passes untouched.
7. [x] **Registry and strings.**
   - `test_personal_data.py`: an export shows `assigned_by_staff` and never the staff id.
     Erasing a staff user nulls `assigned_by`, and the assignment survives.
   - `test_server_strings.py`: every new message has an Arabic entry in
     `scheduling/locale/ar/LC_MESSAGES/django.po`.
8. [x] **e2e seed.**
   - Add `MANUAL_STUDENT_EMAIL = "e2e.manual.student@kaleem.test"` and
     `MANUAL_TEACHER_EMAIL = "e2e.manual.teacher@kaleem.test"` to identity's `seed_e2e`.
   - Add a new scheduling `seed_e2e_manual_match`:
     - DEBUG-guarded and converging.
     - The teacher teaches `tafsir`, which no other seed uses, so no other inbox gets an
       offer (manifest rule 2).
     - Both have identical UTC windows.
     - The student has `no_preference` and a dev subscription.
     - It resets the student's matching rows, then reconciles to exactly one OPEN request.
   - Append one line to `config/e2e_seeds.txt`.
   - Test first, in `test_seed_e2e_manual_match.py`: it converges on a re-run, leaves one
     OPEN request, refuses `DEBUG=False`, and leaves `e2e.teacher`'s offers unchanged.
9. [x] **Full gate.** Run `backend-gate.sh <wt>`: migrate, makemigrations check, pytest
   with coverage at the floor, ruff, format, lint-imports, mypy as CI runs it. Then
   commit `feat(scheduling): staff waitlist and manual assignment`.

### Dashboard (Node 22, forced by the gate)

10. [x] **Data layer.** Write `src/features/admin/matching/{schemas,api,queries}.test.ts(x)`
    first:
    - The API uses the relative paths `scheduling/staff/match-requests/...`.
    - The schemas parse the null preference and the null reason.
    - A successful assign invalidates the waitlist and candidates keys.
11. [x] **Components.** Write the tests first.
    - `WaitlistList.test.tsx` covers loading, error with retry, empty, oldest first, the
      relative wait in en and ar, and the "No teacher can take this student" row.
    - `CandidateList.test.tsx` covers:
      - Assign only on eligible rows; reason text on the others; the declined label.
      - The dialog: cancel makes no POST; confirm makes exactly one POST, and the button
        is disabled while it is in flight.
      - 409 shows the message and the back link; a 400 reason is shown.
      - Success announces in the live region and navigates.
    - jsdom axe on both components.
12. [x] **Routes.**
    - `src/routes/_authed/staff/matching/index.tsx` and `.../$requestId.tsx`, each with a
      `loadNamespace("staffMatching")` loader.
    - Register `staffMatching` in `i18n-namespaces.ts`, with its test entry.
    - Add `locales/{en,ar}/staffMatching.json`.
    - Add the Staff home link and a `staff.matching` key in `common.json` (shared: keep
      both sides).
    - Route tests: a non-staff user is redirected, and the namespace loads before render.
13. [x] **e2e.** `e2e/staff-matching.spec.ts` with three flows, a header naming what is and
    is not covered, and a budget of 25s or less:
    - **assign, persists, student sees it.**
      1. Staff log in and open Waiting students.
      2. Open "E2E Manual Student" (Tafsir), assign "E2E Manual Teacher" and confirm.
      3. Reload: the row is absent.
      4. Log in as the student and reload `/account`: "E2E Manual Teacher" is visible.
      5. Run axe on the detail page in both themes.
    - **non-staff refused.** A teacher at `/staff/matching` lands on `/`, and
      `request.get(.../staff/match-requests/)` answers 403.
    - Covered by the route sweep: add `/staff/matching` to `e2e/routes/admin.ts`, and add
      `/staff/matching/$requestId` to `NOT_SWEPT` with its reason.

    Add both accounts to `e2e/accounts/admin.ts`.
14. [x] **Full gate.** Run `dashboard-gate.sh <wt>`: tsc, lint, coverage at the floors,
    build, the built-CSS check. Record the initial-JS bytes before (main) and after from
    the budget line; the allowance is +3,000. Then commit
    `feat(admin): staff waitlist and manual assignment`.

### Meta (this worktree)

15. [x] Docs:
    - Update `docs/architecture/scheduling.md` (manual match, `assigned_by`, staff
      endpoints).
    - Propose the CLAUDE.md D3 row "`admin` — manual matching | ✅ 2 flows" to the conductor,
      who lands CLAUDE.md edits.
    - Add a journal line.
    - Run `gitleaks-range.sh` over both submodule ranges, then hand back.

## Migrations

There is one migration, `scheduling/0015_teacherassignment_assigned_by`. It adds a
nullable FK, which is safe across the blue-green window. There is no data migration and no
contract step. The number is provisional: if another scheduling unit lands `0015` first,
renumber and re-point `dependencies` on the merge.

## Risks

- **R1: StaffRead is not on main yet.** Build on the local `feat/adm-families-and-subscriptions`
  branch, and merge after it lands (a merge_after edge for the conductor). If that unit
  changes `record`'s signature, adapt the four call sites and tests.
- **R2: `matching.py` is shared** with `adm-sessions-and-teacher-change`,
  `ntf-matching-notifications` and `adm-teacher-onboarding`. Keep `_match()` small and
  `accept_offer`'s behaviour unchanged, which the regression test pins. On a conflict,
  keep both sides.
- **R3: e2e is not re-runnable without a reseed.** The assign flow consumes the fixture's
  open request, so a Playwright retry finds no row. This follows the `matching.spec`
  accept precedent: the seed converges on every CI run.
- **R4: list cost.** The eligible count is requests × subject teachers, computed in
  memory after batched reads. That is fine at staff volumes. The constancy test guards
  the query count, not CPU. If it grows, paginate in a later unit and record it in ISSUES.
- **R5: the seed leaks an offer to other teachers.** Mitigated by using a subject no other
  seed uses, and asserted in step 8's test.
- **R6: Arabic copy.** `hg-arabic-review` holds spec closure, not merge. Flag the new
  `staffMatching` strings in the owner's batch.

## Verification

- Every step's tests fail before its code exists and pass after.
- Mutation checks for steps 4 and 5 are recorded in the commit body.
- Both full gates are green, and gitleaks is clean.
- CI's e2e job is green with the three flows above.
- After deploy, an agent runs a Playwright click-through on staging
  (`dec-d9-substitute`): staff assign a pool student, and the student sees the teacher.
- Bundle before and after is reported at hand-back.
