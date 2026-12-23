# Analytics

**Status:** foundation shipped by `ana-foundation` (2026-11-22), the staff overview added by
`adm-overview`, the student's Home read by `ana-student-dashboard`, the teacher dashboard by
`ana-teacher-dashboard` and the parent's family overview by `ana-parent-dashboard` (2026-12-14),
and the three report panels by `ana-report-panels` (2026-12-15).
The module holds a boundary, a write guard, four public reads (`get_admin_overview`,
`get_student_dashboard`, `get_teacher_dashboard`, `get_family_overview`) and four routes. It
has no model, no migration, no cache and no event subscriber.

Specs: `docs/superpowers/specs/2026-11-22-ana-foundation-design.md`,
`docs/superpowers/specs/2026-11-22-adm-overview-design.md`,
`docs/superpowers/specs/2026-12-14-ana-student-dashboard-design.md`,
`docs/superpowers/specs/2026-12-14-ana-teacher-dashboard-design.md`,
`docs/superpowers/specs/2026-12-14-ana-parent-dashboard-design.md`,
`docs/superpowers/specs/2026-12-15-ana-report-panels-design.md`. Decision: ADR-0070.

## What it is for

The roadmap's `analytics` module (section 2.1) reads `identity`, `scheduling`, `assessment`,
`billing` and `engagement` and turns them into the numbers each role's dashboard shows.
Boundary rule 3: it **only reads**, and never writes to another module.

## The boundary: three controls

| # | Control | What it stops | Where |
| --- | --- | --- | --- |
| 1 | Sibling contract: "analytics imports no business modules except identity, scheduling, assessment, billing and engagement" | A direct import of `curriculum`, `content`, `messaging` or `notifications`. `allow_indirect_imports = true`, so the legitimate chains through the five open modules are legal | `backend/pyproject.toml` |
| 2 | Services-only test (`analytics/tests/test_boundaries.py`) | Any import from non-test analytics code to `kaleem.<module>.<anything but services>`, the bare package included. `kaleem.platform` and analytics itself are open | grimp, on the graph `lint-imports` builds |
| 3 | Write guard (`analytics/readonly.py`) | A write made anywhere beneath an analytics call, including by another module's service that analytics called | runtime |

The identity-models mirror contract stays. Both contracts carry an `ignore_imports` line for
`kaleem.analytics.tests.*` (identity's and curriculum's models), as other modules' contracts do:
the overview's tests build users, profiles and a lesson as fixtures. Non-test code is still bound
to `<module>.services` by the services-only test. No module may import analytics, and each module's
own contract already forbids it.

**Import form.** grimp records `from kaleem.scheduling import services` as an import of
`kaleem.scheduling.services`, so both that and `from kaleem.scheduling.services import x` pass.
`import kaleem.scheduling` is the bare package and fails.

## The write guard

`refuse_writes(using="default")` is a context manager that installs a
`connection.execute_wrapper`. A statement passes only if all of these hold:

- it starts with `SELECT`, `SAVEPOINT`, `RELEASE SAVEPOINT` or `ROLLBACK TO SAVEPOINT`
  (so nested `transaction.atomic()` works);
- it takes no row lock: no `FOR UPDATE`, `FOR NO KEY UPDATE`, `FOR SHARE`, `FOR KEY SHARE`;
- it is one statement (no `;` outside a quoted literal).

Anything else raises `AnalyticsWriteRefused(RuntimeError)` with
`error_code = "analytics_write_refused"`. It is a programming error: it surfaces as a logged
500, is never mapped to a 4xx, and carries no user-facing text, so it has no gettext entry. The
message does not echo the statement, which may hold personal data.

`@read_only` wraps a function in `refuse_writes()` and marks it
(`__analytics_read_only__`). A refused ORM write is an exception inside Django's own
`atomic()`, which marks the surrounding transaction for rollback: right for a request, and the
reason the tests assert each refusal inside a savepoint of its own.

Not a SQL parser. A read that needs a construct the matcher refuses (a `WITH` query) gets that
token added with a test, never a bypass.

## The public API: `kaleem.analytics.services`

`__all__ = ["get_admin_overview", "get_student_dashboard", "get_teacher_dashboard", "get_family_overview"]`. **Every name added must be a `@read_only` function**:
`tests/test_services_contract.py` fails on one that is not. A new dashboard unit adds a
service, decorates it, lists it in `__all__`, and mounts a section (below).

