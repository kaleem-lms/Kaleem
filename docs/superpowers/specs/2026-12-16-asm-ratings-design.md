---
name: asm-ratings
phase: v1 (wave 5, assessment stream; roadmap B3)
modules: [assessment, scheduling (existing read services), identity (existing read services), dashboard]
status: approved
approved: 2026-12-16
created: 2026-12-16
closed: null
---

## Goal

A student, or the student's parent, can rate a session that was held, and a teacher can see
their average once enough students have rated them. The table and the rules for this exist
since asm-module-foundation (`assessment.Rating`, `services.record_rating`,
`services.teacher_rating_summary`), but nothing calls them: there is no route and no screen,
and `kaleem.assessment.tasks.purge_expired_ratings` has no beat entry. This unit adds three
routes, a rate control on `/assessments` for students and parents, an average card for
teachers, and the beat entry. It also fixes two rules the foundation left loose: a rating is
allowed only for a **held** session inside its close-out window, and the three-rater
threshold counts **students**, not raters, so a parent and child cannot count as two.

## Decisions this spec rests on

| Id | Answer used here |
| --- | --- |
| `asm-d-rating-visibility` | Answered (option 2, 2026-10-18). A teacher sees only their average and count, and only once 3 or more distinct students have rated them. Comments and single ratings are staff-only. Staff hiding a rating is asm-admin-oversight. |
| `dec-student-rating-visibility` | Answered (staff only, 12 months). The teacher who gave a rating reads back only their own. Nobody else reads it in this unit. |
| `asm-d-retention` | Answered. Every comment is blanked after 365 days. Teacher-to-student ratings are deleted after 365 days. `purge_expired` already does this; this unit schedules it. |
| `dec-lesson-outcomes` | Answered. A session can be rated only when its outcome is `held`. The rating window is the close-out window (`scheduling.services.close_out_window`, 7 days from the start), the same window reports use. |
| `asm-d-parent-rating` | Answered by the owner on 2026-12-16: per session, one rating per family per session, by the student or a linked parent. This drops asm-parent-cycle-rating. |
| `dec-cur-terminology` | A booked occurrence is a *session* in all copy. |

## User flow

1. **A student** opens Assessments. Above the reports list, the section "Rate your recent
   sessions" lists their held sessions whose window is still open, newest first. Each row
   shows the date, the subject and the teacher, plus one of two states:
   - "Not rated yet", with a **Rate** button;
   - "You rated 4 of 5" (or "Your parent rated 4 of 5"), with a **Change rating** button.
2. **Rate** opens a dialog with the star control (`RatingInput`, required) and an optional
   comment of up to 1,000 characters. The hint under the comment reads "Only kaleem staff
   read comments." **Save** stores the rating, closes the dialog, shows a toast and returns
   focus to the row's button. A reload shows the saved state.
3. **A parent** gets the same section for the child chosen in the existing "Reports for"
   picker ("Rate {{name}}'s recent sessions"). The family has **one** rating per session.
   Whoever saves last replaces it, comment included. The dialog says so when the student
   rated first. A comment is shown back only to the person who wrote it.
4. **A teacher** sees a card on Assessments titled "Your rating from students":
   - with 3 or more distinct students rating: "4.6 out of 5", from N ratings;
   - otherwise: "Your average appears once three students have rated your sessions". No
     number is shown, not even the count, because a count below 3 narrows down who rated.

   A teacher who is only a teacher sees the card above today's placeholder.
5. Errors and edges:
   - a session that leaves its window while the dialog is open is refused (409). The dialog
     shows the server's message and the list refetches;
   - no rateable sessions: the section is not rendered, and the reports list reads as today;
   - a failed list request shows an inline alert with a retry (the `RetryAlert` pattern);
   - the teacher card's load error is an inline alert;
   - an unrelated parent, a teacher of another student or a stranger gets an empty list from
     the list route, and 403 from the write route, before any state is checked.

## Data model delta

One migration, `assessment/0002`, additive only:

- `Rating.student`: a new FK to `User`, `null=True`, `CASCADE`, `related_name="+"`. It
  holds the session's student, copied when the rating is written (the precedent is
  `SessionReport.student`). It is what the threshold counts. A data step in the same
  migration fills existing rows: `rater` for student-to-teacher ratings and `ratee` for
  teacher-to-student ratings. That is exact, because until this release only the student
  and the teacher could rate. Making the column NOT NULL is a later contract step, filed in
  `ISSUES.md`.
