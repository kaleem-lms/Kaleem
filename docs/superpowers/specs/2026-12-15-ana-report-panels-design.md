---
name: ana-report-panels
phase: v1 (wave 5, ana stream)
modules: [analytics, assessment (one read service), dashboard home]
status: in-progress
created: 2026-12-15
closed: null
---

## Goal

Close "the student and the parent see the report" on Home, and show a teacher which lessons
still need one. Three role dashboards are live (backend `origin/main` 48687e5, dashboard
`origin/main` a75a8d8). Each one left a block for this unit:

- **Learning** (student) reserved a last-report card (ana-student-dashboard spec, "the
  last-report card is reserved").
- **Family** (parent) listed "reports per child" as out of scope for `ana-report-panels`.
- **Teaching** (teacher) has To close, the week strip and Today, but nothing about
  reports. `assessment.services.reports_due` exists, and Home does not read it.

The reports themselves are already readable at `/assessments` (asm-report-views). This unit
reads them through assessment's services into the three existing analytics reads, then
renders one block per panel. It adds no route and no table.

Decisions applied: `asm-d-report-audience` (who may read a report; enforced by assessment,
unchanged), `asm-d-report-mandatory` (prompted but optional: "needs a report" is a prompt,
never a block), `ana-dec-dashboard-placement` (Home panels), `dec-cur-terminology` (the copy
says *session*), `dec-lesson-outcomes` (only a held lesson in its 7-day window can be
reported).

## User flow

1. **Student, Learning panel.** After Attendance comes a **Last session report** block. It
   holds the student's newest report, as the same row `/assessments` shows first (date,
   subject, teacher, duration, focus chip, the first two lines of "covered"). The whole row
   links to `/assessments/reports/<sessionId>`. With no report: "No session reports yet".
2. **Parent, Family panel.** Each child's card gains a **Last report** line: the session date
   and subject, plus a "Read the report" link (the child's name is in its accessible name) to
   `/assessments/reports/<sessionId>?student=<childId>`. With none: "No report yet".
3. **Teacher, Teaching panel.** After To close comes **Needs a report: N**. Up to five rows
   follow, oldest first: the session date, subject and student, and "Report by <date>"
   (`editable_until`). Beyond five, "and N more". At zero: "No reports waiting". The rows
   carry no action yet, because no report form exists. asm-teacher-report-ui adds the
   write link to these rows and invalidates the dashboard after a save.
4. **Leaving the list.** Once a report is filed (today only through
   `PUT assessment/sessions/<id>/report/`), the next read no longer lists that lesson. A row
   also leaves when its 7-day window closes. Closing a lesson as held adds one. Close-out
   already invalidates `["sessions"]`, which is the teacher dashboard's key prefix.
5. **Loading and errors** are each panel's existing ones. The new data is in the same
   response, so it adds no new spinner and no new alert.

## Data model delta

None. No model and no migration. Everything is read per request through
`assessment.services`.

**Personal data (ADR-0023).**

- **What:** a student's newest report: its lesson's date, subject, teacher, duration, plus
  `covered` and `focus` only. A parent sees each child's newest report's date and subject.
  A teacher sees their own held, unreported lessons: date, subject, student name and
  deadline. Students may be minors, so a report is children's data.
- **Why:** families see progress (roadmap B4). Teachers are prompted to report
  (`asm-d-report-mandatory`).
- **For how long:** nothing is stored. The browser keeps it in React Query's memory cache
  only.
- **Who sees it:** exactly the audience that `/assessments` and `GET reports-due/` already
  serve. The student sees their own reports, a parent sees their own children's (one hop
  from the same data on `/assessments`), and a teacher sees their own lessons. The new
  assessment read enforces this itself (below). No new audience, no DSAR hook (analytics
  stores nothing, ADR-0048).

**Expand/contract.** Additive only: one new field on each of three existing responses.
The previous bundle's zod schemas strip unknown keys, so it ignores them. ship.sh switches
frontends after the backend, so the new bundle meets the new API. A new-bundle tab during a
rollback fails the panel's parse and shows that panel's error state; the rest of Home still
works. This is the same trade the teacher dashboard spec accepted.

## API delta

All three routes already exist under `/api/v1/analytics/` (ADR-0029). The permissions are
unchanged.

- `GET student/dashboard/` gains `last_report`: `null` or the `GET assessment/reports/` row
  shape (`session_id`, `lesson{starts_at, duration_minutes, subject_slug, subject_name,
  teacher_name, student_name}`, `report{id, content{schema_version, covered, focus?},
  created_at, updated_at}`). Content is cut to what the row shows: no homework, plan or
  passage.
- `GET family/` gains, per child, `last_report`: `null` or `{session_id, starts_at,
  subject_name}`.
- `GET teacher/dashboard/` gains `reports_due`: every row of `reports_due(teacher)`, oldest
  first, each `{session_id, starts_at, duration_minutes, subject_name, student_name,
  editable_until}`. The 7-day window bounds the list.

Each `subject_name` is translated by a `pgettext("subject name", …)` field, as assessment's
serializers do.

**New assessment read** (`kaleem/assessment/services.py`):

```python
def latest_reports(viewer, student_ids) -> dict[int, ReportEntry]
```

It returns the newest report (by id, the order `/assessments` lists) of each student in
`student_ids` whose every report the viewer may read: themself, a child of theirs, or any
student for staff. Other ids are dropped silently and never raise. The cost is a constant
number of queries however many students: one children read, one `DISTINCT ON (student_id)`
report query and one `scheduling_services.sessions_by_id`. The current-teacher branch of
`asm-d-report-audience` is deliberately not served here (no Home panel needs it).

