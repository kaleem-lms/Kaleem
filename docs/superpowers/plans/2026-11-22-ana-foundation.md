---
spec: docs/superpowers/specs/2026-11-22-ana-foundation-design.md
status: approved
---

**Unblocked:** `ana-dec-dashboard-placement` was answered with the recommended option on
2026-11-22, and the owner approved the spec. The ADR number is **0070**.

**Repos and worktrees** (runbook section 1, branch `feat/ana-foundation` in each):
`R=/home/abdulkhalek/Projects/kaleem-worktrees`; `BE=${R}/backend-ana-foundation` (base
64447c5), `DB=${R}/dashboard-ana-foundation` (base 756146c, then
`pnpm install --frozen-lockfile`), meta `${R}/meta-ana-foundation`.

**No migration. No dependency change** (grimp ships with import-linter). **No floor edit**
(dec-floor-ownership). The ADR number comes from the conductor (programme step 0).

**Files:**

- backend: new `kaleem/analytics/readonly.py`, `tests/test_readonly.py`,
  `tests/test_boundaries.py`, `tests/test_services_contract.py`; edit
  `kaleem/analytics/services.py` (`__all__`) and `pyproject.toml` (the analytics sibling
  contract only).
- dashboard: new `src/features/home/sections.ts`, `e2e/home.spec.ts`; edit
  `src/routes/_authed/-pages/Home.tsx`, `src/routes/_authed/index.test.tsx`,
  `src/features/shell/nav.ts` + `nav.test.ts`, `src/ui/bento-tile.tsx` + test,
  `src/routes/_authed/module-scaffolds.test.tsx`, `src/locales/{en,ar}/common.json`,
  `e2e/shell.spec.ts`, `e2e/routes/identity.ts`, `e2e/routes/index.ts`; delete
  `src/routes/_authed/insights.tsx`, `-pages/InsightsPage.tsx`, `e2e/routes/analytics.ts`;
  regenerate `src/routeTree.gen.ts` (build does it; commit the result).
- meta: new `docs/architecture/analytics.md`, the ADR; edit CLAUDE.md's D3 table (the
  scaffold row now names Assessments only; a new Home row), one `ISSUES.md` line (the
  untranslated default not-found page).

## Steps

Focused runs: `"${R}/_tools/backend-gate.sh" "${BE}" <path>` and
`"${R}/_tools/dashboard-gate.sh" "${DB}" <path>`. Commit after each green step, explicit
paths, `PIP_CONFIG_FILE=/dev/null`.

1. [ ] **Write guard, test first.** `test_readonly.py`, red until `readonly.py` exists:
   - `test_select_passes_inside_the_guard`: a `get_user_model().objects.filter().count()`
     inside `refuse_writes()`.
   - `test_nested_savepoint_passes`: `transaction.atomic()` inside the guard (tests run in a
     transaction, so this is a savepoint).
   - `test_refuses_insert` / `_update` / `_delete`: each raises `AnalyticsWriteRefused`
     with `error_code == "analytics_write_refused"`, and a re-read outside the guard shows
     the row unchanged.
   - `test_refuses_raw_ddl_and_select_for_update`: `CREATE TEMP TABLE` and
     `select_for_update()` both raise.
   - `test_read_only_returns_value_and_marks_function`, `test_read_only_refuses_a_write_made_by_a_callee`.
   - `test_guard_is_removed_on_exit`: a write after the `with` succeeds.
   Users come from `get_user_model()`, never `kaleem.identity.models` (the mirror contract).
   Mutation check: make the wrapper pass everything → the refuse tests go red.
2. [ ] **Services contract.** `test_services_contract.py`: `services.__all__` exists, and
   every name in it is callable and carries the `read_only` mark. A helper
   `unmarked(module)` gets its own test on a throwaway `types.ModuleType` holding one
   undecorated function, so the check is proved while `__all__` is still empty. Mutation:
   make `unmarked` return `[]` → red.
3. [ ] **Boundaries.** `test_boundaries.py`, with `foreign_imports(graph)` defined in the
   test module:
   - A hand-built `grimp.ImportGraph` reports `kaleem.analytics.x -> kaleem.scheduling.models`
     and `-> kaleem.scheduling.booking`. It allows `-> kaleem.scheduling.services`,
     `-> kaleem.platform.exceptions`, analytics-internal imports, and any import from
     `kaleem.analytics.tests.*`.
   - `test_real_graph_is_clean`: `grimp.build_graph("kaleem")` → `[]`.
   Then edit the contract in `pyproject.toml`: rename it, drop `scheduling`, `assessment`,
   `billing` and `engagement` from `forbidden_modules`, add `allow_indirect_imports = true`,
   and rewrite the comment to cite the roadmap §2.1 map and the ADR. Mutation, uncommitted:
   add `from kaleem.curriculum import services` to `analytics/services.py` → `lint-imports`
   breaks. Then `from kaleem.scheduling import booking` → the real-graph test fails. Revert
   both. Full backend gate: `"${R}/_tools/backend-gate.sh" "${BE}"` (pytest + coverage, ruff,
   format, lint-imports, mypy, makemigrations --check).
