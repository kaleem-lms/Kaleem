---
spec: docs/superpowers/specs/2026-12-15-inf-brand-release-deploy-design.md
status: draft
---

Paths: `K=/home/abdulkhalek/Projects/kaleem`, `R=/home/abdulkhalek/Projects/kaleem-worktrees`,
`MW=${R}/meta-inf-brand-release-deploy`. No code is written, so there is no failing test to write
first (D3): every test this release relies on already exists on the consumer branches, and this
meta PR's CI is their proof. No migration, no env var, no `ship.sh` change.

## Steps

1. [ ] **Meta branch.** In `${MW}` (branch `feat/inf-brand-release-deploy` off `origin/master`
   `0569edd`): `git merge --no-ff feat/inf-brand-dashboard` (head `f7e801b`), then
   `git merge --no-ff feat/inf-brand-marketing` (head `78e08ad`). Both already contain
   `origin/master`, and `git merge-tree` showed no conflict between them.
2. [ ] **D3 rows.** Add the two rows from `${R}/_ops/inf-brand-dashboard-d3.txt` and
   `${R}/_ops/inf-brand-marketing-d3.txt` to CLAUDE.md's D3 table, right after the
   `tokens` — brand mark assets row. Change the marketing row's last sentence only to say the
   staging click-through is this unit's M4; leave the dashboard row's "CI is the first run" as is
   until CI has run.
3. [ ] **Journal.** Append to `docs/superpowers/journal/2026-W51.md` under `## 2026-12-15` the two
   `JOURNAL:` lines from those files plus one line for this unit (the landing shape, and the
   room-route test found local-only).
4. [ ] **ISSUES.md.** Extend the room-route entry (added by `inf-brand-dashboard`): local-only;
   it passed 22 of 22 in CI run 49509875920 (`dashboard-lint`) on the same tree. Do not fix it (D10).
5. [ ] **Consumer branches named for the land script.** `_tools/land-unit.sh` expects
   `feat/<unitId>` in every repo:
   - `git -C ${R}/dashboard-inf-brand-dashboard fetch origin main`, then
     `git -C ${K}/dashboard branch feat/inf-brand-release-deploy 647d00a`, and a worktree
     `${R}/dashboard-inf-brand-release-deploy` on it; `git merge --no-edit origin/main` (a merge,
     never a rebase; a no-op if main has not moved).
   - The same for marketing from `044225d` into `${R}/marketing-inf-brand-release-deploy`.
   - If either merge brings in new commits, re-run that repo's full gate (below). Do not push.
6. [ ] **Gates on what changed here.** `${R}/_tools/gitleaks-range.sh ${MW} origin/master..HEAD`
   must end `CLEAN`. If step 5 moved a consumer, run that repo's full gate:
   `${R}/_tools/dashboard-gate.sh ${R}/dashboard-inf-brand-release-deploy` (heavy slot) or
   `${R}/_tools/marketing-gate.sh ${R}/marketing-inf-brand-release-deploy ${MW}`. Never pnpm,
   vitest or playwright directly. The known room-route failure is expected locally and is not a
   regression.
7. [ ] **Commit** in `${MW}` with explicit paths (`CLAUDE.md`, `ISSUES.md`, the journal),
   `PIP_CONFIG_FILE=/dev/null`, `docs(brand): D3 rows and journal for the brand release`.
8. [ ] **Tokens gitlink.** `_tools/land-unit.sh` pins only the repos it is given, and tokens has no
   branch to land (merged and tagged). So pin it here:
   `git -C ${K}/tokens merge-base --is-ancestor 2a78fb05 3df18bf` (verified), then
   `git -C ${MW} update-index --cacheinfo 160000,3df18bfa0838ce8ac6527822764df4330e4369c7,tokens`
   and commit `chore: pin tokens v0.3.0 for inf-brand-release-deploy`. `git diff --cached` must
   show one `Subproject commit` line. This branch is red under G3 until the consumers are pinned
   too, which is why it is never pushed alone.
9. [ ] **Hand back** the landing shape from the spec's table, with the two consumer branch heads
   and the meta head. The conductor runs `land-unit.sh inf-brand-release-deploy ...` with
   `dashboard:` and `marketing:` only; it pushes both branches, pins them in this meta branch with
   its ancestry guard, and opens the one meta PR.

## e2e (D3)

No new flow: the release adds none. This PR's CI is the first run of the dashboard's
`e2e/wordmark.spec.ts` (5 flows) and the new `manifest.spec.ts` flow, and runs marketing's
`e2e/brand.spec.ts` (3 flows). The conductor reads both shard logs for `wordmark.spec.ts` and the
`marketing-build` log for `brand.spec.ts`. The three dashboard mutation checks the builder owed
(`sm:block` to `md:block`, `text-primary-text` removed, `public/favicon.svg` deleted) stay owed to
CI, as its D3 row says. Budget: adds about 6 s to marketing and well under a minute to the shards.

## Risks

- **`wordmark.spec.ts` fails on its first run.** It was type-checked, never run. A fix belongs to
  `inf-brand-dashboard`'s scope: fix on the dashboard branch, re-gate, re-pin. If it fails twice
  for a reason outside that scope, escalate.
- **G3 red.** Only if a pin and the gitlink disagree; all three are verified to agree. The CI step
  fetches tokens tags first, so `v0.3.0` resolves.
- **Consumer main moves during the slot.** Freeze consumer merges for the slot (serialization
  rule); otherwise re-merge `origin/main` and re-prove.
- **Rollback.** Revert the meta merge, revert both submodule merge commits on `main`, re-pin
  tokens to `2a78fb0`. Revert all three together, or G3 goes red on master.

## Verification

Per step: `git log --oneline origin/master..HEAD` in `${MW}` shows the two docs merges and one
docs commit; `git diff origin/master --stat` touches only docs, CLAUDE.md, ISSUES.md and the
journal before the conductor's pin commit. The whole: the meta PR's CI all green with
`record-verified-tree` success, then the spec's M1 to M5 on staging after `deploy-staging`.