## The staff overview (`adm-overview`)

`get_admin_overview(*, now=None) -> AdminOverview` returns a frozen dataclass of seven counts,
each one global and measured at `now` (default: the present). It reads `scheduling`,
`assessment` and `billing` through `services` only, the edges ADR-0070 opened.

| Field | Counts | Source |
| --- | --- | --- |
| `open_match_requests` | `MatchRequest` rows with status `open` | `scheduling.staff_queue_counts` |
| `open_absence_reports` | `TeacherAbsenceReport` rows with status `open` | `scheduling.staff_queue_counts` |
| `unclosed_lessons` | lessons still `scheduled` whose window has ended (`starts_at + 7d <= now`) | `scheduling.staff_queue_counts` |
| `unreported_lessons` | lessons `held`, window still open, with no `SessionReport` | `scheduling.held_session_ids_in_window` minus `assessment.reported_session_ids` |
| `open_billing_incidents` | `BillingIncident` rows with `resolved_at` null | `billing.count_open_incidents` |
| `open_resource_reports` | `ResourceReport` rows with status `open` | `platform.staff_queues` (registered by `content`) |
| `open_message_reports` | `MessageReport` rows with status `open` | `platform.staff_queues` (registered by `messaging`) |

- **Unreported is the teacher's open work, counted across all teachers.** A held lesson whose
  window has ended can no longer get a report, and counting those would take a lifetime join
  across two modules. The query count is 8 with at least one held lesson and 7 with none (Django
  sends no query for an empty `__in`); tests pin both.
- **The open-request count can run behind `/staff/matching`.** That page reconciles requests
  (a write) before it lists them; analytics may not write, so it counts what the last
  reconcile opened. It catches up on the next load of Home.
- **Route:** `GET /api/v1/analytics/staff/overview/`, `IsStaff`, mounted on
  `config.api_router`. A non-staff or signed-out caller gets 403 with the platform
  `error_code`. The serializer lists the seven fields by hand, so a field added to the service
  reaches the wire only on purpose.
- **No `StaffRead` row is written.** ADR-0069 section 2: a read that returns nobody's data has
  no subject, and `record` refuses an empty subject list. The pages the tiles link to keep
  their own audit.
- **The two report counts** (`cur-content-moderation`) come through `kaleem.platform.staff_queues`
  (see `platform.md`), so no import edge to `content` or `messaging` was opened.
- **Personal data:** none. The response is seven integers; nothing is stored.

## The student dashboard (`ana-student-dashboard`)

`get_student_dashboard(user, *, now=None) -> StudentDashboard` returns the viewer's own next
sessions as a student (ids, at most 3, soonest first, a session in progress included) and their
attendance over the last 12 weeks. The window maths and the counting are in the private
`analytics/student.py`, pure and database-free; `services.py` gains the wrapper and one
`__all__` entry.

**The window.** 84 local calendar days, today included. `window_start` is 00:00 on the user's
own date 83 days before their local today (`User.timezone`, UTC with a warning when the stored
name is unusable), built through `zoneinfo`, never by subtracting hours. A DST change inside the
window therefore moves the UTC instant and nothing else, and a midnight that does not exist
(Santiago) resolves to that date's first instant. Counted: a session that ended in
`[window_start, now)`.

