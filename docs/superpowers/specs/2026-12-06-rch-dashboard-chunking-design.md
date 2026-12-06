---
name: rch-dashboard-chunking
phase: v1 (PWA & bundle stream, after rch-dashboard-side-effects and fix/ci-scanner-drift)
modules: [dashboard build]
status: approved (conductor, 2026-12-06: no user-facing change)
created: 2026-12-06
closed: null
---

## Goal

Make the dashboard's chunk split explicit in `vite.config.ts`, so that a Vite or Rolldown
upgrade cannot fold the shared code into the entry file. Then move Vite to the latest 8.x
(8.4.1 today) if the build holds on it. The two budgets in `scripts/check-bundle-budget.mjs`
do not move: `CHUNK_BUDGET` stays at 500,000 bytes and `INITIAL_JS_BUDGET` at 580,000. A
budget is a ratchet, and raising one needs an ADR (ADR-0026 sense). This unit does not raise
either.

## What happens today

- `dashboard/vite.config.ts` has no `build` block. Chunking is whatever Rolldown decides
  automatically, plus the route split from `TanStackRouterVite({ autoCodeSplitting: true })`.
- `package.json` asks for `vite ^8.1.7`. The frozen lockfile on `fix/ci-scanner-drift`
  resolves it to **8.1.7**, which depends on `rolldown ~1.1.7` (1.1.8 installed). The latest
  8.x is **8.4.1**, which depends on `rolldown ~1.3.4`.
- The conductor measured this on `fix/ci-scanner-drift`: on 8.4.1 the shared chunks were merged
  into the entry. The entry came to **566,785 bytes** and failed the 500,000-byte single-chunk
  budget. That is why the commit holds Vite at 8.1.7 (dashboard 7dd7510). Vite does not set
  this behaviour: on both versions it passes `output.codeSplitting` through untouched
  (`codeSplitting: output.codeSplitting ?? …` in `vite/dist/node/chunks/node.js`). The change
  is Rolldown's automatic chunking.
- Both Rolldown versions accept `output.codeSplitting: { groups, minSize, maxSize, … }`. In
  both, `advancedChunks` and `manualChunks` are deprecated in its favour, and
  `codeSplitting` wins when both are set. Vite 8 reads it from `build.rolldownOptions`, and
  `rollupOptions` is the deprecated alias.
- The service worker's nested build (`scripts/sw-plugin.mjs`) runs with `configFile: false`
  as an IIFE library build, so it does not inherit any of this.
- `e2e/chunk-reload.spec.ts` intercepts `**/assets/register-*.js`. The register page's
  component chunk must keep its own file and name.

## Decisions taken in this spec

