# assessment — architecture

What happened in a lesson, and how each side rated it: a teacher's report on a lesson, and
the stars one party gives the other, and what staff may do about both. Today that is three
tables, a typed report schema, a Python service interface, the personal-data hooks, the
report routes (asm-report-api), the rating routes with their screens (asm-ratings) and the
staff oversight routes and pages (asm-admin-oversight).

Specs: `docs/superpowers/specs/2026-10-18-asm-module-foundation-design.md`,
`docs/superpowers/specs/2026-10-25-asm-report-api-design.md`,
`docs/superpowers/specs/2026-12-16-asm-ratings-design.md`,
`docs/superpowers/specs/2026-12-17-asm-admin-oversight-design.md`,
`docs/superpowers/specs/2026-12-24-asm-report-notices-design.md` · ADR-0057 (staff work in
the dashboard) · ADR-0069 (the staff-read log) · ADR-0051
(the edge to scheduling) · ADR-0048 (export and erase hooks) · Status: shipped; no progress
snapshot (`asm-d-progress-scope`, deferred).

## Data model

```mermaid
erDiagram
    Session ||--o| SessionReport : "has at most one"
    Session ||--o{ Rating : "has up to two"
    User ||--o{ SessionReport : "is the subject of / writes"
    User ||--o{ Rating : "gives / receives"
    Rating ||--o{ StaffChange : "hidden or shown"
    SessionReport ||--o{ StaffChange : "corrected"
    User ||--o{ StaffChange : "made (SET_NULL)"
```