| Session | Counts as |
| --- | --- |
| `outcome = held` | attended |
| `outcome = student_absent` | missed |
| `outcome = teacher_absent` | nothing (never the student's absence) |
| `status = cancelled` | nothing |
| ended, `outcome` null | not yet recorded (never inferred from null: a close-out by the previous release has none) |

"Attended X of Y" is `Y = attended + missed`; no percentage, so no rounding rule.

- **Reads:** `scheduling.next_sessions(role="student", limit=3)` and
  `scheduling.session_history(role="student", before=..., limit=100)`, paged by its keyset
  cursor until a page's oldest row ended before the window or the rows run out. The query count
  is `1 + pages`, the same for 2 and 30 sessions. `role="student"` is what keeps sessions the
  user teaches, and their children's, out.
- **Route:** `GET /api/v1/analytics/student/dashboard/`, authenticated and holding a student
  profile (`identity.get_student_profile`), else 403 `permission_denied` (signed out:
  `not_authenticated`); `POST` is 405. The body is `{ next_lesson_ids: [int], attendance:
  { attended, missed, unrecorded, window_weeks } }`, from a serializer.
- **Why ids and not sessions.** Join and cancel are decided in scheduling's API layer
  (`can_join_at`, `may_join`, `may_cancel`, `cancellation_refunds`), which analytics may not
  import. The panel renders the real `SessionCard` from the `GET scheduling/sessions/` list it
  shares with `/schedule`, and this route says which of those rows are the viewer's own next
  ones. An id absent from the list is skipped.
- **Personal data (ADR-0023):** derived attendance counts of one student, who may be a minor,
  and the ids of their next three sessions. Not stored; computed per request and held in the
  browser's React Query memory only. Seen by that student about themself and nobody else: the
  route answers only for the signed-in user. Parents, teachers and staff get no new view, and
  per-session chips stay "Completed" for students and parents (owner decision, 2026-12-14).
- **Copy:** the user-facing noun is *session* (`dec-cur-terminology`; the spec said "lesson").
  The Arabic is owed to `hg-arabic-review`, deferred to the final pass.
- **e2e fixture:** `seed_e2e_learning` (scheduling) gives `e2e.learning.student@kaleem.test`
  twelve sessions directly (no subscription, interest or availability, so the global matching
  sync never opens a request for it); `e2e.learning.empty@kaleem.test` has none.

## The teacher dashboard (`ana-teacher-dashboard`)

`get_teacher_dashboard(user, *, zone, now=None) -> TeacherDashboard` is a teacher's own
teaching in the viewer's zone: `to_close` (a count), `days` (seven `TeachingDay(date, lessons)`,
today first) and `today` (`AgendaLesson(session, may_complete)` rows). Frozen dataclasses. A
naive `now` is refused (`ValidationError` on `now`).

- **Reads:** one `scheduling.sessions_between(user, start(today), start(today + 7), role="teacher")`
  (7 days, inside its 31-day cap), bucketed in Python; one `scheduling.sessions_to_close` (its
  length is `to_close`); `scheduling.may_close` per today row, so `may_complete` is the same
  rule the close-out endpoint enforces. A constant number of queries however many lessons.
  `role="teacher"` keeps a teacher-who-is-a-parent's child's lessons out.
- **Local days.** The caller turns local days into instants (scheduling's contract). Day `d`
  spans `[start(d), start(d + 1))` with `start(d) = datetime.combine(d, 00:00, ZoneInfo(zone))`
  in UTC. A day's end is the next date's start, **never** `start + 24h`: days are 23 or 25 hours
  across a clock change, and where midnight is skipped (Santiago, Cairo) zoneinfo resolves it to
  the transition instant, the first instant of that date. Backend tests pin London 2026-03-29
  and 2026-10-25, Santiago 2026-09-06 and Cairo 2026-04-24, each with lessons on both sides of a
  boundary.
- **Counting.** A lesson counts on every local day it overlaps (one running across midnight is on
  both). Cancelled is not counted; completed is. `today` lists every status, oldest first,
  including a lesson that began yesterday and is still running.
- **Route:** `GET /api/v1/analytics/teacher/dashboard/?timezone=<IANA zone>`, any signed-in user
  with a teacher profile (`identity.get_teacher_profile`). 403 `permission_denied` without one
  (profile first, so a non-teacher learns nothing about the zone), 403 `not_authenticated` signed
  out, 400 `validation_error` on field `timezone` when it is missing or not an IANA name
  (`identity.validate_timezone`), 405 on any other method. The serializer lists the fields by
  hand: a `today` row carries id, start, duration, status, outcome, subject, student name and
  `may_complete`, no teacher name and no person id.
- **First Arabic catalogue.** The 403 string makes analytics a gettext app
  (`analytics/locale/ar/LC_MESSAGES/django.po`, checked by `tests/test_translation_catalogs.py`).
  A draft until `hg-arabic-review`.
- **Dashboard (`features/analytics/teacher/`):** `TeacherDashboardPanel` is the Teaching section's
  `Panel` on Home (it replaced `TeacherToClose`; `ToCloseList` stays on `/schedule`). It shows
  the to-close count (a link to `/schedule` when above zero), `WeekStrip` (a named `<ol>`, today
  `aria-current="date"`, each item reading in full to a screen reader, dates formatted with
  `timeZone: "UTC"` so no zone shifts a day) and `TodayAgenda` (booking's `CloseOutControl`, gated
  only on `may_complete`, plus outcome chips; its polite status lives outside the rows). The query
  key sits under booking's `["sessions"]` prefix on purpose, so every session mutation refreshes
  it; the panel also refetches at the viewer's next local midnight. Copy is the lazy
  `teacherDashboard` catalogue, fetched by the Home loader for a teacher only.
- **Personal data (ADR-0023):** the teacher's own lessons (times, subject, the student's name,
  status, outcome, students may be minors), computed per request, stored nowhere, seen only by
  the lesson's teacher, who already reads the same rows through `GET sessions/`.