- **Explicit groups, only for dependencies the entry already loads.** Set
  `build.rolldownOptions.output.codeSplitting.groups` for third-party packages that the
  initial page load already imports on 8.1.7. The starting set, by `priority`:
  1. `react`: `react`, `react-dom`, `scheduler`.
  2. `tanstack`: `@tanstack/react-router`, `@tanstack/router-core`, `@tanstack/react-query`,
     `@tanstack/query-core` and their `@tanstack/*` runtime helpers.
  3. `i18n`: `i18next`, `react-i18next`.

  Each `test` is a path regex anchored on `node_modules[\\/]` (Rolldown's own advice), and
  no group matches anything under `src/`. Route chunks, lazy catalogues and
  `register-*.js` keep the automatic split. A group must not capture a module that only a
  lazy route uses: Rolldown puts a captured module in the group's chunk whichever importer
  pulled it in, so a broad `node_modules` group would move lazy-only code into the initial
  load. The build step may change this set, for example adding `radix-ui` or `zod` or
  dropping a group, but only with the before and after lines measured. The rule above does
  not change.
- **A per-group `maxSize` as a backstop.** Rolldown splits a group that grows past it. It is
  measured before minification, so it is not the budget. The build step sets it from the
  measured group sizes so that no minified chunk can come near 500,000.
- **No other lever.** No change to `autoCodeSplitting`, the `sideEffects` list, the barrel,
  the budget constants or the service-worker plugin. If explicit groups cannot hold both
  budgets on 8.4.1, Vite stays at 8.1.7, the config still lands if it holds on 8.1.7, and
  the hand-back reports the 8.4.1 numbers.
- **Unpin.** If 8.4.1 holds, set `"vite": "^8.4.1"` and write the lockfile with
  `npx -y pnpm@10.28.0`, so `pnpm install --frozen-lockfile` passes. Nothing else moves.
- **The branch is built on unmerged work.** It starts from the local `fix/ci-scanner-drift`
  (Vite 8.1.7 and the other upgraded deps), with `feat/rch-dashboard-side-effects` merged in
  (the `sideEffects` allowlist), and takes `origin/main` by merge, never rebase, just before
  hand-back. It lands after both of those.

## User flow

No visible change. A first load fetches the same code in differently named files. Error
and offline behaviour do not change. The service worker precaches every `assets/*.js`, and
the chunk-reload guard covers a tab left open across the deploy.

## Data model delta / API delta

None. No backend change, no migration, no endpoint.

## Frontend

- `dashboard/vite.config.ts`: a `build.rolldownOptions.output.codeSplitting` block, with a
  comment on why the split is explicit.
- `dashboard/package.json` and `pnpm-lock.yaml`: Vite `^8.4.1`, only if it holds.
- `dashboard/scripts/check-bundle-budget.mjs`: comment only, recording the new measured
  initial-JS line. The constants do not change.
- Meta: `docs/architecture/design-system.md`. Add one sentence to the bundle-budget paragraph:
  the vendor split is explicit in `vite.config.ts`, and a group may only capture code the
  entry already loads.
- No route, component, text or style changes. WCAG 2.2 AA and RTL are unchanged.

## Module boundaries

Dashboard build configuration only. No import changes.

## Personal data (ADR-0023)

None.

## Expand/contract

Safe in the blue-green window. Chunk names and hashes change, as on any build. An old tab
that asks for a missing chunk reloads once (`chunk-reload.spec.ts`).

## Out of scope

- Raising, lowering or re-measuring either budget constant, or any Lighthouse floor.
- Splitting the `@/ui` barrel, lazy-loading the inactive locale, or other ways to make the
  initial load smaller.
- A Vite 9 or Rolldown major upgrade. Upgrading any other dependency.

## Test plan

1. **Red first.** On the merged base, move Vite to 8.4.1 with no config. `pnpm build` fails
   in `check-bundle-budget` (`BUDGET EXCEEDED: chunk index-… over the 500000 byte
   single-chunk budget`). This existing CI gate is the failing test. No new unit test is
   added, because a test of the config's shape would not prove anything the build does not.
2. **Green on both versions.** With the groups, `pnpm build` passes on 8.1.7 and on 8.4.1.
   For each build, record every `assets/*.js` size and the `initial JS:` line. Both must have
   every chunk under 500,000 bytes and initial JS under 580,000. Initial JS on 8.1.7 must not
   be more than 2,000 bytes above the ungrouped 8.1.7 line. A bigger rise means a group
   captured lazy-only code.
3. **Mutation check.** On 8.4.1, remove the `codeSplitting` block and confirm step 1's red
   comes back. Restore it.
4. **e2e on CI's real build (CI is the authority).** These must stay green:
   `chunk-reload.spec.ts` (`register-*.js` still a lazy chunk; the reload guard),
   `pwa.spec.ts` (worker install and precache of the new file set), `arabic-sweep.spec.ts`,
   and `validation-i18n.spec.ts`. The last one is there because moving zod's importers
   between chunks changes module order, and the `z.config` error map in `src/lib/zod.ts` must
   still install. The rest of the suite runs in CI as always.
5. **Gates.** The full `_tools/dashboard-gate.sh` (tsc, lint, `test:coverage`, build,
   built-CSS check) is green under Node 22. No coverage floor is touched.

## Open questions

None. The conductor decided this on 2026-12-06, under the owner's delegation.
