---
spec: docs/superpowers/specs/2026-12-16-asm-ratings-design.md
status: approved
---

Worktrees: `backend-asm-ratings` and `dashboard-asm-ratings` on `feat/asm-ratings` (runbook
section 1). Gates run only through `_tools/backend-gate.sh` and `_tools/dashboard-gate.sh`.
The owner approved the spec on 2026-12-16 and answered `asm-d-parent-rating` as per
session, so the steps below stand as written.

## Steps

### Backend (`backend-asm-ratings`)

1. [x] **Migration 0002.**
   - Tests first, in `kaleem/assessment/tests/test_migration_0002.py` (the precedent is
     `scheduling/tests/test_migration_0009.py`, `MigrationExecutor`):
     - a student-to-teacher row gets `student = rater`;
     - a teacher-to-student row gets `student = ratee`;
     - a second rating on the same `(session, direction)` raises `IntegrityError`.
   - Then add `Rating.student` (nullable, CASCADE, `related_name="+"`), the `RunPython`
     backfill (a no-op reverse) and `UniqueConstraint(session, direction)`.
   - Check that `makemigrations --check` is clean.
2. [x] **Write rule.**
   - Tests first, in `tests/test_ratings_write.py`:
     - each refusal in order: 404, then 403 for a stranger, an unrelated parent and another
       teacher, then each 409 (cancelled, not started, window passed, `scheduled`,
       `student_absent`), then 400 (stars `True`/`0`/`6`/`"4"`, a comment of 1,001
       characters);
     - the student writes student-to-teacher with `student` set;
     - the parent replaces the student's row: one row, the rater is the parent, and
       `hidden` is kept;
     - the teacher writes teacher-to-student;
     - the comment is stripped;
     - the return value is a `RatingInfo`.
   - Then tighten `record_rating`: add the parent branch, a `_require_rateable` that mirrors
     `_require_reportable` with the rating sentences, key on `(session, direction)`, set
     `student`, take `now=`, and add the `RatingInfo` dataclass.
   - Update `test_personal_data.py` and `test_services_write.py` for the held-and-window
     precondition: their lessons must be closed out as `held`.
3. [x] **Threshold by student.**
   - Tests first, in `tests/test_rating_summary.py`:
     - a child plus their parent rating different sessions gives `None` with one other
       student, because that is 2 students, not 3;
     - 3 distinct students give count and mean to one decimal;
     - hidden ratings and teacher-to-student ratings are excluded.
   - Then `Count("student", distinct=True)`.
   - **Mutation-check:** revert to `rater`. The child-plus-parent test must go red.
4. [x] **`lessons_to_rate(viewer, student_id, *, now)`.**
   - Tests first, in `tests/test_lessons_to_rate.py`:
     - the student's own held lessons inside the window come newest first; `scheduled`,
       `student_absent`, cancelled lessons and lessons past the window are left out;
     - the window edges are exact;
     - a parent sees the child's lessons;
     - an unrelated parent, a teacher or a stranger gets `[]`;
     - `mine` and `rated_by` are right, and the comment is `""` for anyone who did not
       write it;
     - the query count is the same at 1 and 5 rows (`django_assert_num_queries`).
   - Then the service, which uses `sessions_between` with role `student` or `parent`,
     filtered to `student_id`, and one ratings query.
5. [x] **Routes.**
   - Tests first, in `tests/test_api_ratings.py`, with `APIClient(enforce_csrf_checks=True)`
     for the PUT:
     - the shape of all three routes;
     - `student` missing or bad gives 400;
     - the PUT's 400, 403, 404, 409 and 415;
     - `rating-summary` gives 403 for a user with no teacher profile;
     - below the threshold the body is exactly `{summary: null, min_raters: 3}`;
     - the Arabic `subject_name` (the `pgettext` precedent).
   - Then the views and serializers, and register the routes in `api/urls.py`. The
     versioning test must stay green.
6. [x] **Erase hook.**
   - Test first: the student's erasure deletes the parent's rating of their session.
   - Then add `Rating.objects.filter(student=user).delete()` to `personal_data.py`.
7. [x] **Beat entry.**
   - Turn `test_the_task_is_not_scheduled_yet` into a test that the entry is scheduled.
   - Add `assessment-purge-expired-ratings` to `FOLLOWUPS` in
     `tests/test_beat_schedule_followups.py` at `("4", "17")`.
   - Then add the entry to `CELERY_BEAT_SCHEDULE`, using the comment pattern of the other
     entries.