## The family overview (`ana-parent-dashboard`)

`get_family_overview(user, *, now=None) -> list[ChildOverview]` returns the user's children in
the order the Family page lists them, each with the child's **user** id, name and next lesson
(`NextLesson`: session id, start, end, subject slug and name, teacher name; or `None`). The
dataclasses are frozen. A lesson counts as next while it is `scheduled` and has not ended, so a
running one is next; a cancelled or finished one never is.

- **Reads:** `identity.get_children` and `get_users` (ids and names, two queries) and
  `scheduling.next_session_per_child` (one session query; its role rule reads the children once
  more). Four queries however many children there are: a test pins the count at one child and at
  three. Both edges already existed (ADR-0070); there is no new import-linter edge.
- **Scope:** the caller's own children only, by `get_children(user.id)` and the scheduling role
  rule `parent`. A teacher who is also a parent gets only their children's lessons, never their
  own teaching. Two families sharing a teacher cannot see each other: tested through the service
  and the endpoint.
- **Route:** `GET /api/v1/analytics/family/`, `IsAuthenticated` plus `IsParent` (a parent
  profile). No parameter, so there is no id to forge. A student-only, a teacher-only or a
  signed-out caller gets 403 with the platform `error_code`; a parent with no children gets
  `{"children": []}`. The serializers list every field by hand and the response carries no email,
  no lesson status and no join or cancel affordance.
- **Lessons left is deliberately NOT in this read.** `scheduling.get_quota` reaches
  `billing.get_session_allowance`, which applies a due `SessionCredit` to the current cycle with
  an insert (`_credits_for_cycle`): a read that can write, once per credit. Every analytics read
  runs under `read_only`, so calling `get_quota` here would raise `AnalyticsWriteRefused` for
  exactly the child just credited for a teacher no-show. Making that billing read side-effect
  free would change billing semantics, which is outside the unit (an `ISSUES.md` note records
  it). The dashboard instead reads each child's quota from the existing
  `GET scheduling/quota/?student=<id>` through `useQuota(childId)`, which keys the cache with
  `quotaKeyFor(childId)`, so Home and `/schedule` share one value and cannot disagree.
  `test_due_session_credit_does_not_trip_write_guard` is the guard against a later `get_quota`
  call in analytics.
- **Personal data (ADR-0023):** each linked child's name, and that child's next lesson's time,
  subject and teacher name, so a parent sees at a glance when each child's next lesson is
  (BR-06). Computed per request and not stored; held only in the viewer's React Query cache for
  the session. Seen only by a parent linked to the child (`ParentStudent`); each co-parent sees
  their own children. The same facts are already shown to the same parent on `/schedule`, so
  nothing new is disclosed, and the read needs no export or erasure hook because it stores
  nothing.

## The report panels (`ana-report-panels`)

Three existing reads each gain one field, all from `assessment.services`, with no model, no
migration, no new route and no import-linter change (ADR-0051 and ADR-0070 already allow both
edges). Closes "the student and the parent see the report".

| Read | New field | Source |
| --- | --- | --- |
| `get_student_dashboard` | `StudentDashboard.last_report: ReportEntry \| None` | `assessment.latest_reports(user, [user.id])` |
| `get_family_overview` | `ChildOverview.last_report: ReportEntry \| None` | one `assessment.latest_reports(user, [child ids])` for all children |
| `get_teacher_dashboard` | `TeacherDashboard.reports_due: tuple[ReportDue, ...]` | `assessment.reports_due(user, now=now)` |

