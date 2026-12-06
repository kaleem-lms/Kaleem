---
number: 0070
title: Analytics reads through services only, under a write guard
status: proposed
date: 2026-11-22
---

## Context

`analytics` was scaffolded with the narrowest boundary: it may import `kaleem.platform` and
call `kaleem.identity.services`, and its contract comment says an edge beyond that opens in
the unit that needs it, under that unit's ADR (the same sentence ADR-0051 and ADR-0055 acted
on). `ana-foundation` readies the module for the three role dashboards and the staff overview,
and each of those reads other modules.

The roadmap's module map (section 2.1) gives analytics five read arrows: `identity`,
`scheduling`, `assessment`, `billing` and `engagement`. Boundary rule 3 adds that analytics
**may only read**: it may not write to other modules.

Two things the import contracts cannot say:

- A `forbidden` contract names modules. It cannot say "everything except `services`", so
  "analytics reads `scheduling` through `scheduling.services`, never its models" has no
  contract of its own. The other modules lean on a mirror contract naming `<module>.models`,
  which only covers the files someone remembered to list.
- No import rule can stop analytics calling a *service that writes*. `scheduling.services`
  holds `complete_session`; importing it is legal, calling it from an analytics read is not.

State of `backend` `origin/main` (64447c5) when this was decided, probed by adding one line to
`analytics/services.py` and running `lint-imports` (import-linter 2.15) plus the new test:

| Probe | `lint-imports` | services-only test |
| --- | --- | --- |
| `from kaleem.curriculum import services` | **analytics contract broken** | not reached |
| `from kaleem.scheduling import services` | kept | passes |
| `from kaleem.billing.services import ...` | kept | passes |
| `from kaleem.scheduling import models` | kept | **fails**, names the edge |
| `from kaleem.scheduling import booking` | kept | **fails**, names the edge |
| `import kaleem.assessment` (the bare package) | kept | **fails**, names the edge |

## Decision

1. **Four read edges open: `analytics -> scheduling`, `-> assessment`, `-> billing`,
   `-> engagement`**, plus the existing `-> identity`. The sibling contract is renamed
   `analytics imports no business modules except identity, scheduling, assessment, billing
   and engagement` and keeps `curriculum`, `content`, `messaging` and `notifications`
   forbidden: the roadmap gives analytics no arrow to them.
2. **The contract sets `allow_indirect_imports = true`.** Analytics sits above modules that
   legitimately import the four closed ones (`scheduling` imports `curriculum` and
   `notifications`, and so on). A transitive contract would need a named ignore for every
   such edge and would break each time one of those modules gained a legitimate import.
   Direct imports of the four stay blocked, which is the thing analytics controls.
3. **Services only, enforced by a test.** `kaleem/analytics/tests/test_boundaries.py` walks
   the import graph with grimp (import-linter's own library, so the same graph) and fails on
   any import from non-test analytics code to `kaleem.<module>.<anything but services>`,
   including the bare package. `kaleem.platform` and analytics' own modules are open;
   analytics' tests are exempt, as every module's are. The existing identity-models mirror
   stays.
4. **A runtime write guard.** `kaleem.analytics.readonly.refuse_writes()` installs a
   `connection.execute_wrapper` that lets through only `SELECT`, `SAVEPOINT`,
   `RELEASE SAVEPOINT` and `ROLLBACK TO SAVEPOINT`, with no row lock (`FOR UPDATE`,
   `FOR NO KEY UPDATE`, `FOR SHARE`, `FOR KEY SHARE`) and no second statement. Anything else
   raises `AnalyticsWriteRefused` (`error_code = "analytics_write_refused"`), a programming
   error that surfaces as a logged 500 and is never mapped to a 4xx. `@read_only` wraps a
   function in it and marks it.
5. **Every name in `analytics.services.__all__` must be `@read_only`**, and
   `test_services_contract.py` fails on one that is not. A service of another module that
   writes, called from an analytics read, is refused at the database where it runs.
6. **No module may import analytics.** Each module's contract already forbids it; nothing
   changes there.

The contract change is in `backend/pyproject.toml`. The guard, the contract tests and the
section registry that later units mount into are in `docs/architecture/analytics.md`.

## Alternatives considered

- **Mirror contracts per module** (`kaleem.scheduling.models`, `.booking`, ...). Each lists the
  files that exist today, so a new `scheduling/rooms.py` slides under it unseen. The graph
  test inverts the rule: everything is refused except `services`.
- **A transitive contract with named ignores**, ADR-0055's shape. That fits one edge; analytics
  has four modules above it with their own legitimate imports, so the ignore list would be
  the dependency graph restated, and would need editing every time a module gained an import.
- **A read-only database role or replica for analytics.** The stronger control, and the right
  one if analytics ever runs heavy aggregates (it would also keep them off the primary). It is
  infrastructure with a credential, and the programme defers every credential to the final
  setup step. The wrapper is the in-process half and stays useful beside it.
- **Trust review.** Rule 3 is exactly the kind of rule that a read service calling
  `get_or_create` breaks without anyone noticing, which is why it is a test and a guard.

## Consequences

Good:

- A new analytics service that forgets `@read_only`, imports a model, or reaches into
  `scheduling.booking` turns CI red on the unit that adds it.
- A write made anywhere beneath an analytics call fails where it runs, including one made
  by another module's service.
- The three dashboards and `adm-overview` each add a service and mount a section; none
  reopens the boundary.

Owed:

- The guard is a statement matcher, not a SQL parser. A read that needs a construct it does
  not allow (a `WITH` query, say) gets that token added **with a test**, never a bypass.
- The guard sees statements sent through Django's connection. It cannot see a write to
  something that is not the database (a cache, a queue, an email), so a read service must not
  call a producer. That stays a review rule.
- Analytics holds no personal data of its own yet (no model, no cache), so it registers no
  export or erase hook (ADR-0048). The first unit that adds an analytics model must register
  them; the DSAR guard from `plat-dsar-registry` fails it if it does not.
