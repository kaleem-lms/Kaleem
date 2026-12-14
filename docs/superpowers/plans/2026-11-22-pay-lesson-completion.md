---
spec: docs/superpowers/specs/2026-11-22-pay-lesson-completion-design.md
status: in-progress
---

Paths use `R=/home/abdulkhalek/Projects/kaleem-worktrees`. Worktrees:
`${R}/dashboard-pay-lesson-completion` and `${R}/backend-pay-lesson-completion`, both on
`feat/pay-lesson-completion` (runbook §1). Gates run only through `${R}/_tools/*.sh`. No
floor edits, no migrations, no ADR.

## Steps

0. [x] **Branches.**
   - Create both worktrees from `origin/main`.
   - In each repo, merge the local `feat/sched-teacher-no-show`, then `feat/ana-foundation`.
     Merge, never rebase. Resolve `routeTree.gen.ts` by regenerating it, and the locales by
     key union.
   - Run the focused gates on `features/booking`, `features/home` and the absence tests to
     prove the merge.

1. [x] **Schema and API: tests first.**
   - `schemas.test.ts`: `may_complete` and `outcome` parse, including all three outcomes and
     null; a payload with no `may_complete` is rejected.
   - `api.test.ts`: `markStudentAbsent(3)` posts `scheduling/sessions/3/no-show/`, and
     `sessionsToClose()` gets `scheduling/sessions/to-close/`.
   - Then the code in `schemas.ts` and `api.ts`.
   - Update every `Session` fixture the type change breaks, for example the tests listed by
     `grep -rl "may_join" src`.

2. [x] **Queries: tests first.** In `queries.test.tsx`:
   - `useSessionsToClose({ enabled: false })` never calls the API.
   - `useMarkStudentAbsent` and `useCompleteSession` invalidate `["sessions"]` and
     `["to-close"]` both on success and on a rejected call. Use a plain async function for
     the rejection, not `mockRejectedValue`, which vitest always marks as handled.
   - Then `queries.ts` and the exports in `index.ts`, with `index.test.ts` extended.

3. [x] **`closeout` catalogue.**
   - Add `locales/{en,ar}/closeout.json` and register the namespace in `FEATURE_CATALOGUES`.
   - The loaders in `routes/_authed/schedule.tsx` and `routes/_authed/index.tsx` both await
     `loadNamespace("closeout")`.
   - Add the outcome chip keys (`outcomeHeld`, `outcomeStudentAbsent`,
     `outcomeTeacherAbsent`) to `booking.json` for en and ar.
   - Tests: the existing catalogue parity and no-static-import tests, plus the route loader
     tests (`schedule.test.tsx`, `index.test.tsx`).

4. [x] **`CloseOutControl`: tests first.** `CloseOutControl.test.tsx` covers:
   - `may_complete` false renders nothing, while the same fixture set to true renders both
     buttons.
   - The accessible names include the subject and date.
   - Delivered, then Confirm, posts `complete/`. Student absent, then Confirm, posts
     `no-show/`. Dismissing posts nothing.
   - A 409 shows `conflict` copy inside the dialog, and the dialog stays open.
   - A 500 shows the generic copy.
   - A reopened dialog shows no stale error.
   - `onClosed` fires once on success.
   - Then the component. Use `AlertDialog`, the `md` Button and tokens only.

5. [x] **`ToCloseList`: tests first.** `ToCloseList.test.tsx` covers:
   - The skeleton, the error alert, and nothing rendered when the list is empty.
   - The server's order is kept.
   - With `endedOnly`, a running session (end after now) is hidden and an ended one is
     shown.
   - The polite status after a close.
   - Then the component, plus `hasScheduledEnd` in `SessionList.tsx` with its own unit test
     at the boundary instant.

6. [x] **`SessionCard` and `SchedulePage`: tests first.**
   - `SessionCard.test.tsx`:
     - The control appears on a started card with `may_complete`.
     - There is no control on a future card, a cancelled card, a past card, or when the flag
       is false.
     - The teacher sees the outcome chips: Delivered, Student absent, Teacher absent, and
       Completed when the outcome is null. A parent sees Completed on the same row.
   - `schedule.test.tsx`:
     - A teacher, and a teacher-and-parent, get the To close list and its request.
     - A student or a parent gets neither, checked by asserting no request was made.
   - Then the code.