8. [x] **Copy.** Add the new error sentences to `assessment/locale/ar/.../django.po` and
   compile it, as the module's precedent does. Mark the Arabic as a draft for
   `hg-arabic-review`. Then run the full backend gate.

### Dashboard (`dashboard-asm-ratings`)

9. [x] **Data layer.**
   - Tests first, in `api.test.ts` and `queries.test.tsx`: the three calls' paths and
     bodies, and that a save invalidates `lessonsToRate(student)`.
   - Then `schemas.ts`, `api.ts` and `queries.ts`.
10. [x] **`RateSessionDialog`.**
    - Tests first:
      - stars are required;
      - the comment counter refuses 1,001 characters;
      - a 409 shows the server message and triggers a refetch;
      - the dialog says it replaces the family rating when `rated_by` is not the viewer;
      - focus returns to the trigger.
    - Then the component, built from `Dialog`, `RatingInput`, `Textarea` and
      `SubmitButton`.
11. [x] **`RateSessions`.**
    - Tests first:
      - the loading state;
      - empty renders nothing;
      - the error state retries;
      - row states for "not rated", "you rated", "your parent rated" and "{{name}} rated";
      - names are isolated.
    - Then mount it in `ReportsSection` above `ReportList`.
12. [x] **`RatingSummaryCard`.**
    - Tests first: loading, withheld (no digit anywhere in the card), shown (`formatNumber`
      in ar) and error.
    - Then mount it in `AssessmentsPage` for a teacher profile, above the placeholder or the
      reports. The `assessments.test.tsx` cases cover teacher only, teacher plus parent, and
      student.
13. [x] **Catalogues.** Add the en and ar `assessment.json` keys. The parity and terminology
    gates must pass. Then run the full dashboard gate.
13a. [x] **The teacher's rating of the student on `ReportForm`** (moved here from
    asm-teacher-report-ui). Tests first in `ReportForm.test.tsx`: no stars means no rating
    request; stars send the report first and then the rating with no comment; a failed
    rating says the report was saved and keeps the stars; a refused report sends no rating;
    the stars are disabled once the report is locked. Then add `RatingInput` to the form.
14. [x] **e2e** `e2e/ratings.spec.ts`. This is the spec's 5 flows: serial, retries
    tolerated, about 25 s.
    - Each flow writes only to `heldReported`. Its id is read from its report link, the only
      report in the fixture.
    - The row is found inside the section heading's region.
    - Mutation checks, each of which must go red:
      - the parent branch removed (flow 2);
      - a PUT that does not persist (flow 1, after the reload);
      - `MIN_RATERS_FOR_SUMMARY = 1` (flow 3).
    - CI is the authority for the e2e run.

### Meta (`meta-asm-ratings`, at close-out)

15. [x] Update `docs/architecture/assessment.md` (routes, rules, retention now scheduled,
    "Not here yet"). Add the D3 row in `CLAUDE.md` saying what is and isn't covered. Add an
    `ISSUES.md` line for the `Rating.student` NOT NULL contract step.

Merge `origin/main` (never rebase) into both submodule branches right before hand-back.
Never touch a coverage floor.

## Risks

- **Shared files:** `ReportsSection.tsx`, `AssessmentsPage.tsx`, `assessments.tsx` and the
  `assessment` catalogues are also asm-teacher-report-ui's. Whichever lands second resolves
  by hand. Both units only add branches. The conductor serializes them (`shared_files`).
- **Migration numbering:** if another unit lands an `assessment` migration first, renumber
  at freshness.
- **Beat slot 04:17:** taken by a unit landing first. The followups uniqueness test catches
  it, so pick another free minute.
- **Fixture drift:** `heldReported` is 3 days old at seeding, inside the 7-day window. A
  stale local DB needs a reseed, as documented in `e2e/accounts/assessment.ts`.
- **Vacuous e2e:** flow 3's withheld card must be asserted visible before the "no number"
  check. Flow 4 pairs the 403 with the student's own 200 from flow 1.

## Verification

- Every step's tests go red first. Each regression test is mutation-checked (steps 3 and 14
  name the checks).
- The full `backend-gate.sh` and `dashboard-gate.sh` pass.
- `gitleaks-range.sh` is clean on both branches.
- No floor lines are touched.
- After deploy, the conductor clicks through on staging with
  `pool.asm-ratings.<student|parent|teacher>` and checks that the beat entry is registered.
- Owed: `hg-arabic-review` and `hg-phone-pass`.
