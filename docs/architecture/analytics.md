# Analytics

**Status:** foundation shipped by `ana-foundation` (2026-11-22), the staff overview added by
`adm-overview`, the teacher dashboard added by `ana-teacher-dashboard` (2026-12-14). The module
holds a boundary, a write guard, two public reads (`get_admin_overview`,
`get_teacher_dashboard`) and two routes. It has no model, no migration, no cache and no event
subscriber; the student and parent dashboards add the next services.

Specs: `docs/superpowers/specs/2026-11-22-ana-foundation-design.md`,
`docs/superpowers/specs/2026-11-22-adm-overview-design.md`,
`docs/superpowers/specs/2026-12-14-ana-teacher-dashboard-design.md`. Decision: ADR-0070.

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

`__all__ = ["get_admin_overview", "get_teacher_dashboard"]`. **Every name added must be a `@read_only` function**:
`tests/test_services_contract.py` fails on one that is not. A new dashboard unit adds a
service, decorates it, lists it in `__all__`, and mounts a section (below).

## The staff overview (`adm-overview`)

`get_admin_overview(*, now=None) -> AdminOverview` returns a frozen dataclass of five counts,
each one global and measured at `now` (default: the present). It reads `scheduling`,
`assessment` and `billing` through `services` only, the edges ADR-0070 opened.

| Field | Counts | Source |
| --- | --- | --- |
| `open_match_requests` | `MatchRequest` rows with status `open` | `scheduling.staff_queue_counts` |
| `open_absence_reports` | `TeacherAbsenceReport` rows with status `open` | `scheduling.staff_queue_counts` |
| `unclosed_lessons` | lessons still `scheduled` whose window has ended (`starts_at + 7d <= now`) | `scheduling.staff_queue_counts` |
| `unreported_lessons` | lessons `held`, window still open, with no `SessionReport` | `scheduling.held_session_ids_in_window` minus `assessment.reported_session_ids` |
| `open_billing_incidents` | `BillingIncident` rows with `resolved_at` null | `billing.count_open_incidents` |

- **Unreported is the teacher's open work, counted across all teachers.** A held lesson whose
  window has ended can no longer get a report, and counting those would take a lifetime join
  across two modules. The query count is 6 with at least one held lesson and 5 with none (Django
  sends no query for an empty `__in`); tests pin both.
- **The open-request count can run behind `/staff/matching`.** That page reconciles requests
  (a write) before it lists them; analytics may not write, so it counts what the last
  reconcile opened. It catches up on the next load of Home.
- **Route:** `GET /api/v1/analytics/staff/overview/`, `IsStaff`, mounted on
  `config.api_router`. A non-staff or signed-out caller gets 403 with the platform
  `error_code`. The serializer lists the five fields by hand, so a field added to the service
  reaches the wire only on purpose.
- **No `StaffRead` row is written.** ADR-0069 section 2: a read that returns nobody's data has
  no subject, and `record` refuses an empty subject list. The pages the tiles link to keep
  their own audit.
- **Personal data:** none. The response is five integers; nothing is stored.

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
- **Mounting a dashboard:** set that profile's `Panel` (`ComponentType<{ me: Me }>`). It
  renders first, full width, inside its section.
- **The staff overview is mounted:** the last entry is `{ id: "staff", titleKey:
  "home.sections.staff", shows: (me) => me.is_staff === true, Panel: StaffOverviewPanel }`.
  It is appended last, so it claims no Shortcuts tile. Only a literal `true` shows it, so a
  bundle talking to an older API fails closed. Its copy is the lazy `staffOverview` namespace,
  which the Home route's loader fetches for staff only. Two of its five tiles link:
  Waiting students to `/staff/matching`, Teacher no-show reports to `/staff/absence-reports`.
  Billing incidents live in Django admin and the two lesson counts have no staff page, so those
  tiles are not links.
- **The teacher dashboard is mounted:** the Teaching entry's `Panel` is `TeacherDashboardPanel`
  (above); the Home loader fetches its `teacherDashboard` copy only when `me.profiles` includes
  `teacher`.
- Headings: the page `h1`, each section an `h2` (`aria-labelledby`), lead cards and tiles `h3`
  (`BentoTile` takes `as`; its default stays `h2`, so `/design-preview` is unchanged).
- `/insights` no longer exists. Its route, page, nav item and locale keys are gone, and a
  stale bookmark gets the router's default not-found page, as any unknown URL does.

## Tests

`analytics/tests/`: `test_teacher_dashboard.py` (the zone, bucketing, clock changes, today, the
query count) and `test_teacher_dashboard_api.py` (the body, the 403s and 400s, 405),
`test_admin_overview.py` (each count at its boundary, the query counts),
`test_staff_overview_api.py` (the five keys, 403 for a teacher, a parent and a signed-out visitor,
no `StaffRead` row), `test_readonly.py` (the guard: passes a `SELECT` and a savepoint; refuses
`INSERT`, `UPDATE`, `DELETE`, DDL, every row lock and a second statement; removed on exit
whether the body returns or raises), `test_services_contract.py`, `test_boundaries.py` (a
hand-built graph pins what the checker reports and allows; the real graph must be clean).
