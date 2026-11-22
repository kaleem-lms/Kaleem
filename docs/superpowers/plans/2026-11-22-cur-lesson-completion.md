---
spec: docs/superpowers/specs/2026-11-22-cur-lesson-completion-design.md
status: draft
---

Worktrees (runbook section 1): `backend-cur-lesson-completion` and
`dashboard-cur-lesson-completion` on `feat/cur-lesson-completion`, off `origin/main`. Meta
changes (arch doc, D3 row at ship) go in `meta-cur-lesson-completion`. **Do not start
until the owner approves the spec.** If Q1 or Q3 is answered differently from the
recommendation, re-plan steps 2 to 4 first.

## Steps

### Backend (`kaleem/curriculum/`)

1. [ ] **Column and migration.**
   - Test first, in `tests/test_models.py`: a new assignment has `completed_at is None`.
     In `tests/test_migrations.py`: `0006_lessonassignment_completed_at` exists and
     depends on `0005_lessonassignment`.
   - Then add `completed_at = models.DateTimeField(null=True, blank=True)` to
     `LessonAssignment` and run `makemigrations curriculum`. The migration must be a single
     `AddField`, nullable, with no default and no data step.
   - Gate: `backend-gate.sh <wt> kaleem/curriculum/tests/test_models.py kaleem/curriculum/tests/test_migrations.py`.
2. [ ] **Services.**
   - Tests first, in a new `tests/test_completion_services.py`:
     - `test_complete_sets_the_date` and `test_a_second_complete_keeps_the_first_date`
       (freeze time with two different instants);
     - `test_undo_clears_it` and `test_undo_of_a_lesson_not_done_is_a_no_op`;
     - `test_an_unheld_lesson_is_not_found_and_nothing_is_written`, parametrised over a
       classmate's lesson, an unassigned lesson of the same course and an unknown id;
     - `test_a_student_still_completes_after_the_teaching_link_ends`;
     - `test_withdraw_then_reassign_starts_not_done`;
     - `test_editing_the_lesson_keeps_it_done`.
   - Then, in `services.py`, add `complete_lesson(student_id, lesson_id) -> datetime`.
     It filters on the pair, raises `NotFoundError(pgettext_lazy("error resource",
     "Lesson"))` if absent, then runs `filter(completed_at__isnull=True).update(completed_at=now)`
     and returns the stored value. Add `undo_lesson_completion(student_id, lesson_id) ->
     None` the same way. Add type hints for mypy.
   - Mutation check: drop the `completed_at__isnull=True` filter and the keep-first test
     must go red.
3. [ ] **Reads carry the state.**
   - Tests first:
     - `test_assignment_services.py` gains `test_student_curriculum_carries_completed_at`
       and `test_roster_pairs_carry_completed_at`;
     - the existing constant-query test for `get_student_curriculum` stays green
       unchanged.
   - Then add `completed_at` to the lesson dicts in `get_student_curriculum` and to the
     `_roster` pairs, using `values_list("lesson_id", "student_id", "completed_at")`.
4. [ ] **API.**
   - Tests first, in a new `tests/test_completion_api.py`:
     - `test_put_marks_and_answers_with_the_date`, and `test_delete_undoes_with_204`;
     - `test_writes_require_csrf`;
     - `test_a_parent_gets_the_same_404_as_an_unknown_id` (compare whole bodies), and
       `test_a_teacher_cannot_mark_a_students_lesson`;
     - `test_get_is_405`;
     - `test_the_refusal_is_answered_in_arabic`;
     - exact keys for the lessons view (`completed_at` per lesson) and the roster pairs,
       added to `test_assignment_api.py`.
   - Then:
     - add `LessonCompletionView` (PUT, DELETE) in `api/views.py`, acting on
       `request.user.id`;
     - add `lessons/<int:lesson_id>/completion/` in `api/urls.py`;
     - add `LessonCompletionSerializer`, `StudentLessonSerializer`/`StudentUnitSerializer`
       (the student's lessons with `completed_at`, so the builder's `LessonSerializer`
       stays as it is) and a `completed_at` field on `RosterAssignmentSerializer` in
       `api/serializers.py`.
   - `test_api_versioning_is_enforced.py` covers the route without change.
5. [ ] **Personal data.**
   - Test first, in `tests/test_personal_data.py`: the export row carries `completed_at`,
     null and set. `assert_hooks_honour_contract` for `curriculum.lesson_assignments`
     stays green.
   - Then add `"completed_at"` to `export_lesson_assignments`. Update the module docstring
     line on what the hook covers.
6. [ ] **Catalogue.** Confirm the `error resource` "Lesson" entry exists in
   `locale/ar/LC_MESSAGES/django.po` (it does at 86140c5). Add no new backend strings
   unless a test proves one is needed. Then run the full `backend-gate.sh <wt>`: migrate,
   makemigrations --check, pytest with coverage at or above the floor, ruff, lint-imports
   with no contract change, and mypy as CI runs it.