4. [ ] **Measure the bundle before touching the dashboard.** Run the full dashboard gate
   on the untouched worktree and record `check-bundle-budget`'s initial-JS line.
5. [ ] **BentoTile `as`.** Test first in `bento-tile.test.tsx`: `as="h3"` renders an h3, and
   the default stays h2. Then the prop.
6. [ ] **Nav and Insights removal.** Edit `nav.test.ts` first: the order without
   `/insights`, and the teacher nav lacks it (replace the "Insights to teachers only" case).
   Drop Insights from `module-scaffolds.test.tsx`. Then delete the route, page and nav item,
   the stale NOTE comment, `nav.insights` and `modules.insights` in both locales, and
   `e2e/routes/analytics.ts` with its import. Check that the key-parity test and the Arabic
   sweep's completeness test (it fails on an authed route that no list names) stay green.
7. [ ] **Home sections, test first.** Rewrite `index.test.tsx`:
   - `teacher`: one region named "Teaching" holds the Availability lead and Match requests.
     No "Family" region.
   - `parent`: a "Family" region with the Family lead and Billing. `student`: "Learning".
   - `teacher+parent`: regions in order Teaching then Family, and every `href` on the page
     appears once.
   - `[]` profiles with `is_staff: true`: no profile region, a "Shortcuts" region only, and
     no Staff link.
   - Schedule and Messages carry no "Coming soon". Assessments does.
   - A test registry whose student entry has a `Panel` renders it inside "Learning".
   - Heading order: one h1, section h2s, lead and tile h3s.
   - Keep "uses the canonical page container".
   Then `sections.ts` and `Home.tsx`, plus the four `home.sections.*` keys in `en` and `ar`.
   Mutation checks: remove the dedupe → the once-only test goes red; drop the `Panel` render
   → the panel test goes red.
8. [ ] **e2e.** `shell.spec.ts`: the teacher flow asserts Insights has `toHaveCount(0)`;
   the parent flow keeps its own. `e2e/routes/identity.ts` gains `{ path: "/", as: "student" }`.
   New `home.spec.ts`, three flows (teacher, parent, student): log in, assert the section
   heading and the lead link, then run axe (the sweep's tags) in light and dark, asserting
   `color-contrast` was evaluated and there are no violations. Run in an e2e slot (runbook
   §2) if one is free; CI is the authority. Budget +40 s.
9. [ ] **Full dashboard gate** and the bundle line again. Record before/after in the
   hand-back. Over +1,000 bytes → stop and report; do not raise the budget.
10. [ ] **Meta docs.** `docs/architecture/analytics.md`: the boundary, the three controls,
    the section registry contract for later units, and no personal data held. The ADR:
    analytics reads through services only, under a write guard. The CLAUDE.md D3 rows. The
    `ISSUES.md` line.
11. [ ] **Hand-back.** In each worktree: `git merge --no-edit origin/main` (never rebase),
    then the full gates again, then the runbook §3 five checks and `gitleaks-range.sh`.

## Risks

- **The owner picks another placement.** Steps 6–8 change, steps 1–3 do not. Fallback:
  land the backend half alone.
- **The guard is too strict for a read that Django wraps.** For example, a read service
  that calls `get_or_create`. That is the guard doing its job: the service is not a read.
  A false positive from Postgres syntax (for instance a `WITH` query) means the matcher
  needs that token added with a test, never a bypass.
- **grimp records `from kaleem.x import services` as an import of the package `kaleem.x`.**
  Step 3's hand-built graph pins which form the checker sees. If the real graph reports
  the package, the rule requires `from kaleem.x.services import …`, and that goes in
  `analytics.md`.
- **The Home rewrite collides with units that merge after this one** (`eng-dashboard-ui`,
  `msg-dashboard-ui`, `cur-resources-library`). They merge after it and only add an entry.
- **The Arabic headings are wrong in tone.** `hg-arabic-review` holds closure, not merge.

## Verification

Each step's named tests go red first, then green, and every mutation check is recorded in
the hand-back. Run the backend and dashboard full gates. CI's e2e log must show
`home.spec.ts` and the updated `shell.spec.ts` flows ran. D9 click-through by agent
Playwright on staging (dec-d9-substitute): `/` as teacher, parent, student and staff, in
both themes and in Arabic.
