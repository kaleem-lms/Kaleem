---
name: asm-report-views
phase: v1 (wave 4, assessment stream; roadmap B4)
modules: [assessment, scheduling (one read service), dashboard shell]
status: approved
created: 2026-11-22
closed: null
---

## Goal

Students and parents can read the reports teachers write after a session. Today they
cannot: the report exists only behind `GET assessment/sessions/<id>/report/`
(asm-report-api), and no screen shows it. `/assessments` is a placeholder, and the nav
(`dashboard/src/features/shell/nav.ts`, the `/assessments` item) hides it from parents.
This unit does three things. It adds a paginated per-student list endpoint over the existing
`assessment.services.reports_for_student`. It adds a list and a detail view to
`/assessments`, with a picker for a parent who has more than one child. And it opens the
Assessments nav item to parents.

## Decisions this spec rests on

| Id | Answer used here |
| --- | --- |
| `asm-d-report-audience` | Answered (option 2, 90 days), as recorded in the asm-report-api spec. Who may read a report is exactly `assessment.services.can_read_report` / `reports_for_student`. This unit adds no rule of its own. |
| `asm-d-report-content` | Answered (option 2). The views render schema v1 as stored: `covered`, `homework`, `next_plan`, `focus`, `passage`. |
| `dec-quran-reference-source` | Answered (option 2). A passage shows as a surah number and an ayah range, with no Quran text and no surah names. |
| `asm-d-report-mandatory` | Answered (prompted but optional). A held session can have no report, and the views say so plainly. |
| `asm-d-retention` | Answered. Nothing new is stored, so the retention schedule does not change. |
| `dec-cur-terminology` | A booked occurrence is a *session* in all copy. The new catalogue is under `terminology.test.ts`. |

## User flow

1. **A student** opens Assessments from the nav and sees "Session reports". The list is
   newest report first. Each row shows the session date, the subject, the teacher, the focus
   (when there is one) and the start of "covered".
2. They pick a row and get its detail at `/assessments/reports/<sessionId>`. It shows what
   was covered, the homework, the plan for next time, the focus and the passage (for example
   "Surah 1, ayahs 1–7"), with a link back to the list.
3. **A parent** sees the same list for a child. If they have two or more children, or are
   also a student, a "Reports for" select picks whose list to show. The choice is held in
   the URL (`?student=<id>`), so a reload and the back link from the detail both keep it.
   With one choice, no select is shown.
4. More than one page of reports loads with a "Show more" button.
5. Empty and error states:
   - a parent with no linked child gets an empty state that links to `/family`;
   - no reports yet gets "No session reports yet";
   - a detail for a session without a report gets "No report for this session yet";
   - a detail the viewer may not read (403) or a session that does not exist (404) gets the
     same "This report isn't available" state, so the page never confirms a session exists;
   - a failed request shows an inline alert with a retry.
6. **A teacher only** still sees today's placeholder on `/assessments`. asm-teacher-report-ui
   replaces it with Reports due. A teacher who is also a student or a parent sees the reports
   list.

## Data model delta

None. There are no tables, no columns and no migration.

**ADR-0023, the four points.** Nothing new is stored. This unit puts children's data, the
report content, on a new list surface and in a new screen.
- **What:** the report fields, plus the session's date, duration, subject, teacher name and
  student name. All of these already reach the same readers through
  `scheduling/sessions/` and the report GET.
- **Why:** family visibility of the child's progress (roadmap B4), unchanged.
- **How long:** unchanged. A report lives as long as its session. Nothing is cached server
  side. The browser keeps the data in the React Query cache for the tab's lifetime only.
- **Who sees:** exactly the `asm-d-report-audience` rule, enforced by the existing service.
  The new endpoint gives a viewer who may read none of a student's reports the same empty
  page it gives for a student with no reports. It never returns a 403 or a 404 that would
  confirm the account exists.

**Expand/contract.** Every change is additive: one new route, and one new `lesson` object
on the existing report GET. The previous dashboard bundle ignores the extra field. ship.sh
stops the old backend before it switches the frontends, so the new bundle only ever talks to
the new API.

