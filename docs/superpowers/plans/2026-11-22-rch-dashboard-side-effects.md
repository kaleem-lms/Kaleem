---
spec: docs/superpowers/specs/2026-11-22-rch-dashboard-side-effects-design.md
status: draft
---

Worktree `WT=/home/abdulkhalek/Projects/kaleem-worktrees/dashboard-rch-dashboard-side-effects`,
branch `feat/rch-dashboard-side-effects`, created at dashboard `origin/main` c7bce31, which
already contains `rch-dashboard-code-splitting`. Meta worktree
`/home/abdulkhalek/Projects/kaleem-worktrees/meta-rch-dashboard-side-effects`: this spec and
plan, plus the doc line in step 5.

There is no dependency change, lockfile change, migration, `ci.yml` change or floor edit. Node
22 is used for every build and test (the gate forces it; for a bare build, put
`/home/abdulkhalek/.nvm/versions/node/v22.19.0/bin` first on `PATH`). TDD loop:
`_tools/dashboard-gate.sh "${WT}" src/lib/side-effects.test.ts`.

## Steps

1. [ ] **Record the before line.** `pnpm exec vite build && node
   scripts/check-bundle-budget.mjs`. Expect `initial JS: 21 files, 550,953 bytes raw, 29,047
   under budget` locally. Keep a copy of `dist/` for step 4's comparison.

2. [ ] **Guard first (red).** Write `src/lib/side-effects.test.ts`. It runs in the suite's default
   environment, since it only uses `node:fs`, `path` and `typescript`. Walk `src` with `node:fs`, skipping `*.test.*`, `src/test/`
   and `*.d.ts`. Parse each file with `typescript` (`createSourceFile`) and apply the spec's
   three rules:
   - Rule 1: `package.json` `sideEffects` is an array, and every entry is `**/*.css` or an
     existing `./src/<file>`.
   - Rule 2: a top-level statement that is not an import, export or declaration (a
     `VariableStatement` counts as a declaration) puts its file on the "must be listed" list.
     The one exemption is `X.displayName = "<literal>"`.
   - Rule 3: every bare `import "…"` targets `.css` or a listed file. Resolve `@/` to `src/`,
     and relative paths against the importing file.

   Failures name `file:line`. Run it: red on rule 1 (no field yet).

3. [ ] **Field (green).** Add the spec's six-entry `sideEffects` array to `package.json`. The
   guard goes green. Mutation-check it three times: drop `./src/lib/zod.ts`, add
   `console.log(1)` at the top of `src/ui/card.tsx`, add `"./src/nope.ts"`. Each turns it red
   with the right message. Revert each.

4. [ ] **Build and compare.** `pnpm build` passes (`check-bundle-budget`, `check-sw`). Expect
   about `37 files, 498,333 bytes`. Compare with step 1's `dist/`:
   - total `assets/*.css` bytes are unchanged (85,722);
   - `invalidBirthdate` sits in the same chunk as zod;
   - `vite:preloadError` and `X-CSRFToken` are still present;
   - `sw.js` differs only in its precache list.

   Update the comment above `INITIAL_JS_BUDGET` with the new measured value. Do **not** change
   the constant.

5. [ ] **Doc line (meta).** In `docs/architecture/design-system.md`'s barrel paragraph, add
   one sentence. The barrel is tree-shaken under the `sideEffects` allowlist in
   `package.json`, and a module that runs code at load time must be added to that list
   (`src/lib/side-effects.test.ts` enforces it). Leave the `FileUpload` sentence as it is.

6. [ ] **Build-level mutation (the real drop).** Run the e2e slot (runbook section 2) against
   a build with `./src/lib/zod.ts` removed from the list. `e2e/validation-i18n.spec.ts` must
   go red: Latin text in the error. Restore the entry, rebuild, and it must go green. Record
   both lines for the hand-back. If no e2e slot is free, say so in the hand-back, and the
   conductor runs it on the meta proof PR's CI instead.

7. [ ] **Full e2e on the new build** (local slot if free, CI is the authority). First the
   spec's test-plan item 3 flows: `validation-i18n`, `chunk-reload`, `pwa`, `design-preview`,
   `display-font`, `account-locale`, `shell`, `arabic-sweep`, `server-strings`. Then the
   whole suite. No e2e file changes. The known local-only failures (`call.spec.ts:207`, the
   touch-targets `/login` flake) are not this unit's.

8. [ ] **Full gate and hand-back.** `_tools/dashboard-gate.sh "${WT}"`. Then
   `git merge --no-edit origin/main` (never a rebase) right before hand-back, and re-run the
   gate if that merge brought anything. Then the runbook section 3 checks. Commits:
   `test(build): guard that every load-time module is in the sideEffects allowlist`,
   `perf(build): declare side-effect modules so the ui barrel tree-shakes`. The hand-back
   carries the local before/after lines. The conductor copies the CI `dashboard-build`
   `initial JS:` line into the spec's Result.

## Risks

- **A module dropped that no test sees.** The guard covers source shape, and the e2e flows
  cover behaviour on the real build. Vitest cannot see this either way: it does not
  tree-shake. If a flow goes red, add the module to the list. Never weaken the guard.
- **More requests on first load** (37 files, 36 preloads, against 21 and 20). The bytes
  drop, but the nightly Lighthouse performance floor (0.95) could move either way. It is
  not a merge gate. If the first nightly after deploy reads lower, record it, and the
  conductor decides between reverting and a chunk-merging follow-up. No floor is lowered.
- **`package.json` is shared.** No dependency changes here, but another unit editing the
  same file conflicts textually. The merge in step 8 settles it.
- **Rolldown semantics change on a Vite bump.** The guard and `validation-i18n.spec.ts`
  would show it.

## Verification

Steps 2-3: guard red, then green, then each mutation red. Step 4: the build passes, with the
before/after initial JS lines and the four comparisons. Step 6: `validation-i18n` red without
`zod.ts` and green with it. Step 7: the e2e suite green on CI's real build. Step 8: the full
gate rc=0, gitleaks clean, and no floor touched. D9: after the staging deploy, an agent
Playwright pass (`dec-d9-substitute`) loads `/login` and `/schedule` in English and Arabic,
and an empty Arabic login shows Arabic errors.