**Analytics** (`kaleem/analytics/services.py`, all still `@read_only`):
- `StudentDashboard.last_report: ReportEntry | None`
- `ChildOverview.last_report: ReportEntry | None` (one `latest_reports` call for all
  children)
- `TeacherDashboard.reports_due: tuple[ReportDue, ...]`

## Frontend

- **Route:** `/` (unchanged). The Home loader also loads the `assessment` catalogue for a
  student, because the reused `ReportRow` reads it.
- **Student:** `StudentDashboardPanel` renders a `LastReport` block (h3 plus a one-item
  `ul` of the existing `ReportRow` from `features/assessment`, `student = me.id`). The zod
  schema gains `last_report`. The streak card (`eng-dashboard-ui`) still goes after it.
- **Parent:** `ChildCard` gains the Last report line. The family zod schema gains
  `last_report`.
- **Teacher:** new `features/analytics/teacher/ReportsDue.tsx` (an h3 with its count, an
  `ol` of up to five rows, each with a `<time dateTime>`, then the "more" line), mounted
  after To close. The teacher zod schema gains `reports_due`.
- **Copy:** new keys in `learning`, `familyHome` and `teacherDashboard`, EN and AR, with
  i18next plurals (Arabic has six forms). Dates go through `Intl.DateTimeFormat(i18n.language)`
  and numbers through `Intl.NumberFormat`. The Arabic is owed to **hg-arabic-review**
  (deferred to the final pass by the owner; it holds this spec's closure, not the merge).
- **Styles:** existing primitives and token utilities. Logical properties keep it RTL-safe.
  Touch targets are at least 44px (ReportRow already is). All code is in the lazy `/`
  chunk, so `check-bundle-budget.mjs` is unchanged.

## Module boundaries

`analytics` calls `assessment.services` (already imported for the staff overview).
`assessment` calls `identity.services.get_children` and `scheduling.services.sessions_by_id`.
Both edges are already allowed (ADR-0051, ADR-0070), so no import-linter contract changes.
There is no ADR and no event.

## Out of scope

- The write link and the report form on the needs-report rows (asm-teacher-report-ui).
- Ratings (asm-ratings), report notices (asm-report-notices), the streak card
  (eng-dashboard-ui).
- More than one report per student on Home; a report list for teachers.
- Translating the Today agenda's `subject_name`, which is sent untranslated today. That
  goes in `ISSUES.md` (D10).

## Test plan

**Backend (pytest, failing first, each regression test mutation-checked):**
- `latest_reports`: the newest report per student; a student with none is absent; another
  family's child, a stranger and an anonymous viewer get nothing; staff get any student; a
  teacher-only viewer gets nothing; the query count is the same for 1 and 5 students; it
  runs under `read_only`.
- Student dashboard: `last_report` is the newest report and `None` when there is none. A
  report about a lesson the user *taught* never appears. Exact keys on the wire: content
  holds only `schema_version`, `covered` and `focus`.
- Family overview: each child has their own last report; a co-parent sees the same one;
  no other family's report appears; the query count stays constant for 1 and 3 children
  (today's test, with the new total).
- Teacher dashboard: `reports_due` equals `assessment.reports_due`. A report filed
  removes its row. A student-absent, scheduled or out-of-window lesson is never listed. A
  teacher who is also a parent gets teaching rows only. The subject name is translated
  under `Accept-Language: ar`.
- The `__all__` / `read_only` contract test stays green.

**Dashboard (vitest):** each schema accepts the payload with and without `last_report` /
`reports_due` rows, and refuses a missing field. LastReport renders `ReportRow` with the
right link and search, plus the empty state. ChildCard shows the line, the link's name
with the child, and "No report yet". ReportsDue shows the count, five rows, "and 2 more"
for seven, the empty text and h3 under h2. The Home loader loads `assessment` for a
student only.

**e2e (D3)**, new `dashboard/e2e/report-panels.spec.ts`, serial, on asm-e2e-fixtures'
accounts. `heldUnreported` is owned by this unit:
1. `asmTeacher` on `/` sees the `heldUnreported` row (found by its `<time dateTime>` from the
   dashboard response). The flow files a report on it through the real
   `PUT assessment/sessions/<id>/report/` with CSRF across the subdomains, reloads, and the
   row is gone (UI and response).
2. `asmStudent` on `/` sees Last session report with the text just filed, both on load and
   after a reload. Following it opens the detail with that text. Axe runs in light and
   dark, asserting `color-contrast` ran.
3. `asmParent` on `/` sees the child's Last report line. Its link opens the same report.

A CI retry finds its own earlier write: the PUT replaces the report, and a missing row at
the start counts as already filed. Flows 2 and 3 assert against the report id the response
names, which must be at least the filed one, so a later unit filing a newer report cannot
redden them. Mutation checks: drop the `latest_reports` call (flows 2 and 3 go red); skip
the reported filter in the teacher read (flow 1 goes red). **Not covered by e2e:**
cross-family refusal and DST (backend), Arabic with a populated block (unit render; the
existing `/` sweeps see the empty states), Safari/iOS (no Apple device). Time budget: +30 s.

## Open questions

None block the build. Owed and deferred by the owner's standing decision: **hg-arabic-review**
(the new copy) and the phone pass. For the owner's approval: a child's newest report
(date, subject, teacher, "covered") now shows on Home to the same people who can already
read it at `/assessments`.