- A unique constraint on `(session, direction)` (`one_rating_per_direction_per_session`):
  one family rating and one teacher rating per session. Existing rows already satisfy it,
  because each direction had exactly one possible rater. `(session, rater)` stays. Dropping
  it is a contract step that is not needed.

```
scheduling.Session 1 ── 0..2 Rating ──> User (rater: student, parent or teacher)
                                  ├──> User (ratee)
                                  └──> User (student, NEW: whose session)
```

**ADR-0023, the four points.**

- **What:** stars (1 to 5) and an optional comment of up to 1,000 characters, from a
  student, who may be a child, or a parent about a teacher. The teacher-to-student direction
  already exists and gains a write route.
- **Why:** quality oversight for staff, and aggregate feedback to the teacher. It is not
  used for ranking or matching in v1.
- **How long:** a family's stars last as long as the session. Every comment is blanked after
  365 days. Teacher-to-student ratings are deleted after 365 days. The nightly job now
  actually runs.
- **Who sees:**
  - the person who wrote a rating sees it;
  - the family sees the stars of their session's rating, and a comment only if they wrote
    it;
  - a teacher sees the average and count of student ratings at 3 or more distinct students,
    and never a single rating or comment;
  - staff see everything (asm-admin-oversight builds the screen).

**Personal-data hooks** (`assessment/personal_data.py`): the erase hook also deletes
ratings whose `student` is the erased user. A parent's rating of a child's session goes
when the child's account goes. Export is unchanged: ratings the user gave, with their own
comment, and ratings they received, without rater or comment.

**Expand/contract.** The column is nullable and the constraint is valid on existing rows.
Nothing in the previous release writes a rating: no route exists. The previous dashboard
bundle never calls the new routes. The beat task name has been deployed since
asm-module-foundation, and the task is idempotent under double dispatch.

## API delta

All routes are under `/api/v1/assessment/`, with `IsAuthenticated`, session auth and CSRF.
There is no new `error_code`.

| Route | Does |
| --- | --- |
| `GET lessons-to-rate/?student=<id>` | `{results: [{session_id, lesson, rateable_until, rating}]}`, newest first. `lesson` is the existing `ReportLesson` shape, with `subject_name` translated. `rating` is `null` or `{stars, comment, mine, rated_by}`, where `rated_by` is `"student"` or `"parent"` and `comment` is `""` unless `mine`. `student` is required and must be a positive integer (else 400, keyed `student`). A viewer who is neither that student nor a linked parent gets `{results: []}` with 200, the same never-confirm rule as `reports/`. |
| `PUT sessions/<id>/rating/` | Body `{stars, comment?}`, JSON only. 200 `{session_id, rateable_until, rating}` (the caller's view, as above). The teacher of the session may also use it: that writes the teacher-to-student rating, and the teacher's screen is asm-teacher-report-ui's. 400 validation, 403 not a party, 404 unknown session, 409 for state (refusal order below), 415 for a body that is not JSON. |
| `GET rating-summary/` | The caller's own `{summary: {count, average} \| null, min_raters: 3}`. 403 without a teacher profile. |

**Write rule** (`services.record_rating`, tightened). The checks run in this order, so an
outsider learns nothing about a session:

1. unknown session: `NotFoundError`.
2. Who is rating:
   - the student → student-to-teacher;
   - the teacher → teacher-to-student;
   - a parent of the student (`identity.services.is_parent_of`) → student-to-teacher;
   - anyone else → `PermissionDeniedError`.
3. `ConflictError`, each with its own sentence: cancelled; not started; window passed;
   still `scheduled` ("Rate it once the teacher has recorded how it went"); outcome not
   `held`.
4. `ValidationError`: stars must be an `int` from 1 to 5, not a bool; comment at most 1,000
   characters after stripping.

The row is `update_or_create` keyed on `(session, direction)`. It sets `rater`, `ratee`,
`student`, `stars` and `comment`, and keeps `hidden`. It returns a new `RatingInfo` DTO,
where it used to return `None`. The only callers today are tests.

**Summary rule** (`teacher_rating_summary`): visible student-to-teacher ratings. The
threshold counts `Count("student", distinct=True)`; it no longer counts distinct raters.
Count and mean are unchanged.

## Frontend

- **Routes:** no new route. `/assessments` (`AssessmentsPage`) gains the following:
  - `RatingSummaryCard` for anyone with a teacher profile;
  - `RateSessions` inside `ReportsSection`, above `ReportList`, for the chosen student.
    It uses the same `student` search param and picker.
- **Components** (in `src/features/assessment/components/`):
  - `RateSessions`: loading skeleton, hidden when empty, error with retry, rows;
  - `RateSessionDialog`: `RatingInput`, `Textarea` and `SubmitButton`. A 409 shows the
    server's message inline and refetches. Focus returns to the trigger on close;
  - `RatingSummaryCard`: loading, withheld, shown and error states.

  Only tokens and existing primitives are used. Dates are formatted in the viewer's zone
  with the module's `format.ts`. Names are isolated with U+2068/U+2069, as in
  `ReportDetail`.
- **API** (`src/features/assessment/api.ts`, `queries.ts`, `schemas.ts`): `lessonsToRate`,
  `rateSession` and `ratingSummary`. A save invalidates that student's `lessonsToRate`
  query.
- **The teacher's rating of the student** (moved here from asm-teacher-report-ui, which
  approved that hand-over on 2026-12-16): `ReportForm` gains five optional stars,
  `RatingInput` labelled "Your rating of {name}", with "Optional. Only kaleem staff see it."
  Saving sends the report first and then `PUT sessions/<id>/rating/` with the stars and no
  comment, and only when a star was chosen. If only the rating fails the form says the
  report was saved. It adds no route: the PUT already accepts the teacher.
