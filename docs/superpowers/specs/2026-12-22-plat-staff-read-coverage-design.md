---
name: plat-staff-read-coverage
phase: E
# plus the two remaining staff areas that ISSUES.md counts
modules: [platform, curriculum]
status: approved
created: 2026-12-22
closed: null
---

## Goal

Every staff `GET` that returns a person's data writes one `platform.StaffRead` row, and CI
refuses a new one that does not. ADR-0069 already asks for the row; the owner confirmed on
2026-12-17 that every staff read is logged. Today nothing enforces it, so `ISSUES.md` lists staff
areas that still need it. This unit finishes those areas and adds the check.

It also fixes one small defect on the teacher's course pages: the course subject's name is not
translated.

Decisions used: ADR-0069 (the log), ADR-0057 (staff work and `IsStaff`), ADR-0058 (the API answers
in the request's language), ADR-0023 (the four data points). No new decision and no ADR.

## User flow

- **Staff:** nothing changes on screen. If the audit row cannot be written, the request fails with
  a 500 and no data is returned, as on the existing audited routes.
- **A person whose data staff read:** their own data export already lists reads that name them, as
  an action and a time. It now includes the reads added here.
- **A teacher using the dashboard in Arabic:** the subject on `/curriculum` and
  `/curriculum/$courseId` reads in Arabic, as it already does in the subject picker.

## Data model delta

None, and no migration. `action` is free text checked by a pattern in `staff_reads.record`.

The four points for the rows added (ADR-0023), all unchanged from ADR-0069: **what**, the staff
user's id, an action name, the ids of the people shown and a time; **why**, accountable staff
access; **how long**, 12 months, then the nightly purge; **who sees it**, nobody in the app, and the
person in their own export. Erasing a person already deletes their rows.

## API delta

No route, request, status code or response shape changes.

### Which answers record

1. **Every staff `GET` whose body holds a person's data.** One row per request, written with
   `staff_reads.record` after the data is loaded and before the response is built, in the request's
   transaction (`ATOMIC_REQUESTS`).
2. **A staff write that answers with the same body as such a `GET`** records the same read. This is
   what `assessment`'s report `PUT` does. If the row cannot be written, the write rolls back too.

### Who is named

- Everyone whose data the body holds, by user id, once.
- Not a staff member who appears only as who did something.
- A list of totals still names the people behind them when a total can come from one person.
- A body about nobody (an empty list) writes no row.
- A 400, 403 or 404 writes no row.

### The course subject

`subject.name` in the course list and the course tree goes through
`curriculum.services.subject_display_name`, as `curriculum/subjects/` and the student's lesson view
do. The slug does not change, and a subject with no catalogue entry keeps its stored name. Course
writes answer with the same tree, so they are translated as well.

## The check

One backend test walks the resolved URLconf, as `test_api_versioning_is_enforced.py` does.

- **A staff `GET`** is a DRF view that answers `GET` and either has `IsStaff` in
  `permission_classes` (alone or combined) or is mounted under a `staff/` path segment. The path
  rule catches a view that sets its permissions another way.
- **It is recorded** when its `get`, or a helper in the same class or module that `get` calls,
  calls `staff_reads.record`. Anything the test cannot follow counts as not recorded, so it fails
  closed.
- **Otherwise it must be on the allowlist**, a dictionary of view to reason. It starts with two
  entries: `analytics.StaffOverviewView` (counts only; analytics reads run under ADR-0070's write
  guard) and `curriculum.StaffQuestionsView` (the application form's questions; nobody's data).
  An entry that matches no staff `GET`, or a view that does record, fails the test.

It reads code, so it proves the call is there, not that it names the right people. Each route's own
tests prove that. It covers `GET` only.

## Frontend

None. No dashboard file changes.

## Module boundaries

Each owning module's `api/` layer calls `platform.staff_reads`, as other staff routes do. No new
import edge, event or import-linter change. The check lives in `backend/tests/`, outside every
module.

## Out of scope

- The Django admin, which logs changes and not reads. ADR-0057 keeps it break-glass only. The
  `ISSUES.md` line stays, reduced to this.
- Staff writes whose answer is not the body of an audited `GET`. Who acted is on the row they write.
- A screen that reads the log.
- The privacy notice and other legal texts.
- Other untranslated subject names (`ISSUES.md` has today's agenda).

## Test plan

- Per newly recorded route: the row has the right actor, action and subjects; an empty body writes
  none; a refused or not-found request writes none; a failed write is a 500 with no data in the
  body.
- Per write that answers with an audited body: it records the same read, and a failed audit write
  leaves the change undone.
- The check: green on the real URLconf; red for an unrecorded view, for a view that records only in
  `post`, for a view found only by its path, and for a stale allowlist entry; and it must find known
  staff routes, so an empty walk cannot pass.
- Course list and course tree: Arabic under `Accept-Language: ar`, English without it, the same slug
  in both, and a name with no catalogue entry unchanged.
- **e2e: none added.** Playwright cannot see the table, and nothing changes on screen. The existing
  staff specs drive these routes and must stay green, which proves the added write does not break
  them in a real browser.

## Open questions

None.
