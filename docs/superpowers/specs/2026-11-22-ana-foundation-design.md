---
name: ana-foundation
phase: v1 (wave 2, ana stream)
modules: [analytics, identity (Home), shell]
status: approved
created: 2026-11-22
closed: null
---

## Goal

Get the analytics module and Home ready for the three role dashboards
(`ana-student-dashboard`, `ana-teacher-dashboard`, `ana-parent-dashboard`) and the staff
overview (`adm-overview`), so each of those units only adds a service and mounts a section.
Today `kaleem/analytics/` is an empty scaffold whose contract allows `identity` only (backend
`origin/main` 64447c5). Home is a flat bento of nav tiles (dashboard `origin/main` 756146c).
`/insights` is a teacher-only placeholder, and Home still badges Schedule and Messages as
"Coming soon" although both have shipped.

**Decision applied: `ana-dec-dashboard-placement`, recommended option** ("Home, one section
per profile; remove /insights"). **The owner answered it with the recommended option on
2026-11-22 and approved this spec as written** (6f47235), including the "Coming soon" badge
removal on Schedule and Messages, `BentoTile`'s `as` prop, `home.spec.ts` (3 flows) and the
student `/` joining the Arabic and reflow sweeps.

## User flow

1. A signed-in user opens `/`. Under the greeting there is one titled section for each
   profile they hold, in a fixed order: **Teaching** (teacher), **Family** (parent),
   **Learning** (student). A section holds that profile's lead card (today's spotlight:
   Availability for a teacher, Family for a parent or student) and that profile's tiles.
   A person with several profiles sees several sections, and each destination appears once,
   in the first section that claims it.
2. Destinations open to everyone (Schedule, Messages, Account) sit in a last section,
   **Shortcuts**. A user with no profile, such as a staff-only account, sees only this one.
3. Only Assessments still carries "Coming soon". Schedule and Messages lose the badge.
4. The nav no longer offers **Insights**. `/insights` no longer exists, so a stale bookmark
   gets the router's default not-found page, as any unknown URL does today.
5. Staff keep the nav entry `adm-staff-shell` shipped. Home shows them no staff section
   until `adm-overview` mounts one.

Nothing in this unit can fail at runtime from the user's side. Home reads only `/me`,
which `_authed` has already loaded.

## Data model delta

None. No model and no migration.

**Personal data (ADR-0023):** this unit stores nothing. Home shows the name and profiles
from `/me` that it already shows. Analytics gets no cache and no table, so it registers no
export or erase hook (ADR-0048). The DSAR guard from `plat-dsar-registry` makes the first
unit that adds an analytics model register them. No new aggregate about anyone, minors
included.

**Expand/contract:** nothing to stage. There is no schema or API change. A tab still on the
previous bundle keeps its old Home and its `/insights` route until it reloads.

## API delta

No HTTP change. The Python surface added in `kaleem/analytics/`:

- `readonly.py`
  - `refuse_writes()`: a context manager that installs a `connection.execute_wrapper`.
    It lets a statement through only when it starts with `SELECT`, `SAVEPOINT`,
    `RELEASE SAVEPOINT` or `ROLLBACK TO SAVEPOINT` and takes no row lock (`FOR UPDATE`,
    `FOR NO KEY UPDATE`, `FOR SHARE`, `FOR KEY SHARE`). Anything else raises
    `AnalyticsWriteRefused`.
  - `read_only`: a decorator that runs a function inside `refuse_writes()` and marks it.
  - `AnalyticsWriteRefused(RuntimeError)`, with `error_code = "analytics_write_refused"`.
    It is a programming error, so it surfaces as a logged 500 and is never mapped to a
    4xx. It carries no user-facing text, so it needs no gettext entry.
- `services.py` gains `__all__ = []`. Every name later added to it must be a `read_only`
  function, and a test enforces that.

