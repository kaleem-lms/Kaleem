# Analytics

**Status:** foundation shipped by `ana-foundation` (2026-11-22). The module holds a boundary,
a write guard and an empty public API. It has no model, no migration, no route, no cache and
no event subscriber; the three role dashboards and the staff overview add the first services.

Spec: `docs/superpowers/specs/2026-11-22-ana-foundation-design.md`. Decision: ADR-0070.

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

The identity-models mirror contract stays. No module may import analytics, and each module's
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

`__all__ = []` today. **Every name later added must be a `@read_only` function**:
`tests/test_services_contract.py` fails on one that is not. A new dashboard unit adds a
service, decorates it, lists it in `__all__`, and mounts a section (below).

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
- **Mounting the staff overview:** append `{ id: "staff", titleKey, shows: (me) => me.is_staff
  === true, Panel }`. Until then staff see only Shortcuts, and no Staff tile (the nav entry
  from `adm-staff-shell` stays in the sidebar).
- Headings: the page `h1`, each section an `h2` (`aria-labelledby`), lead cards and tiles `h3`
  (`BentoTile` takes `as`; its default stays `h2`, so `/design-preview` is unchanged).
- `/insights` no longer exists. Its route, page, nav item and locale keys are gone, and a
  stale bookmark gets the router's default not-found page, as any unknown URL does.

## Tests

`analytics/tests/`: `test_readonly.py` (the guard: passes a `SELECT` and a savepoint; refuses
`INSERT`, `UPDATE`, `DELETE`, DDL, every row lock and a second statement; removed on exit
whether the body returns or raises), `test_services_contract.py`, `test_boundaries.py` (a
hand-built graph pins what the checker reports and allows; the real graph must be clean).