### Dashboard (`src/features/curriculum/`)

7. [ ] **Types, API, hooks.**
   - Tests first:
     - `api.test.ts`: PUT and DELETE go to `lessons/<id>/completion/` with CSRF;
     - `queries.test.tsx`: `useCompleteLesson` and `useUndoLessonCompletion` invalidate
       `studentLessonsQueryKey(studentId)` on success and on 404.
   - Then, in `schemas.ts`: add `completed_at: string | null` on `RosterAssignment` and a
     new `StudentLesson`, `StudentUnit` pair used by `StudentCourse`. Add the two calls in
     `api.ts` and the two hooks in `queries.ts`.
8. [ ] **Student toggle.**
   - Tests first, in `StudentLessons.test.tsx`:
     - the toggle has the name `Done: Lesson A` and `aria-pressed="false"`; a press sends
       PUT, then it shows `true`; a second press sends DELETE;
     - it is disabled while pending;
     - `mine={false}` renders no toggle and shows "Done" text for finished lessons;
     - "2 of 3 lessons done";
     - an axe pass.
   - Then implement the toggle beside the `<details>` (never inside `<summary>`), at least
     44 px, using tokens and logical properties.
   - Mutation check: render the toggle for `mine={false}` and the parent test must go red.
9. [ ] **Teacher progress.**
   - Tests first, in a new `CourseProgress.test.tsx`:
     - loading, error with retry, no students, and success;
     - per-student "1 of 3 lessons done";
     - "Done on <date>" against "Not done yet";
     - "No lessons from this course yet";
     - an axe pass.
     - In `CourseBuilder.test.tsx`: the "Student progress" `h2` renders.
   - Then build `components/CourseProgress.tsx` (the roster from `useCourseAssignments`
     plus the builder's course tree) and mount it in `CourseBuilder`.
10. [ ] **Copy.** Add the new keys to `src/locales/en/curriculum.json` and
    `src/locales/ar/curriculum.json` only. Write the Arabic draft and list the keys for
    hg-arabic-review. Then run the full `dashboard-gate.sh <wt>`: tsc, lint, coverage at or
    above the floors, build, and the built-CSS colour check. Read the bundle-budget output:
    the entry chunk must not grow (allowance +3,000 bytes, expected 0). The gate forces
    Node 22.
11. [ ] **e2e.** Write `e2e/curriculum-completion.spec.ts`: the spec's four flows, serial,
    `timeout: 40_000`, `retries: 0`.
    - Find lessons by name, never by position.
    - Every assertion follows a reload.
    - Assert the Done toggle's box is at least 44 px.
    - Flow 4 withdraws Lesson A so the seed state is restored.
    - Run it locally in an e2e port slot with `--workers=1`, after
      `curriculum-assignment.spec.ts`, as CI does.
    - Mutation check: stop sending `completed_at` from the roster, and flow 2 must go red.
12. [ ] **Docs.** In the meta worktree:
    - `docs/architecture/curriculum.md` gains the column, the services, the route and who
      sees what;
    - at ship, the CLAUDE.md D3 table gains the `curriculum — completion` row (3 flows
      plus the cleanup step, Chromium only).
    - Before hand-back, merge `origin/main` (never rebase) in both submodule worktrees and
      re-run both full gates.

## Risks

- **Another unit takes migration `0006`** (for example cur-lesson-resources). The
  conductor renumbers at freshness. Our migration is one `AddField`, so renaming it is
  trivial.
- **Shared e2e state.** `booked` and "E2E Course" are also used by
  `curriculum-assignment.spec.ts` and `curriculum.spec.ts`. CI runs one worker, so the
  files run in sequence. Locally, use `--workers=1`. Flow 4's cleanup keeps the next file's
  "booked holds nothing" precondition true whatever the order.
- **The roster gets bigger.** Each pair gains one field. That is fine at a limit of 50
  students and 100 lessons per course write, and there is no new query.
- **An owner answer differs.** If Q1 is "teacher too", a teacher write path and its tests
  are added under a revised spec. If Q3 is "keep after withdraw", the work becomes a new
  table plus an erase hook, which is a size larger: escalate and re-plan rather than grow
  it in place.
- **Arabic copy is uncertain.** The new strings are plain UI words with no religious
  term. They still wait for hg-arabic-review, which holds closure, not merge.

## Verification

- Each step's focused gate goes red before its code and green after. Each regression test
  named above gets its mutation check.
- Both full gates pass on the final merged-with-main SHA. lint-imports passes with the
  contracts untouched.
- The e2e spec passes locally once. CI is the authority.
- D9: a manual click-through on staging as `booked`, `guardian` and `teacher`, in en and ar
  and at 320 px.
