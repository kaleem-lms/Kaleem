---
spec: docs/superpowers/specs/2026-12-17-inf-brand-dashboard-design.md
status: done
---

This plan does not repeat the shipped build (`2026-12-15-inf-brand-dashboard.md`). It covers
what that build left undone: the owed e2e mutation checks and the docs close-out.

Worktrees (runbook section 1):

- Dashboard: the existing `/home/abdulkhalek/Projects/kaleem-worktrees/dashboard-inf-brand-dashboard`
  on `feat/inf-brand-dashboard` (`647d00a`, already in `main`). Bring it up to date with
  `git merge --ff-only origin/main`, then `pnpm install --frozen-lockfile`.
- Backend: a detached, read-only worktree at backend `origin/main` (runbook section 1, `--detach`
  form), `/home/abdulkhalek/Projects/kaleem-worktrees/backend-inf-brand-dashboard`. It only serves
  the API.

Before each step, check `git branch --show-current`.

## Steps

1. [x] **Local e2e stack (one slot, runbook section 2).** Copy
   `_ops/e2e-adm-overview.sh` to `_ops/e2e-inf-brand-dashboard.sh` and change four things:
   - container prefix `ibd-e2e-*`;
   - ports API 8051 and APP 4251, which no other running script uses (check with `docker ps`);
   - `BE` and `DB` pointing at the two worktrees above;
   - `IMG` set to the `kaleem-gate:<hash>` that `_tools/backend-gate.sh` computes for the backend
     worktree.

   The script serves `dist/` through the shipped `nginx.conf` in `nginx:alpine`, as CI does, and
   seeds with `seed_e2e_all`, which includes the `student` the topbar flows sign in as. Use at most
   one slot at a time, because of the memory cap in the conductor crash-recovery note.

2. [x] **Positive control.** On the unmutated tree, run:

   ```
   CI=1 E2E_APP_URL=http://app.kaleem.localhost:4251 pnpm exec playwright test e2e/wordmark.spec.ts e2e/manifest.spec.ts
   ```

   It must pass 9 of 9: 5 wordmark flows and 4 manifest flows. If any fail here, stop and diagnose
   the stack first; a mutation result on a red baseline means nothing.

3. [x] **Mutation checks M-a to M-d (spec table).** For each one:
   - edit the file;
   - run `pnpm build`, then restart the nginx container (`docker restart ibd-e2e-dash`): the build wipes the `env.js` the entrypoint wrote into the bind-mounted `dist/`, so without the restart every page renders blank;
   - run the same two files;
   - record the failing test and its assertion line;
   - revert with `git checkout -- <file>`, rebuild, and run step 2 again green.

   The tree must be clean (`git status --porcelain` empty) between mutations. For M-d, the build
   copies `public/` into `dist/`, so delete the file from `public/` and rebuild. The nginx
   `=404`/fallback behaviour then decides the status, and the test reads status, type and bytes.

4. [x] **Only if a mutation stayed green: strengthen the test.** (Not needed: all four went red.) TDD in the dashboard worktree:
   - Write the stronger assertion first, and show it red on the mutated build.
   - Revert the mutation and show it green.
   - Run the focused e2e again, then the full dashboard gate (`_tools/dashboard-gate.sh <wt>`).
   - Commit with an explicit path: `test(e2e): <what the mark check now catches>`.

   A second green on the same mutation means escalate. Most likely candidate: M-c, if the header's
   inherited text colour happens to equal `primary-text` in a theme. The fix then is to set a
   different `color` on the mark's parent inside the test before reading `fill`.

5. [x] **Docs close-out (meta worktree, this branch).**
   - `CLAUDE.md` D3 row `dashboard` brand mark (inf-brand-dashboard): replace the sentence
     "**Written and type-checked but NOT run, and not mutation-checked, locally** ... owed to it."
     with the CI first run (meta PR #375, run 49638936268) and the four mutation results.
   - `2026-12-15-inf-brand-dashboard-design.md`: `status: shipped`, `closed: <date>`.
   - Both 2026-12-15 and 2026-12-17 plans: `status: done`.
   - This spec: `status: shipped`, `closed: <date>`.
   - One line in the week's journal.
   - Commit with explicit paths: `docs(brand): close inf-brand-dashboard with its e2e mutation checks`.

6. [x] **Tear down and hand back.**
   - Run `_ops/e2e-inf-brand-dashboard.sh down` and remove the detached backend worktree.
   - If step 4 committed, run the section 3 checks (`gitleaks-range.sh`, floor grep, clean tree).
   - Write a hand-back block. `needs: none`. If there was no dashboard commit, the conductor lands
     only the meta docs PR.

## Files touched

- Meta: `CLAUDE.md` (one D3 row), the two 2026-12-15 brand-dashboard docs (front matter), this spec
  and plan, `docs/superpowers/journal/2026-W51.md`.
- Dashboard: none, unless step 4 runs. Then only `e2e/wordmark.spec.ts` or `e2e/manifest.spec.ts`.
- No migrations. No dependency change. No floor.

## Gates

- e2e: steps 2 and 3, local, one slot. CI is the authority for anything committed.
- `_tools/dashboard-gate.sh` full gate: only if step 4 commits.
- `_tools/gitleaks-range.sh` on any repo with new commits.

## Risks

- **The local stack does not come up.** Examples: the gate image is missing for the backend hash,
  or a port is taken. Fallback: build the image as `backend-gate.sh` reports, or pick free ports.
  Do not run mutations through CI. That would mean pushing deliberately broken branches, which
  agents cannot do.
- **M-c is vacuous.** See step 4.
- **The seeded `student`'s Home changes under a later unit**, and the 640px overflow assertion fails
  on the baseline. That is a real reflow regression, not this unit's. Report it, and do not widen
  the check.
- **Memory pressure** from parallel units. Use one e2e slot, and kill preview and nginx by
  container name or PID only.

## Verification

- Step 2 green 9 of 9, each of M-a to M-d red on its named assertion, and green after each revert.
  Quote all of these in the hand-back.
- The D3 row no longer says "not run" or "not mutation-checked".
- The unit's specs and plans are closed.