- **Copy:** the `assessment` namespace, en and ar. The Arabic is a draft until
  `hg-arabic-review`.
- Done means built, deployed to staging, and clicked through with the `pool.asm-ratings.*`
  accounts (`hg-staging-accounts` is satisfied) in both themes, Arabic RTL and 320px, by
  the conductor's agent pass (`dec-d9-substitute`).

## Module boundaries

`assessment` owns all of it. It calls the existing `scheduling.services.get_session`,
`sessions_between` and `close_out_window`, and `identity.services.is_parent_of` and
`get_children`. It adds no import contract change, no new event and no notification.

## Out of scope

- A teacher reading back their own rating of a student (no route returns it), and any
  staff view of it.
- Staff views, hiding a rating and rating distributions (asm-admin-oversight).
- A "rate your session" notice or reminder.
- Showing ratings on profiles, and ranking or matching by rating.
- The per-billing-cycle parent rating (asm-parent-cycle-rating), unless the owner picks it.

## Test plan

- **Backend:**
  - the write rule, each refusal in its order;
  - one family row per session when the parent replaces the student's rating, with `hidden`
    kept;
  - the threshold counted by student: a child plus their parent count as 1 student, and
    this is mutation-checked;
  - hidden ratings and teacher-to-student ratings excluded from the average;
  - the list's audience, its window edges, and `mine`/`rated_by`/comment-only-to-writer;
  - a constant query count;
  - the three routes: shapes, 400/403/404/409/415, and CSRF enforced;
  - `rating-summary` never carries a count below the threshold;
  - the migration backfill (the `MigrationExecutor` precedent);
  - the erase hook;
  - the beat entry at 04:17 UTC, a free instant.
- **Dashboard (vitest):** each component state; the dialog's required stars, comment limit,
  409 message and focus return; query invalidation; the Arabic catalogue parity gate.
- **e2e** (`dashboard/e2e/ratings.spec.ts`, serial, about 25 s, on the asm-e2e-fixtures
  `heldReported` session, which the seed clears of ratings). Five flows:
  1. the student rates 4, and it persists after a reload;
  2. the parent sees "rated by the child", changes the rating to 5, and it persists; the
     student then sees "Your parent rated 5 of 5";
  3. the teacher sees the withheld card, and the API body has `summary: null`; the card's
     own text is the positive anchor;
  4. the unrelated parent's PUT gets 403 with a CSRF token sent;
  5. the dialog in Arabic at 320px in both themes, axe-clean and with no overflow.

  **Not covered by e2e:** the shown average needs 3 distinct students on one teacher, and
  the fixture has one, so it is proved by backend and vitest only. The beat run on staging
  is a conductor check. Safari and iOS are not covered (no Apple device).
- **Owed:** `hg-arabic-review`, `hg-phone-pass` (deferred to the final pass).

## Open questions

None. The owner approved this spec on 2026-12-16, answering `asm-d-parent-rating` as per
session (one rating per family per session) and approving the design as written, including:

- the rating window equals the 7-day close-out window;
- one family rating per session, last save wins;
- an optional comment that only staff and its writer read.
