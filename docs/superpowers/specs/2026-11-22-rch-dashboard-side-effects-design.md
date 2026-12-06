---
name: rch-dashboard-side-effects
phase: v1 (PWA & bundle stream, after rch-dashboard-code-splitting)
modules: [dashboard build]
status: draft
created: 2026-11-22
closed: null
---

## Goal

Declare which dashboard modules have side effects (a `sideEffects` allowlist in
`dashboard/package.json`), so Rolldown can drop the `@/ui` barrel members the entry never
uses. Today every `forwardRef(...)` and `cva(...)` call at the top of a `src/ui` module
counts as a side effect, so a barrel import keeps the whole barrel in the entry. The unit
must not drop any module that runs only for what it does at load time. The bundle budget
stays at 580,000 bytes. It is not raised and not lowered here.

## What the code does today (measured at dashboard `origin/main` c7bce31)

`rch-dashboard-code-splitting` round 2 is merged (#107). Measured on the build host with
Node 22 (pnpm 12). CI's line has read about 176 bytes lower, and the **CI line is the
number that counts**.

| Build | initial JS | files | `modulepreload`s |
| --- | --- | --- | --- |
| `origin/main`, no `sideEffects` | **550,953** bytes (29,047 under budget) | 21 | 20 |
| The code-splitting probe's list: `["**/*.css", "./src/main.tsx", "./src/lib/i18n.ts"]` | 498,318 | 37 | 36 |
| This spec's allowlist (below) | **498,333** (81,667 under budget) | 37 | 36 |

Total emitted CSS is 85,722 bytes in all three builds. `sw.js` differs only in its precache
list (48 more chunk paths). Once the list is taken out, the worker code is byte-identical
(1,440 bytes).

**The probe's list silently breaks the Arabic validation messages.** `src/lib/zod.ts` installs
zod's global error map with a top-level `z.config({ customError: zodMessage })` and then
`export { z }`, which re-exports zod's own binding. With that module marked side-effect free,
Rolldown binds importers straight to zod's `z` and drops the module, `z.config` included.
In the probe build, neither `zodMessage`'s refine keys (`invalidBirthdate`) nor its `i18n`
import appear in the chunk that holds zod. Every Arabic form would show zod's English
defaults. No vitest test can see this, because vitest does not tree-shake. Only
`e2e/validation-i18n.spec.ts` would catch it.

### Every module that does something at load time

There are two kinds: a top-level statement that is not a declaration (found by an AST scan of
shipped `src`), or a bare `import "…"`. Each is listed, with what it does and whether today's
build drops it when it is left off the list. "No" was measured by building with only that
entry removed: the output was unchanged.

| Module | What runs at load | Dropped if unlisted? |
| --- | --- | --- |
| `src/lib/zod.ts` | `z.config({ customError })`: the zod error map (lb-zod-i18n) | **Yes** (above) |
| `src/main.tsx` | locale sync, `installChunkReloadGuard(window)`, the service-worker registration on `load`, `createRoot().render` | No: it is the entry |
| `src/lib/i18n.ts` | `i18n.use(initReactI18next).init(...)`, the stored-locale read | No: its default export is used |
| `src/lib/api.ts` | the `Accept-Language` request interceptor and the response interceptor that wipes the offline copy on a lost session | No: `api` is used |
| `src/sw/entry.ts` | `installKill` or `installWorker`: the whole worker (nested build in `scripts/sw-plugin.mjs`) | No: it is that build's entry |
| `**/*.css` (`src/index.css`, the only bare import) | Tailwind, tokens, `@fontsource` faces | No: Vite keeps CSS regardless |

`<Component>.displayName = "…"` assignments in five files also appear as top-level
statements. They are metadata on a local binding, and dropping them with the component is
the point, so they are exempt. Nothing else in shipped `src` runs at load: the rest is
declarations, `z.object(...)` schemas, `createFileRoute(...)` routes, `cva(...)` and
`forwardRef(...)` calls, and module-level `new Set`/`new Map` state. Those are all kept
whenever any of their exports is used. `sideEffects` in our `package.json` covers only our
own files. Dependencies keep their own declarations.

## Decisions taken in this spec

- **The allowlist is the rule, not just what drops today.**

  ```json
  "sideEffects": ["**/*.css", "./src/main.tsx", "./src/lib/i18n.ts", "./src/lib/zod.ts",
                  "./src/lib/api.ts", "./src/sw/entry.ts"]
  ```

  Only `zod.ts` is load-bearing in the current graph. The other five are listed because
  they do run code at load. One refactor (a bare `import "@/lib/i18n"`, `api` re-exported
  through a barrel) would make them droppable, and listing them costs 0 bytes (measured:
  498,318 vs 498,333 is the zod map coming back).
- **A source guard keeps the list honest** (`src/lib/side-effects.test.ts`, node
  environment, the `typescript` parser already in devDependencies):
  1. `sideEffects` is an array. Each entry is `**/*.css` or `./src/<file>` naming a file
     that exists, so no stale entry survives.
  2. Every shipped `src` module (excluding `*.test.*`, `src/test/` and `*.d.ts`) with a
     top-level statement other than `import`/`export`/a declaration is listed. The one
     exemption is `<Identifier>.displayName = <string literal>`.
  3. Every bare `import "…"` in shipped `src` targets a `.css` file or a listed module.

  It cannot see the build. The e2e flows below are the build-level proof.
- **No other lever.** No `vite.config.ts`, chunking, barrel or `FileUpload` change.
  `scripts/check-bundle-budget.mjs` only gets its comment updated with the new measured
  value. `INITIAL_JS_BUDGET` stays at 580,000.

## User flow

No visible change. The first load fetches 37 smaller files instead of 21 (the same bytes
minus about 52.6 KB). The error case and offline behaviour are unchanged: the service worker
precaches every `assets/*.js`, and the new chunks are in that list.

## Data model delta / API delta

None. No backend change, no migration, no endpoint.

## Frontend

- `dashboard/package.json`: the `sideEffects` field. No dependency changes and no lockfile
  change.
- `dashboard/src/lib/side-effects.test.ts`: new.
- `dashboard/scripts/check-bundle-budget.mjs`: comment only.
- Meta: `docs/architecture/design-system.md`, in the barrel paragraph, says the barrel is
  tree-shaken under the allowlist and that a new load-time module must be added to it.
- No route, component, text or style changes. The WCAG 2.2 AA and RTL baseline is unchanged.
- Done means the existing e2e suite passes on CI's real build, the CI `initial JS:` line is
  recorded before and after, and an agent Playwright pass on staging (`dec-d9-substitute`)
  loads `/login` and `/schedule` in English and Arabic, submits an empty login in Arabic and
  sees Arabic errors.

## Module boundaries

Dashboard build only. No import changes.

## Personal data (ADR-0023)

None.

## Expand/contract

Safe in the blue-green window. Chunk names and hashes change as on any build. An old tab's
missing chunk is handled by the reload guard (`chunk-reload.spec.ts`).

## Out of scope

- Splitting or restructuring the `@/ui` barrel, or putting `FileUpload` back in it.
- `tailwind-merge`, lazy-loading the inactive locale, merging the now-smaller chunks.
- Lowering or raising the budget or any Lighthouse floor.

## Test plan

1. **Guard** `src/lib/side-effects.test.ts`: red before the field exists (rule 1). Green
   with the allowlist. Mutations: remove `./src/lib/zod.ts` and rule 2 names it. Add a
   top-level `console.log` to `src/ui/card.tsx` and rule 2 names it. Add `"./src/nope.ts"`
   and rule 1 names it.
2. **Build-level mutation (the real drop):** build with `./src/lib/zod.ts` left off the list.
   `e2e/validation-i18n.spec.ts` goes red (English zod text on an Arabic page). Restore it
   and the spec is green.
3. **Unchanged e2e must stay green on the new build.** These are the flows that exercise each
   load-time module: `validation-i18n.spec.ts` (zod map), `chunk-reload.spec.ts` (reload
   guard), `pwa.spec.ts` (service-worker registration and worker), `design-preview.spec.ts`
   and `display-font.spec.ts` (CSS, fonts, theme x direction), `account-locale.spec.ts`,
   `shell.spec.ts`, `arabic-sweep.spec.ts` and `server-strings.spec.ts` (i18n init, locale,
   RTL, the `Accept-Language` interceptor), and `pwa.spec.ts`'s "a session that is gone
   deletes it too" (the response interceptor). Then the rest of the suite.
4. **Budget:** `pnpm build` passes (`check-bundle-budget`, `check-sw`). Record the before and
   after `initial JS:` lines from the CI `dashboard-build` log in the hand-back.

## Open questions

None. There is no user-facing change, so the conductor approves (dec-spec-approval). The
budget stays at 580,000.

## Result (built 2026-11-22)

Local numbers, Node 22, same host, same commit apart from the `sideEffects` field:

| Build | initial JS | files |
| --- | --- | --- |
| without the field (`origin/main` c7bce31) | 550,953 bytes | 21 |
| with the allowlist | **498,333 bytes** (81,667 under the 580,000 budget) | 37 |

Checks made on the two builds: total CSS is 85,722 bytes in both; the zod error map and
`invalidBirthdate` sit in the same chunk; the chunk-reload guard (`vite:preloadError`) and
the CSRF header interceptor are still present; `sw.js` differs only in its precache list.

Mutation checks:

- Guard: no field, `zod.ts` dropped from the list, a top-level `console.log` in
  `src/ui/card.tsx`, and a stale `./src/nope.ts` entry each turn
  `src/lib/side-effects.test.ts` red with the right message; all green restored.
- Build: with `./src/lib/zod.ts` off the list, the build is 15 bytes smaller and
  `e2e/validation-i18n.spec.ts` fails 3 of 3 (the Arabic page says "Invalid input"); with it
  restored all 3 pass.

The CI `dashboard-build` `initial JS:` line is recorded by the conductor after the proof PR.

Full e2e on the new build, run locally on ci.yml's topology (shipped nginx image, real Django,
signaling, Celery worker and mailpit, fresh seeded database, retries off): **179 passed, 0
failed**, including every flow in test-plan item 3 (44 tests in that subset). Local gate on
the dashboard worktree: 211 files, 2,282 tests, coverage 97.72 lines / 95.45 branches / 93.31
functions, `pnpm build` and the built-colour check clean. A first full run on a database that a
partial run had already used showed `account-locale` (stateful, leaves Arabic set) and the
known local `call.spec` 42 px flake; both passed on the fresh database.