## API delta

All routes are under `/api/v1/assessment/` (ADR-0029). They use `IsAuthenticated`, session
auth and CSRF as everywhere else. Instants are UTC ISO 8601.

**New: `GET reports/?student=<id>[&before=<report id>][&limit=<n>]`**, answering 200:

```json
{
  "results": [
    {
      "session_id": 41,
      "lesson": {"starts_at": "...", "duration_minutes": 60, "subject_slug": "quran",
                 "subject_name": "Quran", "teacher_name": "...", "student_name": "..."},
      "report": {"id": 7, "content": {"schema_version": 1, "covered": "..."},
                 "created_at": "...", "updated_at": "..."}
    }
  ],
  "next_before": 7
}
```

- `student` is required and must be a positive integer. Otherwise the response is 400
  `validation_error` with `field: "student"`. The same applies to `before` (`field:
  "before"`). `limit` defaults to 20, and its range check (1–100) and message belong to
  the service.
- The rows are `reports_for_student(viewer, student, before=..., limit=...)`, newest report
  first, and each one is joined to its session's facts. `next_before` is the last row's
  report id when the page is full, otherwise `null`. A full last page is followed by one
  empty page, which is accepted to keep the service unchanged.
- A viewer who may read none of the student's reports gets `{"results": [], "next_before":
  null}`.
- `subject_name` is translated with `pgettext("subject name", ...)` through the existing
  `SubjectNameField`.
- For a family or staff viewer, the query count is the same for 1 row and 20 rows.

**Changed (additive): `GET sessions/<id>/report/`** gains the same `lesson` object. Nothing
else in the response changes. The detail screen needs the session's facts, and
`report_view` already loads them.

**Services:**
- `assessment.services.student_reports(viewer, student_id, *, before, limit) ->
  list[ReportEntry]`. The DTO is `session_id`, `lesson: ReportLesson` and `report:
  ReportInfo`. It wraps `reports_for_student` and batches the session lookup.
- `ReportView` gains `lesson: ReportLesson`.
- **New in scheduling:** `scheduling.services.sessions_by_id(session_ids) -> dict[int,
  SessionInfo]`. It runs one query and returns no row for an unknown id. The caller
  authorizes, like `get_session`. No batched read of this kind exists today
  (`get_session` takes one id).

There is no new `error_code`. The client branches on the HTTP status (ADR-0058).

## Frontend

**Routes.** These follow the curriculum layout pattern:
- `/_authed/assessments` (`assessments.tsx`) becomes a layout. Its loader is
  `loadNamespace("assessment")`, its component is `Outlet`, and it validates the `student`
  search param (a positive integer, otherwise dropped).
- `assessments.index.tsx` renders `AssessmentsPage`.
- New `assessments.reports.$sessionId.tsx` renders `ReportDetailPage`.

**Roles.** The reports list shows for the `student` and `parent` profiles. The teacher-only
placeholder is unchanged.

**Nav.** In `nav.ts`, the `/assessments` item's `requiresAny` becomes `["student",
"teacher", "parent"]`, and the item's stale scaffold note is updated. ana-foundation also
edits this file. This unit's change is one line, and the unit merges after ana-foundation.

**Components** (in `src/features/assessment/`, all lazy, none exported through the `@/ui`
barrel):
- `api.ts`: `listReports(student, before)` and `getReport(sessionId)` over `src/lib/api.ts`.
  The base comes from `VITE_API_URL` and the paths are relative.
- `queries.ts`: `useStudentReports` (`useInfiniteQuery`) and `useReport`.
- `ReportsSection`: it builds the choices from `me.children` and the viewer, in the same way
  as `LessonsSection`. It renders the picker, the list, the empty states, `Skeleton` while
  loading, an `Alert` with a retry, and "Show more".
- `ReportsForPicker`: a small `Select`. curriculum's `LessonsForPicker` uses curriculum's
  catalogue and the word "lesson", so it is not reused.
- `ReportRow`: a `Link` with a target of at least 44px.
- `ReportDetail`: a `<dl>` of the fields that are present. User-written text gets
  `dir="auto"` and `whitespace-pre-wrap break-words`, so Arabic or English text renders the
  right way round inside either UI direction and a long word cannot widen the page at 320px.
- Dates use `Intl.DateTimeFormat(i18n.language, {dateStyle: "medium"})`, as
  `SessionCard` does. Numbers in the passage are formatted with `Intl.NumberFormat`.

**Copy.** There is a new `assessment` feature catalogue in EN and AR, registered in
`FEATURE_CATALOGUES`. Focus labels live under `focus.<slug>` there. asm-teacher-report-ui
needs the same labels, and whichever unit lands second merges the catalogue by script. The
Arabic wording, the religious terms included (surah, ayah, tajweed, tafsir, memorization,
revision), goes to `hg-arabic-review`.

**Budget.** The initial JS may grow by at most 1,000 bytes. Only the nav line, the route
definitions, the search validator and the catalogue loader are in the entry chunk. The
before and after sizes from `check-bundle-budget.mjs` are reported at hand-back.

**Styling.** Styles use tokens only. Logical properties are used throughout (RTL). The
target is WCAG 2.2 AA.

## Module boundaries

`assessment` owns the endpoint, the services and the dashboard feature. It calls
`scheduling.services` (`sessions_by_id`, plus the existing `get_session`,
`active_assignments` and `close_out_window`) and `identity.services.is_parent_of`. These are
the edges ADR-0051 already opened, so no import-linter contract changes. `scheduling` gains
one read function and nothing else. The unit adds no events and no notices.

## Out of scope

- A teacher-facing per-student report list. The endpoint already answers teachers by the
  audience rule, but no screen uses it yet.
- Reports due, the report form, and the teacher section of `/assessments`:
  asm-teacher-report-ui.
- Ratings: asm-ratings.
- New-report notices and their deep link: asm-report-notices. The detail URL is the target
  it can use.
- Home panels: ana-report-panels.
- Removing the per-row `get_session` that `reports_for_student`'s teacher branch makes.
  It is bounded and predates this unit, and it goes to `ISSUES.md` if measured.

## Test plan

**Backend:**
- `sessions_by_id` maps each id to its `SessionInfo` in one query. Unknown ids are absent.
  Empty input returns `{}` with no query.
- The `reports/` endpoint:
  - shape;
  - newest first;
  - keyset paging across two pages with no repeat;
  - `next_before` null on a short page;
  - the student, a parent and staff read every report;
  - a current same-subject teacher reads only reports from the last 90 days;
  - a stranger, the unrelated parent and a former teacher get an empty page;
  - 400 for a missing, non-integer or zero `student` or `before`;
  - the service's `limit` refusal;
  - a constant query count for a parent across 1 and 5 rows;
  - `subject_name` and refusal messages in Arabic under `Accept-Language: ar`.
- Report GET: the `lesson` object is present for every reader. The existing exact-shape
  test is updated.
- The gates stay green: import-linter, the API-versioning test, catalog completeness and
  mypy.

**Dashboard (vitest):**
- The nav shows Assessments to a parent.
- The route's search validation.
- The picker shows only with two or more choices.
- The choice follows `?student=`, and an unknown id falls back to the first choice.
- Each state: loading, empty, no child, error with retry, and "Show more".
- The detail shows only the fields present.
- 403 and 404 render the same state.
- `dir="auto"` is on user text.
- jsdom axe on the list and the detail.

**e2e (`e2e/report-views.spec.ts`, on the asm-e2e-fixtures rows):**
1. `asmStudent` opens Assessments from the nav, finds the `heldReported` row by the fixture
   text, opens it, reloads, and still sees covered, homework and next plan.
2. `asmParent` sees the Assessments link and does the same for the child, after a reload.
3. `asmOtherParent` gets the no-child state. Opening the `heldReported` detail URL, taken
   from a second context signed in as `asmStudent`, shows "This report isn't available" and
   none of the fixture text.
4. The profile-less `staff` account has no Assessments link.
5. The `asmParent` detail in Arabic at 320px passes axe in both themes with no sideways
   scroll.

Each flow asserts on its own row, never on a list length. `/assessments` as `asmParent` is
added to `e2e/routes/assessment.ts`, so the Arabic and reflow sweeps cover the list. The
detail route goes in `NOT_SWEPT` (it needs a session id), with flow 5 named as its cover.
The time budget is about 25 s.

## Open questions

None for the build. The decisions above are answered. Approval fell to the owner under
`dec-spec-approval`, because this unit puts a child's reports in front of parents
(children's data) and is new user-facing behaviour.

**Approved 2026-11-22 by the owner**, as written (commit 1fd7d92): the
`GET /api/v1/assessment/reports/` endpoint on the unchanged `reports_for_student` audience rule
(`asm-d-report-audience` option 2, 90 days), an empty page (never a 403 or 404) for a viewer with
no access, `scheduling.sessions_by_id`, the `lesson` object on the report GET, `/assessments` as a
lazy layout route with the `assessment` namespace, `/assessments/reports/$sessionId`, the parent
child-picker, the Assessments nav item for parents, five e2e flows in `report-views.spec.ts`, and
`/assessments` joining the Arabic and reflow sweeps. Merge order: the nav change merges after
ana-foundation if both touch `nav.ts`. The initial-JS budget for this unit is 1,000 bytes.

## Build notes (2026-11-22)

Where the build departs from, or measured something the spec left open:

- **Test home.** The `sessions_by_id` tests are in `scheduling/tests/test_read_api.py`, next to
  the other `get_session` tests, not `test_services.py` (which holds availability).
- **Query errors.** A bad `student`, `before` or `limit` is a 400 whose body is keyed by the
  field (`{"student": ["..."]}`, `error_code: "validation_error"`), which is how every
  `ValidationError(field=...)` answers in this API. A non-numeric `limit` gets the service's
  own sentence about the page size. Two new server strings (for `student` and `before`) have
  Arabic entries.
- **Numbers.** The passage's numbers go through `Intl.NumberFormat(<ui language>)`. On current
  ICU/CLDR the plain `ar` locale writes Western digits (1 to 7), the same as the dates beside it;
  Arabic-Indic digits would need `ar-u-nu-arab` for the whole page. A decision for
  `hg-arabic-review`, not made here.
- **Bundle.** Measured against `origin/main` at 756146c, on the same host with the same build:
  initial JS 579,807 bytes before, 582,492 after, **+2,685** (24 files against 21). That is
  over the 1,000-byte cap this unit was given. About 1,460 of it is the two route stubs
  (`assessments.index`, `assessments.reports.$sessionId`; every existing route stub costs
  600 to 840 for the same reason: its list of preloaded chunks), 714 is the entry chunk
  (three route definitions, the search validator), 117 is the catalogue loader, and about 230
  is the existing shared chunk splitting once `useInfiniteQuery` joins it. A leaf route plus a
  trailing-underscore sibling (no layout, no index) measured +2,662, and `useQuery` in place of
  `useInfiniteQuery` +2,431: no structure that keeps two routes reaches 1,000. On top of
  `feat/rch-dashboard-code-splitting` (merged in a scratch tree) the same change goes from
  550,953 to 553,638, 26,362 bytes under the 580,000 budget. The budget itself is untouched.
- **Review (2026-11-22).** A failed "Show more" keeps the rows already loaded and retries only
  that page, with its own alert; before, it replaced the list with the first-load alert and its retry
  refetched every loaded page. The detail header's teacher name is isolated (U+2068…U+2069), as the
  row's is by `dir="auto"`. The constant-query test now runs for the student, a parent and staff and
  asserts the rows arrive. Each regression test was mutation-checked (9 backend, 16 dashboard
  mutations, all red); `sessions_by_id`'s test only went red once it had a session it was not asked for.