7. [x] **Home Panel: tests first.**
   - `index.test.tsx`: a teacher's Teaching section renders the To close rows, including a
     running one. A parent-only person makes no to-close request.
   - Then set the `Panel` on the teacher entry in `features/home/sections.ts`.

8. [x] **Backend e2e seed: tests first.**
   - `seed_e2e.py` gains the three `e2e.closeout.*` accounts, with the parent linked to the
     student, and `identity/tests/test_seed_e2e.py` is extended.
   - The new `scheduling/management/commands/seed_e2e_close_out.py` follows the
     `seed_e2e_assessment_lessons` pattern:
     - it refuses to run unless DEBUG;
     - it grants a dev subscription, accepts the match, claims a slot and repositions the
       four generated sessions;
     - it cancels `cancelled` through `booking.cancel_session` while that session is still
       in the future;
     - it uses an availability window that no other seed uses. Check this against every
       seed in `config/e2e_seeds.txt`.
   - Append one line to `config/e2e_seeds.txt`.
   - `test_seed_e2e_close_out.py` asserts each state, and that a second run converges. The
     manifest test is `platform/tests/test_seed_e2e_all.py`.

9. [x] **e2e.**
   - Add `e2e/accounts/close-out.ts` and register it in `e2e/fixtures.ts`.
   - Add `e2e/close-out.spec.ts` with the spec's flows. Each negative is paired with a
     positive on the same locator. Writes are retry-safe: if the button has gone, assert
     the chip instead.
   - The signed-in check for each account fails loudly on a drifted email.
   - Run in an e2e port slot (runbook §2) if one is free. CI is the authority.

10. [x] **Docs (meta worktree).**
    - Add the CLAUDE.md D3 row "`scheduling` — close-out", stating exactly what is covered.
    - Add a `docs/architecture/scheduling.md` note on the dashboard close-out surface.
    - Mark the spec `in-progress`.

11. [x] **Freshness and hand-back.**
    - Merge `origin/main` into both branches (merge, never rebase).
    - Run the full `dashboard-gate.sh` and `backend-gate.sh`, and
      `gitleaks-range.sh` over `origin/main..feat/pay-lesson-completion`.
    - Commit with explicit paths, `PIP_CONFIG_FILE=/dev/null` and Conventional Commits.

## Risks

- **The merged local branches move before landing.** `sched-teacher-no-show` and
  `ana-foundation` may land with changes. Step 11's `origin/main` merge takes their landed
  form. If either is still unlanded at hand-back, report it, because this unit's merge must
  come after both.

- **The e2e timing window.** `deliver` and `absent` end 40–50 minutes after seeding. A local
  database seeded earlier than that shows them as ended; reseed it first. The CI suite runs
  in minutes.

- **Clock skew.** The client's `endedOnly` instant and the server's `ends_at >= now` can
  disagree by the skew. The cost is a duplicate row or a missing row for seconds, never a
  wrong write, because the server re-checks the window.

- **The shared seed file.** `seed_e2e.py` and `config/e2e_seeds.txt` are appended by many
  units. Keep both lines when merging, in dependency order.

- **The bundle.** New code is lazy. If `check-bundle-budget.mjs` reports initial-JS growth
  beyond +3,000 bytes, a static import has leaked into the shell: find it and fix it. Never
  raise the budget.

- **Low memory.** Use only the capped vitest in `_tools`. Never delete a worktree while a
  gate is running in it.

## Verification

- Each step's named tests fail first and then pass. Every guard is mutation-checked:
  - remove the `may_complete` check;
  - remove the `to-close` invalidation;
  - remove the `endedOnly` filter;
  - remove the teacher-profile gate;
  - remove the teacher-only chip rule.

  Each removal must turn a test red. Restore the code after each one.

- The full dashboard and backend gates are green. The coverage floors are untouched; the
  conductor sets them from CI.

- `e2e/close-out.spec.ts` is green in CI, and its name appears in the e2e log.
- The D9 click-through is done on staging by the conductor's agent: pool accounts from
  `hg-staging-accounts`, both themes, Arabic RTL, 320px. Arabic copy goes to the
  `hg-arabic-review` batch.