- **The audience is assessment's.** `latest_reports` returns the newest report (highest id, the
  order `/assessments` lists) of each student the viewer may read in full: themself, their own
  child, or any student for staff. Ids outside that are dropped, never an error. The
  current-teacher branch of `asm-d-report-audience` is deliberately not served. A report about a
  lesson the viewer *taught* never reaches their `last_report`, because a report belongs to its
  lesson's student.
- **Queries.** `latest_reports` is constant: the children read (skipped when only the viewer's
  own id is asked for), one `DISTINCT ON (student_id)` report read and one
  `scheduling.sessions_by_id`; none at all for an empty id list. The family read is therefore 4
  (children, names, and two for the next lessons) plus 3, and a test pins 7 at one
  child and at three. `reports_due` is two queries, so the teacher read grows by two.
- **Wire.** `GET student/dashboard/` gains `last_report`, the `GET assessment/reports/` row
  (`session_id`, `lesson{...}`, `report{id, content, created_at, updated_at}`) with `content` cut
  to `schema_version`, `covered` and `focus` (no homework, plan or passage); `GET family/` gains,
  per child, `last_report: {session_id, starts_at, subject_name} | null` (a date and a subject,
  no text, no teacher); `GET teacher/dashboard/` gains `reports_due`, one row per held lesson in
  its 7-day window with no report, oldest first. Each `subject_name` is translated by a local
  `SubjectNameField` (`pgettext("subject name", ...)`, as assessment's serializers do). Required
  keys, additive: the previous dashboard bundle's schemas strip them.
- **Dashboard.** `StudentDashboardPanel` renders the assessment feature's own `ReportRow` in a
  one-item list under a "Last session report" `h3` after Attendance (the Home loader also loads
  the `assessment` catalogue for a student); `ChildCard` gains a "Last report" line with the
  date, the subject and a "Read the report <child>" link to
  `/assessments/reports/<id>?student=<childId>`; `features/analytics/teacher/ReportsDue.tsx` is a
  "Needs a report: N" `h3` and an ordered list of up to five rows, then "and N more sessions",
  after To close. The rows carry no action: `asm-teacher-report-ui` adds the write link and
  invalidates the dashboard key after a save, so a filed report leaves the list (until then it
  leaves on the next read).
- **Personal data (ADR-0023):** nothing is stored. A student's newest report (lesson date,
  subject, teacher, duration, `covered`, `focus`), a parent's view of each child's newest report's
  date and subject, and a teacher's own held, unreported lessons (date, subject, student name,
  deadline). Students may be minors. Seen by exactly the people who can already read the same
  reports at `/assessments` and `GET reports-due/`; held in React Query's memory only.
- **Copy:** `learning`, `familyHome` and `teacherDashboard`, English and Arabic with the six Arabic
  plural forms where a count is spoken. The Arabic is a draft until `hg-arabic-review`.
- **e2e:** `dashboard/e2e/report-panels.spec.ts` (three serial flows on the asm-e2e-fixtures
  accounts; `heldUnreported` is its to write).

## Personal data

Stores nothing: no model, no cache, no table, so no export or erase hook (ADR-0048) and no new
aggregate about anyone, minors included. The first unit that adds an analytics model must
register the hooks; the DSAR guard from `plat-dsar-registry` fails the build if it does not.

## Home: the section registry later units mount into

Home (`dashboard/src/routes/_authed/-pages/Home.tsx`) renders `HOME_SECTIONS` from
`dashboard/src/features/home/sections.ts`, in order: **Teaching** (teacher), **Family**
(parent), **Learning** (student), then **Shortcuts** (the destinations open to everyone). Each
entry is `{ id, titleKey, shows(me), profile?, lead?, Panel? }`.

- A profile section shows its `lead` card (Availability for a teacher, Family for a parent or
  student) and the nav items whose `requires` or `requiresAny` names its profile, minus any
  destination an earlier section already showed. A destination appears once, in the first
  section that claims it. A section with nothing to show is left out.
- **The student panel is mounted:** the `student` entry's `Panel` is `StudentDashboardPanel`
  (`features/analytics/student/`): three `h3` blocks, Next sessions (the real `SessionCard`s),
  Attendance and Last session report, with one alert and one "Try again" that refetches both reads, skeletons with
  `aria-busy`, and two empty states. Its copy is the lazy `learning` namespace; the Home loader
  fetches `learning`, `booking`, `reschedule` and `assessment` (the cards' and the report row's
  copy) for a student only. The
  last-report block shipped with `ana-report-panels` (a third `h3`). The fourth, "Your
  progress", is engagement's (`eng-dashboard-ui`, `ProgressCard`): it has its own query, alert
  and skeleton, so the panel's "Try again" does not refetch it, and its `achievements`
  catalogue is fetched by the Home loader for students and parents.
