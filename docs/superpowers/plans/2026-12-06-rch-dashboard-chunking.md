---
spec: docs/superpowers/specs/2026-12-06-rch-dashboard-chunking-design.md
status: approved
---

- `R=/home/abdulkhalek/Projects/kaleem-worktrees`
- Dashboard worktree: `WT=${R}/dashboard-rch-dashboard-chunking`, branch
  `feat/rch-dashboard-chunking`.
- Meta worktree: `${R}/meta-rch-dashboard-chunking`, which holds this spec and plan and the
  doc line in step 6.
- No migration, no `ci.yml` change, no floor edit, and no budget constant change.
- Node 22 for every build. The gate forces it. For a bare build, put
  `/home/abdulkhalek/.nvm/versions/node/v22.19.0/bin` first on `PATH`.
- Memory is tight. Run one build or gate at a time, through `_tools` where a script exists,
  and never run vitest uncapped.
- Chunk listing used below, called `LIST`:
  `stat -c '%s %n' dist/assets/*.js | sort -rn` followed by
  `node scripts/check-bundle-budget.mjs`.

## Steps

1. [ ] **Worktree on the unmerged base.**

   ```bash
   git -C /home/abdulkhalek/Projects/kaleem/dashboard worktree add -b feat/rch-dashboard-chunking "${R}/dashboard-rch-dashboard-chunking" fix/ci-scanner-drift
   git -C "${WT}" merge --no-ff feat/rch-dashboard-side-effects
   ```

   Both are local branches. Resolve any `package.json` conflict by keeping both changes: the
   `sideEffects` field and the upgraded deps. The lockfile must stay the scanner-drift one,
   since side-effects has no lockfile change. Then run
   `(cd "${WT}" && pnpm install --frozen-lockfile)`.

2. [ ] **Before line on 8.1.7.** Run `pnpm exec vite build`, then `LIST`. Record every chunk
   and the `initial JS:` line. This is the ungrouped 8.1.7 baseline the spec's 2,000-byte
   tolerance is measured against.

3. [ ] **Red on 8.4.1 (the failing test).** Run `npx -y pnpm@10.28.0 add -D vite@^8.4.1`,
   then `pnpm build`. Expect `check-bundle-budget` to exit 1 with `BUDGET EXCEEDED: chunk
   index-… over the 500000 byte single-chunk budget` (the conductor saw 566,785). Record
   `LIST`. Keep this lockfile aside, then put back the 8.1.7 `package.json` and lockfile with
   `git checkout -- package.json pnpm-lock.yaml` and run `pnpm install --frozen-lockfile`.

4. [ ] **Groups on 8.1.7.** Add the spec's
   `build.rolldownOptions.output.codeSplitting.groups` to `vite.config.ts`:
   - groups `react`, `tanstack` and `i18n`, in that priority order;
   - `node_modules[\\/]` path regexes only;
   - a comment on why the split is explicit.

   Before writing the regexes, check which `@tanstack/*` packages the initial graph really
   loads (`dist/index.html`'s preloads from step 2). `pnpm build` must pass. Run `LIST`:
   - every chunk is under 500,000 bytes;
   - initial JS is no more than 2,000 bytes above step 2;
   - a `register-*.js` chunk still exists, and no group chunk holds route or catalogue code
     (grep the group chunks for a register-page string and a catalogue key).

   Set each group's `maxSize` from the measured sizes. Commit:
   `build(dashboard): make the vendor chunk split explicit`.

5. [ ] **Green on 8.4.1, then unpin.** Re-apply step 3's dependency change on top of step 4,
   then run `pnpm build` and `LIST`. Both budgets must hold. Mutation check: delete the
   `codeSplitting` block, and the build goes red as in step 3. Restore it. Confirm that
   `pnpm install --frozen-lockfile` passes with the pnpm 10.28.0 lockfile. Update the
   comment above `INITIAL_JS_BUDGET` with the measured line, leaving the constant as it is.
   Commit: `fix(deps): upgrade vite to 8.4.1 under the explicit chunk split`.
   **If 8.4.1 cannot hold both budgets** with groups that follow the spec's rule, do not
   commit the bump. Vite stays at 8.1.7, step 4 lands alone, and the 8.4.1 `LIST` goes in
   the hand-back.

6. [ ] **Doc line (meta).** Add one sentence to the bundle-budget paragraph of
   `docs/architecture/design-system.md`: the vendor split is explicit in `vite.config.ts`
   (`codeSplitting` groups), so a bundler upgrade cannot fold shared code into the entry, and
   a group may only capture third-party code the entry already loads. Commit it in the meta
   worktree.

7. [ ] **Full gate.** Run `"${R}/_tools/dashboard-gate.sh" "${WT}"`: frozen install, tsc,
   lint, `test:coverage --maxWorkers=6`, build and the built-CSS check. It must be green.
   `side-effects.test.ts` stays green, because the config does not touch `sideEffects`.

8. [ ] **e2e (optional locally; CI is the authority).** Run this only if an e2e slot is
   free and MemAvailable is above 6 GiB: `chunk-reload.spec.ts`, `pwa.spec.ts`,
   `validation-i18n.spec.ts` and `arabic-sweep.spec.ts` against the step-5 build (runbook
   section 2, e2e slot). Otherwise say in the hand-back that only CI ran them.

9. [ ] **Hand-back.** Fetch, then run `git -C "${WT}" merge origin/main` (merge, never
   rebase). Rebuild and run `LIST` once more. Run gitleaks over the range
   (`_tools/gitleaks-range.sh`). Report:
   - every chunk size and the `initial JS:` line for 8.1.7 ungrouped, 8.4.1 ungrouped (red),
     8.1.7 grouped and 8.4.1 grouped;
   - the final Vite version;
   - which e2e flows ran where.

## e2e (D3)

No new flow, because nothing a user sees changes. The flows that cover what this could
break are named in step 8 and in the spec's test plan:
- the lazy `register-*.js` chunk and the reload guard;
- the worker precaching the new file set;
- the zod error map after the module order moves;
- the Arabic sweep.

## Risks

- **A group captures lazy-only code.** Initial JS rises. The 2,000-byte tolerance in step 4
  catches it. The fix is to narrow the regex, never to raise the budget.
- **Execution order or circular chunks.** Rolldown's `includeDependenciesRecursively`
  defaults to true, which keeps a captured module's dependencies with it. Keep that default.
  `validation-i18n.spec.ts` covers the one order-sensitive load-time module (`src/lib/zod.ts`).
- **The option shape changes in a later Rolldown.** `codeSplitting` is the current,
  non-deprecated name in both 1.1.8 and 1.3.4. `tsc` in `pnpm build` type-checks the config
  against whichever version is installed.
- **8.4.1 brings other changes.** Its other changes are covered by the full gate and CI's
  e2e. If CI goes red on something unrelated to chunking, drop the bump (step 5's fallback)
  rather than widen the unit.
- **The base branches change or land first.** Take `origin/main` by merge at hand-back. If
  either base branch was amended after step 1, merge it again before the hand-back.

## Verification

- Steps 2-5: `LIST` output for each build, with the budget script's exit code.
- Step 5: the mutation red.
- Step 7: the full gate.
- Step 8, or CI: the e2e flows.
