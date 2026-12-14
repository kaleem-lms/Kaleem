# Analytics

**Status:** foundation shipped by `ana-foundation` (2026-11-22), the staff overview added by
`adm-overview`, the parent's family overview by `ana-parent-dashboard` (2026-12-14). The module
holds a boundary, a write guard, two public reads (`get_admin_overview`,
`get_family_overview`) and two routes. It has no model, no migration, no cache and no event
subscriber; the student and teacher dashboards add the next services.

Specs: `docs/superpowers/specs/2026-11-22-ana-foundation-design.md`,
`docs/superpowers/specs/2026-11-22-adm-overview-design.md`,
`docs/superpowers/specs/2026-12-14-ana-parent-dashboard-design.md`. Decision: ADR-0070.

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

`__all__ = ["get_admin_overview", "get_family_overview"]`. **Every name added must be a `@read_only` function**:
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
- **The Family panel is mounted:** the `parent` entry's `Panel` is `FamilyChildren`
  (`features/home/FamilyChildren.tsx`). One card per child (`features/analytics/family/ChildCard.tsx`,
  an `h3`): the child's name, "Next session" (date and time in the viewer's locale, subject and
  teacher, or "No session booked"), "Sessions left" (the count; "No sessions left. Resets {date}" at
  zero; "No plan covers {name}" with a link to `/billing` on a 404; "Couldn't load sessions left"
  on any other failure, which spoils only that line), and a "See schedule" link to `/schedule`.
  A parent with no children sees "No children linked yet" and an "Add a child" link to
  `/family`. A failed overview read shows an alert with Retry and leaves the rest of Home alone.
  **No Join control:** a parent is not a party to the call. The copy is the lazy `familyHome`
  namespace (the wording is "session", never "lesson": dec-cur-terminology, enforced by
  `src/locales/terminology.test.ts`), which the Home loader fetches for a parent only. The Arabic copy awaits
  `hg-arabic-review`.
- Headings: the page `h1`, each section an `h2` (`aria-labelledby`), lead cards and tiles `h3`
  (`BentoTile` takes `as`; its default stays `h2`, so `/design-preview` is unchanged).
- `/insights` no longer exists. Its route, page, nav item and locale keys are gone, and a
  stale bookmark gets the router's default not-found page, as any unknown URL does.

## Tests

`analytics/tests/`: `test_family_overview.py` (order, cross-family, co-parents, a teacher who is
also a parent, which lessons count as next, the constant query count, a due credit writes
nothing), `test_family_overview_api.py` (the exact keys, ISO UTC times, no `@` in the body, 403
for a student, a teacher and a signed-out caller, 405 for a write),
`test_admin_overview.py` (each count at its boundary, the query counts),
`test_staff_overview_api.py` (the five keys, 403 for a teacher, a parent and a signed-out visitor,
no `StaffRead` row), `test_readonly.py` (the guard: passes a `SELECT` and a savepoint; refuses
`INSERT`, `UPDATE`, `DELETE`, DDL, every row lock and a second statement; removed on exit
whether the body returns or raises), `test_services_contract.py`, `test_boundaries.py` (a
hand-built graph pins what the checker reports and allows; the real graph must be clean).
