---
name: asm-admin-oversight
phase: v1 (wave 6, assessment stream; roadmap B3/B4)
modules: [assessment, scheduling (one new read service), identity (existing read services), platform (existing staff-read log), dashboard (admin, assessment)]
status: approved
approved: 2026-12-17 (owner, as written, plus the staff-read rule below)
created: 2026-12-17
closed: null
---

## Goal

Staff can oversee reports and ratings from the dashboard (ADR-0057, `dec-admin-surface`). Today
the `Rating.hidden` flag exists and every average already ignores hidden rows, but nothing can
set it; staff have no list of held sessions without a report (the Home tile `unreported_lessons`
is a count with no page); and a report cannot be changed once its 7-day window closes, even by
staff. This unit adds, for `is_staff` users only:

1. a list of held sessions from the last 30 days that have no report;
2. rating distributions per teacher, and each teacher's individual ratings with comments;
3. hiding and showing a rating, with a reason;
4. correcting a report at any time, with a reason;

5. staff read reports only through the audited staff routes: a staff account that is not
   a lesson's teacher, student or parent no longer reads a report through the student and
   family report routes (see "Staff read reports only through the audited staff routes");

and an audit trail: every staff read writes a `platform.StaffRead` row (ADR-0069), and every
staff change writes an `assessment.StaffChange` row that keeps who, when, why and, for a
report, the content before the change.

## Decisions this spec rests on

| Id | Answer used here |
| --- | --- |
| `asm-d-rating-visibility` | Option 2 (owner, 2026-12-16): the teacher sees the average only at 3 or more distinct students; comments are visible only to their writer and staff; **staff can hide a rating**. |
| `asm-d-parent-rating` | Per session, one rating per family. A family's later save keeps `hidden` (asm-ratings), so a hidden rating stays hidden when the family changes it. |
| `dec-student-rating-visibility` | Teacher-to-student ratings stay out of every screen here (no staff view of them in this unit). |
| `dec-admin-surface` | Day-to-day staff work is in the dashboard under `/staff`. |
| `asm-d-retention` | Unchanged: comments blanked at 365 days by the existing job. |
| ADR-0069 | One staff-read log; every staff GET that returns a person's data records before it answers, in the request's transaction. |

## User flow

All of it is staff-only: a non-staff user is refused by the server (403) and sent home by the
existing `/staff` route guard.

1. **Staff home** gets an "Assessment" card. The Home tile "Unreported" (`StaffOverviewPanel`),
   which has no link today, links to the same page.