- **Mounting a dashboard:** set that profile's `Panel` (`ComponentType<{ me: Me }>`). It
  renders first, full width, inside its section.
- **The staff overview is mounted:** the last entry is `{ id: "staff", titleKey:
  "home.sections.staff", shows: (me) => me.is_staff === true, Panel: StaffOverviewPanel }`.
  It is appended last, so it claims no Shortcuts tile. Only a literal `true` shows it, so a
  bundle talking to an older API fails closed. Its copy is the lazy `staffOverview` namespace,
  which the Home route's loader fetches for staff only. Five of its seven tiles link:
  Waiting students to `/staff/matching`, Teacher no-show reports to `/staff/absence-reports`,
  Sessions waiting for a report to `/staff/assessment`, and the two report counts to
  `/staff/resource-reports` and `/staff/reports`. Billing incidents live in Django admin and
  unclosed sessions have no staff page, so those two tiles are not links.
- **The teacher dashboard is mounted:** the Teaching entry's `Panel` is `TeacherDashboardPanel`
  (above); the Home loader fetches its `teacherDashboard` copy only when `me.profiles` includes
  `teacher`.
- **The Family panel is mounted:** the `parent` entry's `Panel` is `FamilyChildren`
  (`features/home/FamilyChildren.tsx`). One card per child (`features/analytics/family/ChildCard.tsx`,
  an `h3`): the child's name, "Next session" (date and time in the viewer's locale, subject and
  teacher, or "No session booked"), "Sessions left" (the count; "No sessions left. Resets {date}" at
  zero; "No plan covers {name}" with a link to `/billing` on a 404; "Couldn't load sessions left"
  on any other failure, which spoils only that line), and a "See schedule" link to `/schedule`.
  A parent with no children sees "No children linked yet" and an "Add a child" link to
  `/family`. A failed overview read shows an alert with Retry and leaves the rest of Home alone.
  Each card also has a "Progress" line read from engagement, one request per child (level and
  weekly streak, a link to that child's `/achievements`); it fails on its own line. See
  `engagement.md`.
  **No Join control:** a parent is not a party to the call. The copy is the lazy `familyHome`
  namespace (the wording is "session", never "lesson": dec-cur-terminology, enforced by
  `src/locales/terminology.test.ts`), which the Home loader fetches for a parent only. The Arabic copy awaits
  `hg-arabic-review`.
- Headings: the page `h1`, each section an `h2` (`aria-labelledby`), lead cards and tiles `h3`
  (`BentoTile` takes `as`; its default stays `h2`, so `/design-preview` is unchanged).
- `/insights` no longer exists. Its route, page, nav item and locale keys are gone, and a
  stale bookmark gets the router's default not-found page, as any unknown URL does.

## Tests

`analytics/tests/`: `test_admin_overview.py` (each count at its boundary, the query counts),
`test_student_attendance.py` (the counting table, the window edges, the DST cases against a
"use now's offset" implementation, the zone fallback), `test_student_dashboard.py` (role
exclusion, paging past 100, constant query count, the write guard), `test_student_dashboard_api.py`,
`test_teacher_dashboard.py` (the zone, bucketing, clock changes, today, the query count),
`test_teacher_dashboard_api.py` (the body, the 403s and 400s, 405),
`test_family_overview.py` (order, cross-family, co-parents, a teacher who is
also a parent, which lessons count as next, the constant query count, a due credit writes
nothing), `test_family_overview_api.py` (the exact keys, ISO UTC times, no `@` in the body, 403
for a student, a teacher and a signed-out caller, 405 for a write),
`test_staff_overview_api.py` (the seven keys, 403 for a teacher, a parent and a signed-out visitor,
no `StaffRead` row), `test_readonly.py` (the guard: passes a `SELECT` and a savepoint; refuses
`INSERT`, `UPDATE`, `DELETE`, DDL, every row lock and a second statement; removed on exit
whether the body returns or raises), `test_services_contract.py`, `test_boundaries.py` (a
hand-built graph pins what the checker reports and allows; the real graph must be clean).