The guard applies roadmap boundary rule 3 ("analytics may only read … it may not write to
other modules"). Import rules can block a model import. They cannot stop analytics calling a
service that writes, such as `scheduling.services.complete_session`. The guard can, because
the write would run inside an analytics call.

## Frontend

- **Routes:** `/` (all roles) is rebuilt as sections. `/_authed/insights` is deleted, along
  with `InsightsPage`, its scaffold test entry, its e2e route entry and the `nav.insights` and
  `modules.insights.*` keys in `en` and `ar`.
- **Section registry** in `src/features/home/sections.ts`: an ordered list of
  `{ id, titleKey, shows(me), profile?, lead?, Panel? }`. Home takes it as a prop (default:
  the registry), so later units mount content with a one-entry edit:
  - each dashboard unit sets its profile's `Panel`;
  - `adm-overview` appends a `staff` entry with `shows: me => me.is_staff === true`.
- **Tiles:** a profile section shows the nav items whose `requires` or `requiresAny` names
  its profile, minus the lead and minus anything an earlier section already showed.
  `visibleNavItems` is reused as it is.
- **Headings:** the page keeps its `h1`. Sections are `<section aria-labelledby>` with an
  `h2`. Lead cards and tiles become `h3`. `BentoTile` gains the `as` prop `CardTitle`
  already has; its default stays `h2`, so `/design-preview` is unchanged.
- **Nav:** `/insights` is removed, along with the stale scaffold comment. The programme
  planned a fuller restructure, but most of it has landed: `adm-staff-shell` added the staff
  entry and messaging went live. No other item moves.
- **Copy:** four new `common` keys in `en` and `ar`: `home.sections.teacher` "Teaching" /
  "التدريس", `.parent` "Family" / "الأسرة", `.student` "Learning" / "التعلّم", `.general`
  "Shortcuts" / "اختصارات". The Arabic goes to `hg-arabic-review`, which holds this spec's
  closure, not its merge.
- **States:** none new. Home renders only after `/me` resolves, as today.
- **Bundle:** Home is in a split route chunk. The initial-JS delta comes from `nav.ts`,
  `BentoTile` and `common.json`, and must be ≤ +1,000 bytes. Removing a route and two
  keys is expected to make it negative. The plan records before and after.
- Styles use existing primitives and tokens only. RTL comes from the logical properties
  already in them.

## Module boundaries

`analytics` may read through **services only**, from the modules the roadmap's module map
gives it: `identity`, `scheduling`, `assessment`, `billing` and `engagement`. Three controls
enforce this:

1. **The sibling contract** is renamed "analytics imports no business modules except
   identity, scheduling, assessment, billing and engagement". It still forbids
   `curriculum`, `content`, `messaging` and `notifications`. It sets
   `allow_indirect_imports = true`, because analytics sits above modules that legitimately
   import those four: `scheduling` imports `curriculum` and `notifications`, and so on.
   Transitive strictness would only need an ignore for every such edge.
2. **A services-only test** (`kaleem/analytics/tests/test_boundaries.py`) walks the
   import graph with grimp, import-linter's own library. It fails on any import from
   non-test analytics code to `kaleem.<module>.<anything but services>`. A wildcard
   contract cannot express "everything except services", which is why this is a test.
   The existing identity-models mirror stays.
3. **The write guard** above.

No module may import analytics. Each one's contract already forbids it, and nothing changes
there. Analytics may subscribe to bus events later (ADR-0063, idempotent handlers). No
subscriber is added here.

The edge change is recorded in a short ADR. The programme lists none, but the scaffold
contract's own comment says an edge "opens in the unit that needs it, under that unit's
ADR", and ADR-0051 and ADR-0055 did the same for assessment and messaging.

## Out of scope

- Every dashboard's data and panel: the three `ana-*-dashboard` units and `adm-overview`.
- Any analytics endpoint, cache, model or event subscriber.
- A redirect for `/insights`, and a translated not-found page. Unknown URLs get the
  router's default page today; that goes on one `ISSUES.md` line (D10).
- Regrouping the nav into labelled groups.

## Test plan

- **Backend:** the guard passes a `SELECT` and a nested savepoint, and refuses `INSERT`,
  `UPDATE`, `DELETE`, raw DDL and `select_for_update()`, leaving the row unchanged. `read_only`
  returns its function's value and marks it. Every `services.__all__` name is `read_only`.
  The boundary checker reports `analytics → scheduling.models` and `→ scheduling.booking` on
  a hand-built graph, allows `→ scheduling.services`, `→ platform.*` and anything from
  `analytics.tests`, and finds nothing on the real graph. `lint-imports` breaks on a direct
  `analytics → curriculum` import. Full backend gate, mypy included.
- **Dashboard (vitest):** one section per held profile, in order. A teacher-and-parent user
  gets both sections with each route linked once. A no-profile user gets only Shortcuts. No
  Staff tile. No badge on Schedule or Messages, and the Assessments badge stays. A provided
  `Panel` renders inside its section. Heading levels go h1 → h2 → h3. The nav has no
  `/insights`. `BentoTile` renders `as="h3"`.
- **e2e (D3):** `shell.spec.ts` is updated both ways: the teacher's nav now asserts Insights
  is absent, and the parent's still does. A new `home.spec.ts` checks the section headings
  for teacher, parent and student, with axe in light and dark on `/` that asserts
  `color-contrast` was evaluated. `/` as student joins `IDENTITY_ROUTES`, so the Arabic sweep
  and reflow cover it. `e2e/routes/analytics.ts` goes, because analytics has no route of its
  own. Time budget: +40 s.

## Open questions

None. `ana-dec-dashboard-placement` was answered on 2026-11-22 with the recommended option
(Home becomes one section per profile, driven by the sections registry; `/insights` is
removed). Conductor allocation: ADR-0070 records opening analytics' read edges.