2. **`/staff/assessment`** has two sections.
   - **Sessions without a report**: held sessions that started in the last 30 days and have no
     report, oldest first. A row shows date and time (the viewer's zone), subject, teacher,
     and either "Teacher can report until {date}" or "Report window closed". No student name.
     At most 200 rows, with a note when there are more. Empty: "Every held session in the last
     30 days has a report."
   - **Ratings by teacher**: a table of teachers with at least one rating from a family. Columns:
     teacher, average (visible ratings, one decimal, or "None"), ratings, students, the 1-to-5
     distribution (as numbers, with a visually hidden label per star), hidden, and "Teacher
     sees": "Average" or "Withheld (fewer than 3 students)". The name links to the teacher page.
3. **`/staff/assessment/teachers/$teacherId`**: the same summary for one teacher, then their
   ratings newest first (20 per page, "Show more"): date of the session, subject, stars,
   "Rated by the student" / "Rated by a parent", the comment (or "No comment"), a "Hidden"
   badge, a "Report" link when the session has a report, and **Hide** or **Show**.
   - Hide / Show opens a dialog with a required reason (1 to 500 characters, hint "Don't
     include names") and Confirm. On success the dialog closes, a toast confirms, the row and
     the summary refetch, and focus returns to the row's button. A reload shows the new state
     and the new average.
4. **`/staff/assessment/reports/$sessionId`**: the report-correction page.
   - It shows the lesson facts, the report form prefilled with the current content (the
     teacher's form in a staff mode: never locked by the window, no star rating of the student),
     a required "Reason for the correction" field (1 to 500 characters), and the list of earlier
     corrections (date and reason).
   - Save stores the content, adds a history row, shows a toast and keeps the page. A reload
     shows the corrected text.
   - No report: "This session has no report to correct." Reached from the rating rows and from a
     new "Report" link on held rows of `/staff/lessons`.
5. **Families and the teacher** reading a corrected report (`/assessments/reports/$sessionId`)
   see one line under it: "Corrected by kaleem staff on {date}". They
   never see the reason, the previous text or who made the change. Hiding a rating is never
   shown to the family or the teacher; it only changes the teacher's average, as asm-ratings
   already computes.
6. Errors: each list has a load error with a retry (the `RetryAlert` pattern); a 400 lands under
   the field it names (`reason`, or a report field); a 404 on a stale id shows the not-found
   state; a failed save keeps what was typed.

## Data model delta

One migration, `assessment/0003`, additive only.

- **`SessionReport.corrected_at`**: `DateTimeField(null=True, blank=True)`. Set by a staff
  correction, never cleared. It is what readers see ("Corrected by kaleem staff on ...").
- **`StaffChange`** (new table), one row per staff change, over time:

| Field | Type |
| --- | --- |
| `actor` | FK User, `SET_NULL`, null, `related_name="+"` |
| `action` | `rating_hidden` \| `rating_shown` \| `report_corrected` |
| `rating` | FK `Rating`, null, `CASCADE`, `related_name="+"` |
| `report` | FK `SessionReport`, null, `CASCADE`, `related_name="+"` |
| `reason` | `CharField(500)`, `CHECK` length 1 to 500 |
| `previous_content` | `JSONField(null=True)`: the report content before a correction |
| `created_at` | `auto_now_add` |

  A `CHECK` ties the action to its target: a rating action has `rating` and no `report` or
  `previous_content`; `report_corrected` has `report` and `previous_content` and no `rating`.
  Index `(report, created_at)`.

```
Rating 1 ── 0..n StaffChange (rating_hidden | rating_shown)
SessionReport 1 ── 0..n StaffChange (report_corrected, previous_content)
StaffChange ──> User (actor, SET_NULL)
```

**ADR-0023, the four points.**

- **What:** staff read lesson facts, a teacher's name, family ratings with their comments and
  whether a student or a parent wrote them, and reports. Staff write a reason (free text, kept
  short and asked not to name people) and, for a correction, the old content is kept.
- **Why:** quality oversight: abusive or mistaken ratings, wrong reports, teachers who do not
  report.
- **How long:** `StaffChange` rows live as long as their rating or report (`CASCADE`), so they go
  when the session, the student or the teacher is erased. `StaffRead` rows: 12 months (ADR-0069).
  Comments still blank at 365 days.
- **Who sees:** staff only. Readers of a report see `corrected_at` only.

**Personal-data hooks** (`assessment/personal_data.py`, the existing `assessment.records` pair):
`MODELS` gains `assessment.StaffChange`.
- Export: the report's student and its author get each correction of that report as action,
  time, reason and the previous content. The family member who rated gets each hide or show of
  that rating as action, time and reason. The staff member is never named. The teacher gets
  nothing about hidden ratings, for the same reason `ratings_i_received` carries no rater.
- Erase: rows go with their rating or report (existing deletes cascade). An erased staff
  member's rows keep their content with `actor = NULL`.

**Expand/contract.** A new table and a nullable column. The previous release never reads or
writes either. `corrected_at` is a new response field; the dashboard's zod objects strip unknown
keys, so the previous bundle ignores it.

## API delta

All routes are under `/api/v1/assessment/staff/`, `IsStaff`, session auth and CSRF, JSON only
for writes (415 otherwise). Subject names use the existing `SubjectNameField`. No new
`error_code`.

| Route | Does | StaffRead action (subjects) |
| --- | --- | --- |
| `GET unreported/` | `{results: [{session_id, starts_at, duration_minutes, subject_name, teacher_id, teacher_name, report_due_until, window_open}], truncated}`. Held sessions started in `[now - 30 days, now]` with no report, oldest first, at most 200. | `assessment.staff_unreported_viewed` (teachers returned) |
| `GET ratings/` | `{results: [summary], truncated}`. A summary is `{teacher_id, teacher_name, average \| null, count, students, hidden, distribution: {"1".."5"}, teacher_sees_average}`, for every teacher with a family rating, by name, at most 200. Counts are of visible ratings except `hidden`. | `assessment.staff_rating_summaries_viewed` (teachers) |
| `GET teachers/<id>/ratings/?before=&limit=` | `{summary, results: [{rating_id, session_id, starts_at, subject_name, stars, comment, rated_by, hidden, has_report, created_at}], next_before}`. Keyset by rating id, newest first, `limit` 1 to 100 (default 20). 404 without a teacher profile. | `assessment.staff_teacher_ratings_viewed` (the teacher, plus each row's student and rater) |
| `PUT ratings/<id>/visibility/` | Body `{hidden: bool, reason}`. 200 `{rating_id, hidden}`. 404 unknown id or a teacher-to-student rating; 400 `hidden` not a bool, `reason` blank or over 500. Already in that state: 200 and no change row. | none (the body names nobody) |
| `GET sessions/<id>/report/` | `{session_id, lesson, report, corrections: [{created_at, reason}]}`, `lesson` the existing `ReportLesson`. 404 unknown session or no report. | `assessment.staff_report_viewed` (student, author) |
| `PUT sessions/<id>/report/` | Body `{content, reason}`. Replaces the content at any time, sets `corrected_at`, writes `StaffChange(report_corrected, previous_content)`; the author is kept. Content is validated by `parse_report_content` (400 keyed by field), reason as above. Unchanged content: 200, no write. Answers the GET body. | as GET |

The report read in every existing route gains `corrected_at` (`ReportInfo.corrected_at`, last
field with a default `None`; `ReportSerializer`).

**Services** (`assessment.services`, each taking the staff `actor` where it writes):
`staff_unreported(now)`, `staff_rating_summaries()`, `staff_teacher_ratings(teacher_id, *,
before, limit)`, `staff_set_rating_hidden(actor, rating_id, hidden, reason)`,
`staff_report(session_id)`, `staff_correct_report(actor, session_id, content, reason)`. Writes
lock their row (`select_for_update`) so the previous content and the state check are exact.
Distributions are one aggregate query (`Count(..., filter=Q(stars=n, hidden=False))`); lesson
facts come in one `scheduling.services.sessions_by_id` call and names in one
`identity.services.get_users` call, so each list costs a constant number of queries.

### Staff read reports only through the audited staff routes

The student and family report reads stop treating `is_staff` as an audience. After this unit a
report is read through `GET sessions/<id>/report/`, `GET reports/?student=` and the Home
`latest_reports` panels only by the lesson's teacher, the student and the student's parents (and
the 90-day current-teacher rule, unchanged). A staff account with none of those relations is
refused the same way an unrelated user is: 403 on the one-lesson route, an empty 200 on the list,
and absent from `latest_reports`. A staff member who is also the lesson's teacher, the student or
a parent keeps reading as that party. Staff read reports through `GET sessions/<id>/report/`
under `staff/` only, which writes the `StaffRead` row (above).

The change is in `assessment.services`: `_sees_every_report_of` loses its `is_staff` clause and
`latest_reports` no longer widens its audience for staff. It is a narrowing, so the previous
dashboard bundle (which only ever shows these screens to the family and the teacher) is
unaffected. The architecture doc's audience sentence changes with it.

**Scheduling** gains one read, `held_session_ids_between(start, end)`: ids of held sessions
that started in `[start, end)`, at most 31 days, beside the existing
`held_session_ids_in_window`. Assessment subtracts `reported_session_ids` and reads the facts of
at most 201 with `sessions_by_id`.

## Frontend

- **Routes** (staff only, under the existing `/_authed/staff` guard):
  `/staff/assessment`, `/staff/assessment/teachers/$teacherId`,
  `/staff/assessment/reports/$sessionId`. A new lazy catalogue `staffAssessment` (en, ar; the
  Arabic is a draft until `hg-arabic-review`), loaded by the `/staff` layout loader for the home
  card's label.
- **Components** in `src/features/admin/assessment/`: `UnreportedList`, `TeacherRatingsTable`,
  `RatingSummary` (shared by both pages), `TeacherRatingList`, `VisibilityDialog`,
  `ReportCorrection` (page body and history). Each has loading, empty, error-with-retry and
  success states, tokens and existing `@/ui` primitives only, names isolated with U+2068/U+2069,
  dates in the viewer's zone, `dir="auto"` on comments and report text.
- **Reuse:** `ReportForm` gains an optional `mode="staff"`: not locked by the server's flags, no
  star rating of the student, a required reason field, and it saves through the staff PUT.
  Teacher mode is unchanged. `ReportDetail` shows the "Corrected by kaleem staff
  on {date}" line when `corrected_at` is set.
- **Existing staff screens:** `StaffHomePage` gets the card; `StaffOverviewPanel`'s
  `unreported_lessons` tile links to `/staff/assessment`; `StaffSessionsTable` gets a "Report"
  link on held rows.
- **API** in `src/features/admin/assessment/{api,queries,schemas}.ts`. A visibility change
  invalidates that teacher's ratings and the summaries; a correction invalidates the staff report
  and the family `report` query for that session.
- Done means built, deployed to staging and clicked through by the conductor's agent pass
  (`dec-d9-substitute`) as staff in both themes, Arabic RTL and 320px.

## Module boundaries

`assessment` owns all of it, including `StaffChange`. It calls `scheduling.services`
(`sessions_by_id`, the new `held_session_ids_between`), `identity.services` (`get_users`,
`get_teacher_profile`) and `platform.staff_reads.record`, `platform.permissions.IsStaff`, as
messaging's and scheduling's staff views already do. No import contract changes, no event, no
notification.

## Out of scope

- Notifying a teacher or family of a hidden rating or a corrected report.
- Staff writing a missing report, deleting a rating or report, or editing a comment.
- Any view of teacher-to-student ratings.
- A screen for the `StaffRead` log or for hide/show history (the Django shell, as ADR-0069).
- Ranking, matching or pay by rating; rating trends over time.

## Test plan

- **Backend:**
  - each service: the 30-day bounds and the window flag; reported sessions left out; the
    200 cap and `truncated`; distributions with hidden rows; `teacher_sees_average` at 2 and 3
    students (a child and parent count as one); the keyset page; `rated_by`;
  - `staff_set_rating_hidden`: a change row with the reason and actor; the same state writes
    none; a teacher-to-student rating is a 404; the teacher's own `rating-summary` moves (the
    hidden rating leaves it), mutation-checked;
  - `staff_correct_report`: after the window it succeeds where `save_report` refuses;
    `previous_content` is the old content; `corrected_at` set; the author unchanged; invalid
    content and reason refused with nothing written; unchanged content writes nothing;
  - every route: 403 for a teacher, a parent and a student (CSRF enforced on writes), shapes,
    400/404/415, and a constant query count at 1 and 5 rows;
  - per ADR-0069 decision 7: each GET writes its `StaffRead` row with the right subjects, an empty
    list writes none, and a failing `record` fails the request;
  - the `CHECK` constraints at the database; the migration; the export and erase hooks through
    `personal_data_contract`;
  - `corrected_at` in the family report routes;
  - the staff-read rule: a staff-only account is refused on the one-lesson report route (403),
    gets an empty page from the list and nothing from `latest_reports`, exactly as an
    unrelated user does; a staff user who is also the lesson's teacher or the student still
    reads; each test mutation-checked by restoring the staff clause;
  - `held_session_ids_between` in scheduling (bounds, outcome, the 31-day limit).
- **Dashboard (vitest):** each component state; the dialog's required reason, its 400 and focus
  return; staff mode of `ReportForm` (no stars, never locked, reason required, the 400 placement)
  with teacher mode's tests untouched; the corrected line; the tile link; catalogue parity.
- **e2e** (`dashboard/e2e/assessment-oversight.spec.ts`, serial, about 35 s), on new dedicated
  accounts `e2e.oversight.teacher` and `e2e.oversight.student` with four held lessons, seeded by
  `seed_e2e_oversight_lessons` (scheduling) and `seed_e2e_oversight` (assessment: family ratings 5
  and 1 on two lessons, reports on three, and every `hidden`, `corrected_at`, change row and report
  text reset):
  1. **a hidden rating changes the average after a reload**: staff open the teacher from the
     table and read 3.0 from 2 ratings; hide the 1-star rating with a reason; after a reload the
     average is 5.0 and the row is Hidden; Show it again restores 3.0 after a reload (the cleanup).
     Mutation-checked with the service not writing `hidden`;
  2. the unreported lesson is listed under the oversight teacher's name;
  3. staff correct a report, a reload keeps the text, and the student, in a second context,
     reads the corrected text and the "Corrected by kaleem staff" line;
  4. a teacher gets 403 from `GET ratings/` and from the visibility `PUT` (CSRF token sent), and
     `/staff/assessment` lands on `/`.

  `/staff/assessment` joins `e2e/routes/admin.ts` (Arabic, reflow and axe sweeps as staff); the two
  detail routes go in `NOT_SWEPT`, covered by flows 1 and 3. **Not covered by e2e:** the
  `StaffRead` and `StaffChange` rows (backend tests), the 200 cap, the export hook, Safari and
  iOS (no Apple device).
- **Owed:** `hg-arabic-review`, `hg-phone-pass` (deferred).

## Open questions

None. The owner approved the spec on 2026-12-17 as written: the "Corrected by kaleem staff on
{date}" line stays for families, and staff read reports only through the audited staff routes.