- **SessionReport** — `session` (string FK to `scheduling.Session`, CASCADE, unique: one
  per lesson), `student` (copied from the lesson when written, so reads by student never
  join scheduling), `author` (nullable, SET_NULL: empty after the author's erasure),
  `content` (JSON), `created_at`, `updated_at`, `corrected_at` (nullable: set by a staff
  correction and never cleared; it is all a reader learns). Index `(student, created_at)`.
- **Rating** — `session` (string FK, CASCADE), `rater`, `ratee` (copied from the lesson),
  `student` (the lesson's student, copied when written; nullable until a later contract
  step, `ISSUES.md`), `direction` (`student_to_teacher` or `teacher_to_student`), `stars`
  (database `CHECK` 1 to 5), `comment` (up to 1,000 characters, blank allowed), `hidden`
  (`db_default=False`), `created_at`. Unique `(session, rater)` and unique
  `(session, direction)`: one family rating and one teacher rating per lesson, because a
  parent and the student share the first. Index `(ratee, direction, hidden)`. `student` is
  what the three-student threshold counts, since a parent may be the rater. Migration
  `0002` adds it (additive) and fills older rows: the rater of a student-to-teacher row,
  the ratee of a teacher-to-student row.
- **StaffChange** — one row per staff change (migration `0003`, additive): `actor`
  (SET_NULL), `action` (`rating_hidden`, `rating_shown`, `report_corrected`), `rating` or
  `report` (CASCADE), `reason` (1 to 500 characters, database `CHECK`), `previous_content`
  (the report's content before a correction), `created_at`. A second `CHECK` ties the
  action to its target. Index `(report, created_at)`.

Every foreign key has `related_name="+"`: there is no reverse accessor from a lesson or a
user into these rows. The lesson relation is a string reference, so nothing imports
`scheduling.models`; services use `session_id` and never walk `report.session` (ADR-0051).

## The report content

`SessionReport.content` is JSON, but nothing writes it free-form. Every write goes through
`kaleem/assessment/content.py` (Pydantic v2, strict, `extra="forbid"`, strings stripped)
and is stored without absent optional keys.

| Key | Rule |
| --- | --- |
| `schema_version` | required, the integer `1` |
| `covered` | required, 1 to 2,000 characters |
| `next_plan`, `homework` | optional, up to 2,000 characters; a blank is stored as absent |
| `passage` | optional `{surah, from_ayah, to_ayah}`: surah 1 to 114, `1 <= from_ayah <= to_ayah <= the surah's ayah count` |
| `focus` | optional slug: `memorization`, `revision`, `recitation`, `tajweed`, `tafsir`, `arabic`, `other` |

**Versioning.** The reader dispatches on `schema_version`. A later version adds a model and
an up-converter from the older ones; stored rows are never rewritten by a read. A version
this module does not know raises `platform.ValidationError`. Validation errors name the
field and the rule and never the submitted value, so a child's free text cannot reach a log
line through a failure.

**Quran reference data** (`quran.py`). A passage is a surah number and an ayah range, no
text (`dec-quran-reference-source`). The only data is 114 integers, the ayah count of each
surah in the Kufan count used by the Hafs mushaf (they sum to 6,236), taken from Tanzil's
published metadata. Counts carry no text licence. Focus labels and their Arabic wording
belong to the teacher-report UI, not here.

## Public API

Everything outside the module goes through `kaleem.assessment.services`, which returns
frozen dataclasses (`ReportInfo`, `ReportView`, `ReportLesson`, `ReportEntry`, `ReportDue`, `RatingInfo`, `RatingView`, `RateableSession`, `RatingSummary`, and the staff DTOs
`StaffUnreported`, `StaffRatingSummary`, `StaffRatingRow`, `StaffTeacherRatings`,
`RatingVisibility`, `StaffCorrection`, `StaffReportView`), never models. Lesson facts come from
`scheduling.services.get_session` (one lesson) and `sessions_by_id` (a batch, one query); the student's parents from
`identity.services.is_parent_of`; "is their current teacher" from
`scheduling.services.active_assignments`.

| Service | Does |
| --- | --- |
| `parse_report_content(data)` | Validates content of a known version; `ValidationError` otherwise |
| `save_report(author, session_id, content, *, now=None)` | Creates or replaces the lesson's report, for a held lesson inside its window. Creating it notifies the student and their parents (see "Notices") |
| `report_view(viewer, session_id, *, now)` | The report (or `None`) with `may_write`, `may_edit`, `editable_until` and the lesson's facts (`lesson: ReportLesson`); applies the read rule |
| `reports_due(teacher, *, now)` | The teacher's held, unreported lessons inside the window, oldest first; 2 queries |
| `get_report(session_id)` | The report or `None`; the caller authorizes |
| `can_read_report(user, session_id)` | The audience rule below |
| `reports_for_student(viewer, student_id, *, before, limit)` | Keyset page, newest first, filtered by the same rule |
| `student_reports(viewer, student_id, *, before, limit)` | `reports_for_student`, each report joined to its lesson's facts (`ReportEntry`); the lessons are read in one batch, so a family's page costs the same at 1 row and at 20 |
| `record_rating(rater, session_id, stars, comment="", *, now=None)` | The student or a linked parent rates the teacher (one rating per family per lesson, last save wins), or the teacher rates the student; returns a `RatingInfo`. Rules below |
| `lessons_to_rate(viewer, student_id, *, now)` | The student's held lessons inside the window, newest first, each with the family's rating (`RateableSession`, `RatingView`); the student or a parent only, an empty list for anyone else; 2 queries for a student, 3 for a parent, however many rows |
| `teacher_rating_summary(teacher_id)` | Visible student ratings: count and mean (one decimal), or `None` until three distinct **students** have rated |
| `latest_reports(viewer, student_ids)` | The newest report (highest id) of each student the viewer may read in full (themself or their child), as `ReportEntry`, keyed by student id; others are dropped without an error and the current-teacher branch is not served; a constant 3 queries (`DISTINCT ON`), none for no ids. For the Home panels in analytics |
| `reported_session_ids(session_ids)` | Which lessons have a report |
| `purge_expired(*, now=None)` | The retention job; returns the rows changed; idempotent |
| `staff_unreported(*, now)` | Held lessons of the last 30 days with no report, oldest first, at most 200, and whether there were more; 3 queries |
| `staff_rating_summaries()` | Every family-rated teacher's distribution, average, counts and whether the teacher sees the average; at most 200; 2 queries |
| `staff_teacher_ratings(teacher_id, *, before, limit)` | One teacher's summary and family ratings with comments, keyset on the rating id; a constant number of queries |
| `staff_set_rating_hidden(actor, rating_id, *, hidden, reason)` | Staff only. Hides or shows a family's rating and writes a `StaffChange`; the state it already has writes nothing |
| `staff_report(session_id)` | The report, the lesson's facts and earlier corrections (when and why) |
| `staff_correct_report(actor, session_id, content, reason, *, now=None)` | Staff only. Replaces the content at any time, keeps the old content in a `StaffChange`, sets `corrected_at`, keeps the author; identical content writes nothing |

**Writes.** `save_report` refuses, in this order: an unknown lesson (`NotFoundError`),
anyone but the lesson's teacher (`PermissionDeniedError`), then a `ConflictError` for a
cancelled lesson, one not yet started, one past its window, one still `scheduled`, or one
whose outcome is not `held`, and last invalid content (`ValidationError`). Permission comes
before state so an outsider learns nothing about a lesson. The window is
`scheduling.services.close_out_window` (`starts_at <= now < starts_at + 7 days`,
`dec-lesson-outcomes`); this module keeps no second copy. A stale lesson that was never
closed out reads "passed", not "close it out", and an outcome is never inferred from
`None`. Replacing a report follows the same window; after it closes, only staff can change
it (`staff_correct_report`). Both staff writes lock their row, so the state check and the
kept previous content are exact, and refuse a non-staff actor in the service as well as at
the route.

`record_rating` refuses, in this order: an unknown session (`NotFoundError`); anyone but the
student, a parent of the student (`identity.services.is_parent_of`) or the teacher
(`PermissionDeniedError`); a `ConflictError` for a cancelled session, one not started, one
past the close-out window, one still `scheduled` ("Rate it once the teacher has recorded how
it went") or one whose outcome is not `held`, each its own whole sentence; and last
`ValidationError` (stars must be a real `int` from 1 to 5, not a bool; a comment of at most
1,000 characters after stripping). The student and a parent write the student-to-teacher
row, the teacher the other direction. The row is `update_or_create` keyed on
`(session, direction)`, so whoever in the family saves last replaces the rating and its
comment, and a staff `hidden` flag survives a replacement. The window is the same
`close_out_window` as reports, 7 days from the start.

## Routes

Mounted in `kaleem/assessment/api/urls.py` under `/api/v1/assessment/`, `IsAuthenticated`,
session auth and CSRF as everywhere.

| Route | Does |
| --- | --- |
| `GET sessions/<id>/report/` | `{session_id, report, may_write, may_edit, editable_until, lesson}`, where `lesson` is `{starts_at, duration_minutes, subject_slug, subject_name, teacher_name, student_name}`. 200 for the readers below, 403 for anyone else, 404 for an unknown lesson |
| `GET reports/?student=<id>[&before=<report id>][&limit=<n>]` | `{results: [{session_id, lesson, report}], next_before}`, newest first. `student` is required and a positive integer (else 400 `validation_error`, keyed by `student`; the same for `before`); `limit` defaults to 20 and the service refuses outside 1 to 100. `next_before` is the last report id when the page is full, otherwise `null`, so a full last page is followed by one empty page. A viewer who may read none of the student's reports, or for a student that does not exist, gets `{results: [], next_before: null}` with a 200: the endpoint never confirms that an account exists |
| `PUT sessions/<id>/report/` | The body is the schema-v1 content object (JSON only). Answers 200 with the `GET` body, whether it created or replaced. 400 invalid content, 403 not the teacher, 404, 409 per the write rule |
| `GET reports-due/` | The teacher's own held lessons in the window with no report, by `starts_at` then `session_id`. 403 without a teacher profile; a teacher who is also a parent sees teaching rows only |
| `GET lessons-to-rate/?student=<id>` | `{results: [{session_id, lesson, rateable_until, rating}]}`, newest first. `rating` is `null` or `{stars, comment, mine, rated_by}` (`rated_by` is `student` or `parent`; `comment` is `""` unless `mine`, so only a rating's writer reads its comment back). `student` is required and a positive integer (else 400). A viewer who is neither that student nor one of their parents gets `{results: []}` with a 200, the same never-confirm rule as `reports/`. The teacher's own rating of the student never appears |
| `PUT sessions/<id>/rating/` | Body `{stars, comment?}`, JSON only (415 otherwise). 200 `{session_id, rateable_until, rating}`, the caller's own view (`rated_by` is `teacher` for the teacher's write). 400 invalid, 403 not a party, 404, 409 per the write rule |
| `GET rating-summary/` | The caller's own `{summary: {count, average} \| null, min_raters: 3}`. 403 without a teacher profile. Below the threshold the body carries no count at all: a count of one or two narrows down who rated |

`may_write` is true only for the lesson's teacher, a `held` lesson, an open window and no
report yet; `may_edit` is the same with a report. Both are decided on the server against its
clock, and are false for every other reader. No new `error_code`: the flags are what a
client branches on. `reports-due/` is the prompt of `asm-d-report-mandatory` (option 2,
prompted but optional): nothing is gated on a report, and a lesson whose window closes
without one just leaves the list. `subject_name` is translated in the serializer with
`pgettext("subject name", ...)`, because assessment may not import curriculum.

Every report body above carries `corrected_at` (`null` until staff correct it).

**Staff routes** (`api/staff_views.py`), all under `staff/`, `IsStaff`, JSON only for
writes. Each `GET` writes one `platform.StaffRead` row in the request's transaction before it
answers, so a failed audit write fails the request (ADR-0069); an empty list names nobody
and writes none.

| Route | Does | StaffRead action |
| --- | --- | --- |
| `GET staff/unreported/` | `{results, truncated}`; no student names | `assessment.staff_unreported_viewed` |
| `GET staff/ratings/` | `{results: [summary], truncated}` | `assessment.staff_rating_summaries_viewed` |
| `GET staff/teachers/<id>/ratings/?before=&limit=` | `{summary, results, next_before}`; `limit` 1 to 100, default 20; 404 without a teacher profile | `assessment.staff_teacher_ratings_viewed` |
| `PUT staff/ratings/<id>/visibility/` | Body `{hidden, reason}`; 200 `{rating_id, hidden}`; 404 for an unknown id or a teacher's rating of a student | none (the body names nobody) |
| `GET staff/sessions/<id>/report/` | `{session_id, lesson, report, corrections}`; 404 with no report | `assessment.staff_report_viewed` |
| `PUT staff/sessions/<id>/report/` | Body `{content, reason}`; answers the `GET` body; 400 keyed by field | as `GET` |

`scheduling.services.held_session_ids_between(start, end)` (at most 31 days) gives the held
lessons; assessment subtracts `reported_session_ids`.

**Who may read a report** (`asm-d-report-audience`):

- the lesson's teacher (the writer), the student and the student's parents, always;
- the student's **current** teacher in the **same subject**, for a report no more than
  90 days old ("3 months", read as 90 days, measured from the report's `created_at`).
  A former teacher, a current teacher of another subject or of another student, and
  everyone else are refused. An unknown lesson and an anonymous user read nothing.

**Staff read reports only through the audited staff routes.** `is_staff` is not an audience
of the student and family report reads; a staff member who is also one of the parties above
reads as that party.

`reports_for_student` applies the same rule per report and returns an empty list, never an
error, to a viewer who may read none. The cursor is the last returned report's `id`. The
list route adds no rule of its own: it is `student_reports`, which wraps that service.

**Who sees a rating** (`asm-d-rating-visibility`, `dec-student-rating-visibility`): a
teacher sees an average and a count only, and only once **three or more distinct students**
have rated them; comments and individual rows are staff-only; hidden ratings leave every
average; teacher-to-student ratings never count towards a teacher's average. Ratings of a
student are staff-only. The threshold counts **students**, not raters (`Rating.student`), so
a child and their parent are one. The family sees the stars of its session's rating and a
comment only if it wrote that comment; the teacher who rated a student can write but is
not shown the rating back (no route returns it).

## Notices

Two kinds (asm-report-notices), registered by `notices.register()` from
`AssessmentConfig.ready()`. Both are in-app and email, can be switched off by each person,
link to `/assessments/reports/<session id>` and carry no name, subject or report text. Each
has its own email body under `templates/notifications/email/kinds/`; the Arabic is a draft
until `hg-arabic-review`.

| Kind | Recipients | When | Params | Dedupe key |
| --- | --- | --- | --- | --- |
| `assessment.report_ready` | the student and every linked parent, never the writer | a report is created | `starts_at` | `report:{report id}` |
| `assessment.report_reminder` | the session's teacher | a held session still has no report a day after it was recorded | `session_id`, `starts_at` | `session:{session id}` |

**Report ready** is written by `save_report` in the transaction that creates the report, so
both commit or neither does. Editing a report, a staff correction and a refused save send
nothing.

**The reminder** is `reminders.send_report_reminders(now=None, *, teacher_id=None)`, in the
shape of scheduling's reminders (ADR-0085): nothing is stored about what is due, and the
notification log's unique key is what makes it once. A session is owed one while all of these
hold: it is `held`; its close-out window is open (so it started under 7 days ago); it has no
report; its teacher still teaches that student (any active assignment between them,
ADR-0049); and it was recorded as held 24 hours or more ago (`REMIND_AFTER`; a session with
no recorded time counts from its start). The wait and the limit of one are the conductor's
choice: no committed document gives a number, and a report is prompted, never required
(`asm-d-report-mandatory`). Each session has its own transaction, a `DatabaseError` on one is
logged and the rest go on, and there is no row lock. A sweep with nothing new costs three
queries. The kind's `still_due` asks the same questions again (without the 24 hours) just
before an email is sent.

The task `kaleem.assessment.tasks.send_report_reminders` runs it. Its beat entry ships one
release after the task name (the blue-green rule): `assessment-send-report-reminders`, hourly
at minute 19, so a reminder arrives at about the time of day the session was closed out.

## Retention

Reports live as long as their lesson (they cascade with it). Ratings, 12 months (read as
365 days) after `created_at` (`asm-d-retention`): every comment is blanked, and
teacher-to-student ratings are deleted. Student-to-teacher stars live as long as the lesson.
`purge_expired` does this in one transaction and a second run changes nothing.

The Celery task `kaleem.assessment.tasks.purge_expired_ratings` runs nightly at 04:17 UTC
(`assessment-purge-expired-ratings` in `CELERY_BEAT_SCHEDULE`). Its name shipped one release
before the entry, as the blue-green rule asks, and it is idempotent under double dispatch.

## Personal data (ADR-0023, ADR-0048)

- **What:** what a teacher wrote about a child's lesson (free text, a passage, a focus tag),
  and stars with an optional comment each way. Children's data. A staff change keeps who, when
  and why, and for a correction the content before it.
- **Why:** lesson continuity for the teacher, visibility for the family, quality oversight
  for staff. No ranking or matching input in v1.
- **How long:** above.
- **Who sees:** above.

One hook pair, `assessment.records`, registered from `AssessmentConfig.ready()`
(`personal_data.py`) and covering all three models.

- **Export:** reports about the user, reports the user wrote, ratings the user gave (with
  their own comment), and ratings the user received as direction, stars and date only: no
  rater, no comment, no lesson id. Each correction of a report about or by the user (action,
  time, reason, previous content), and each hide or show of a rating the user gave (action,
  time, reason). The staff member is never named, and a teacher is told nothing about hidden
  ratings.
- **Erase** (order 500): delete reports about the user; set `author` to NULL on reports the
  user wrote; delete ratings the user gave or received, and ratings whose `student` is the
  user, so a parent's rating of a child's session goes with the child's account
  (lb-dec-erasure-semantics: anonymize in place, so a teacher's erasure leaves the family's
  reports standing). Staff changes go with their rating or report; an erased staff member's
  changes to other people's records stay, with no actor.

`tests/test_personal_data_hooks_cover_every_model.py` has no pending entry for
`assessment`: all three models are covered.

## Boundaries

`assessment` may import `kaleem.platform` and call `identity.services` and
`scheduling.services` (and `platform.staff_reads` and `platform.permissions` for the staff
routes); as a notifications producer it calls `notifications.services` (ADR-0059), for the
two kinds under "Notices". Four contracts in `backend/pyproject.toml` hold it (ADR-0051): the
"except identity and scheduling" forbidden contract with three named transitive edges
ignored, and a mirror for each of `identity.models`, `scheduling.models` and
`notifications.models`. Tests are exempted from the identity and scheduling mirrors because
they build users and lessons directly. No new events.

## Frontend (dashboard)

`dashboard/src/features/assessment/`. No backend change came with the teacher's screen
(asm-teacher-report-ui): it consumes `GET`/`PUT assessment/sessions/<id>/report/` and
`GET assessment/reports-due/` as shipped.

- **The form** (`components/ReportForm.tsx`) edits schema v1. `reportFormSchema` in
  `schemas.ts` mirrors `content.py` (Covered required after trimming, 2,000 characters,
  the seven focus slugs, a passage that is all blank or whole and inside the surah) against
  `quran.ts`, a copy of `quran.py`'s 114 ayah counts. It checks what the form holds as
  strings; `toPayload` sends whole numbers and leaves out a blank optional field and an empty
  passage to keep the stored document minimal (the server would also accept `null` or
  `""` there), and sends numbers as numbers, because the server is strict and refuses a
  number as a string. The
  server stays the authority: its 400 lands under the field it names.
- **When the form shows** is the server's decision only. `ReportDetailPage` renders the form
  when the view's `may_write` or `may_edit` is true and the read-only `ReportDetail`
  otherwise; the client never works the 7-day window out. A save refused with 409 (the
  window closed under an open form) refetches the view, and the form stays up read-only with
  the server's sentence; a 403 or 404 takes it away for the unavailable state.
- **Reports due** (`components/ReportsDueSection.tsx`) is the teacher's list on
  `/assessments`, above the reports list for someone who is also a student or a parent. Its
  query key sits under booking's `["sessions"]`, so a close-out and a save both refresh it
  with no change to booking, and Home's "Needs a report" rows carry the same write link.
- **Close-out hands off to the form.** Booking's `CloseOutControl` navigates to
  `/assessments/reports/<id>` after a confirmed **Delivered** (never after **Student
  absent**, which cannot have a report), by path only: booking imports nothing from
  assessment.
- **Data kept on the device:** none. An unsent draft lives in the component's memory and is
  dropped on leaving; it is never written to storage (ADR-0023).
- **The rating of the student** (asm-ratings) is five optional stars at the bottom of this
  form, staff-only ("Optional. Only kaleem staff see it."). It is a separate write, sent
  after the report is stored (`PUT assessment/sessions/<id>/rating/`); if only that fails
  the form says the report was saved. The stars are not read back, so a reopened report
  shows them empty.
- **Rating a session** (asm-ratings). `components/RateSessions.tsx` sits above the reports
  list on `/assessments` for the chosen student (the same `?student=` picker) and renders
  nothing when there is nothing to rate. A row says whose rating it is ("You rated 4 of 5",
  "Your parent rated 5 of 5", "{name} rated ...", "Another parent rated ...") and offers
  Rate or Change rating. `RateSessionDialog` holds `RatingInput` (required) and an
  optional comment with its counter and "Only kaleem staff read comments."; it warns when a
  save replaces someone else's rating. The dialog is owned by the list, not the row, so a
  409 (the window closed while it was open) keeps its sentence on screen after the list
  refetches and the row leaves. On close, focus goes to the button that opened the dialog,
  else to the list's heading, else (the last row left, so the section is gone) to the page's
  heading, which `ReportsSection` hands in as `fallbackFocus`. `RatingSummaryCard` shows a teacher's average, or, below
  three students, one sentence and no number.

**Staff oversight** (asm-admin-oversight) lives in `dashboard/src/features/admin/assessment/`
under `/staff/assessment` (held sessions without a report, ratings by teacher),
`/staff/assessment/teachers/$teacherId` (one teacher's ratings, with hide and show behind a
reason dialog) and `/staff/assessment/reports/$sessionId` (`ReportForm` in `mode="staff"`:
never locked, no stars, a required reason, saved through the staff write). Its copy is the
lazy `staffAssessment` catalogue (Arabic is a draft until `hg-arabic-review`). The reads are
audit-logged, so none refetches on its own. A corrected report shows one line, "Corrected by
kaleem staff on {date}", to the family and the teacher.

## Not here yet

A notice of a hidden rating, an edited report or a corrected one; a second reminder or a
digest; telling staff about a missing report (they have the list on `/staff/assessment`); a screen for the staff-read log or for hide and show history; staff views
of teacher-to-student ratings; a teacher reading back their own rating of a student; a "rate your session" reminder; a progress snapshot; a teacher's list of reports already filed (a filed report is reachable to edit only
by its URL until its window closes). The write contract flow ("a filed report persists and
leaves Reports due") is `dashboard/e2e/report-form.spec.ts`; the reading side is
`/assessments` (a student's own list, a parent's per-child list with the choice in
`?student=`) and `/assessments/reports/<sessionId>`, covered by `e2e/report-views.spec.ts`.
Rating is covered by `e2e/ratings.spec.ts`, staff oversight by
`e2e/assessment-oversight.spec.ts`.

## E2E fixture

`seed_e2e_assessment` (a management command, DEBUG-guarded like every e2e seed) files the
fixture report on the assessment teacher's earliest held lesson and deletes any report or
rating a flow left on that teacher's lessons in the window, so a reseed converges (and
`e2e/ratings.spec.ts` starts from no rating). It reaches lessons
through `scheduling.services.sessions_between` and writes through `services.save_report`, so
no import contract changes. Filing the report leaves the student and the parent a "report is
ready" notice, and the seed then runs the reminder sweep for this teacher alone with its clock
`REMIND_AFTER` ahead, so the teacher holds one reminder for `heldUnreported`. The accounts and the four lesson states it works on are described
in `docs/architecture/scheduling.md` ("E2E fixtures") and
`docs/superpowers/specs/2026-10-25-asm-e2e-fixtures-design.md`; the TS side is
`dashboard/e2e/accounts/assessment.ts`.

The staff oversight flows have a pair of their own (`seed_e2e_oversight_lessons` in
scheduling, then `seed_e2e_oversight` here; `dashboard/e2e/accounts/oversight.ts`), so that
nothing else moves the average they read.
