---
spec: docs/superpowers/specs/2026-11-22-lb-recurring-dst-anchoring-design.md
status: draft
---

# Plan: lb-recurring-dst-anchoring (Part A)

Part A is under a day. Part B has no steps until the owner answers Q1 and Q2 in the spec.

- `R` = `/home/abdulkhalek/Projects/kaleem-worktrees`. Worktrees per runbook §1, all on
  `feat/lb-recurring-dst-anchoring`:
  - `${R}/dashboard-lb-recurring-dst-anchoring`: the fix, its tests and the e2e flow.
  - `${R}/backend-lb-recurring-dst-anchoring`: one docstring.
  - `${R}/meta-lb-recurring-dst-anchoring`: ADR and docs.
- No migration, no dependency, no env var, no locale key and no route. No floor edit
  (dec-floor-ownership). Nothing security-sensitive, so no private file.
- The ADR number is allocated by the conductor (programme step 0). It is written `ADR-NNNN`
  below.

## Files

| File | Change |
| --- | --- |
| `dashboard/src/features/booking/weekly-time.ts` (+ `.test.ts`) | new: `nextWeeklyOccurrence` |
| `dashboard/src/features/booking/components/ClaimSlotCard.tsx` (+ test) | `formatSlot` uses it, and the anchor constant goes |
| `dashboard/e2e/weekly-time-dst.spec.ts` | new: one flow |
| `backend/kaleem/scheduling/tests/test_dst_characterization.py` | module docstring only |
| `docs/adr/NNNN-recurring-lessons-anchored-in-utc.md` | new |
| `docs/architecture/scheduling.md` | "Two clocks": decided by ADR-NNNN, and how the dashboard labels a weekly time |
| `ISSUES.md` | the `ClaimSlotCard.formatSlot` entry marked FIXED |
| `CLAUDE.md` D3 e2e table | add a row for the new flow, scoped like its neighbours |

## Steps

1. [ ] **Helper, test first.** Write `weekly-time.test.ts`, then run
   `"${R}/_tools/dashboard-gate.sh" "${WT}" src/features/booking/weekly-time.test.ts`.
   It goes red because the module does not exist. Cases, all with a `now` passed in:
   - `(0, "11:00:00")` from Wed 2026-07-01T12:00Z gives Sat 2026-07-04T11:00Z (Saturday-0).
   - From Sat 2026-07-04T10:59Z: the same day. Exactly 11:00Z: the same day. 11:01Z: 2026-07-11.
   - `(6, "23:30")` from Fri 2026-07-03T23:45Z gives Fri 2026-07-10T23:30Z (no seconds, late UTC).
   Then implement it. Mutation: map weekday 0 to JS day 0 and see red.
2. [ ] **Card, test first.** In `ClaimSlotCard.test.tsx`, add a `describe` that sets
   `process.env.TZ = "Europe/London"` and `vi.useFakeTimers({ toFake: ["Date"] })`, and
   restores both in `afterEach`, as `src/lib/wall-time.test.ts` does. First assert
   `Intl.DateTimeFormat().resolvedOptions().timeZone === "Europe/London"`, so a TZ that did
   not apply cannot pass. Cases:
   - frozen 2026-07-01T12:00Z: the active description, and the end button's accessible name,
     contain `Intl.DateTimeFormat("en", {weekday:"long", hour:"numeric", minute:"2-digit",
     timeZone:"Europe/London"})` of the next occurrence. With the fixture slot (Sat 10:00Z),
     that is 11:00 AM.
   - frozen 2026-12-02T12:00Z: the same check gives 10:00 AM. Assert that the two strings
     differ.
   - `next_session_at` set to a rebooked Tuesday instant: the label is unchanged.
   Red against the current `formatSlot` (July case). Replace `formatSlot`'s body with
   `nextWeeklyOccurrence(slot.weekday, slot.start_time, new Date())`, remove
   `KALEEM_WEEK_ANCHOR_UTC`, and rewrite its comment to say why `next_session_at` is not
   used (spec). Mutation: put the anchor back, and the July case goes red.
3. [ ] **e2e, `e2e/weekly-time-dst.spec.ts`.** Follow the spec's test plan. Use the pattern
   in `e2e/timezone.spec.ts`: `browser.newContext({ timezoneId: "Europe/London", locale:
   "en-US" })`, `login(page, "booked")`, then `page.clock.setFixedTime(...)` before
   `page.goto("/schedule")`. Capture `GET .../scheduling/slots/` for `weekday`/`start_time`.
   Compute the next occurrence and the expected label in-page (`page.evaluate`, explicit
   `timeZone`). Assert the "Your weekly time" card's text in July 2026, then the same after
   setting December 2026 and reloading. Assert that the two differ. Positive controls: the
   resolved zone, and an in-page `Date.now()` equal to the frozen instant. Mutation: run the
   flow against a build with step 2 reverted. July goes red. Record the failing line for the
   hand-back. Local run in an e2e port slot (runbook §2) is optional, and CI is the authority.
4. [ ] **Backend docstring.** In `test_dst_characterization.py`, replace "evidence for the
   owner decision ... not a statement of what is right" and the "expected to flip" sentence
   with: the decided behaviour (ADR-NNNN, UTC anchoring), and these assertions are its
   regression guard. Change no code. Run
   `"${R}/_tools/backend-gate.sh" "${WT}" kaleem/scheduling/tests/test_dst_characterization.py`.
   All 19 cases must pass.
5. [ ] **Meta docs.** Write the ADR: context (the spike's measurements), the decision (UTC,
   owner 2026-11-22), consequences (local hour shifts in the weeks zones disagree; a booked
   lesson can sit outside declared hours until the next switch; claims checked per reference
   week; no migration), and alternatives (teacher-local, recommended by the spike and not
   taken; student-local). Update the arch doc "Two clocks" paragraph, the ISSUES entry and
   the D3 row.
6. [ ] **Gates and hand-back.** Full `dashboard-gate.sh` (heavy slot, Node 22). Full
   `backend-gate.sh`. `gitleaks-range.sh` over each repo's `origin/main..feat/...`. Commit
   with explicit paths, `PIP_CONFIG_FILE=/dev/null`, and Conventional Commits
   (`fix(booking): ...`, `test(scheduling): ...`, `docs: ...`). Right before hand-back,
   `git merge origin/main` (never rebase) in each submodule worktree and `origin/master` in
   meta, then re-run the focused tests.

## Risks

- **TZ leaking between vitest tests.** If `process.env.TZ` is not restored, later suites run
  in London. Restore it in `afterEach`, not at the end of the test body.
- **ICU spacing.** Newer ICU puts U+202F before "AM"/"PM". Never type an expected time by
  hand. Always compute it with `Intl`, in the same runtime as the code under test.
- **Playwright clock and sign-in.** Freeze the clock only after `login`, so the sign-in
  request and the CSRF handling run on real time. If `setFixedTime` turns out to disturb
  React Query or the shell, fall back to `page.clock.install({ time })` plus `pauseAt`, and
  say in the hand-back which one held.
- **The `booked` fixture changes.** If a later unit ends or moves the seeded slot, the flow
  reads its time from the API response rather than a constant. It fails on a missing card
  instead of passing vacuously.
- **Part B grows.** If the owner answers yes to Q1 or Q2, stop after Part A lands. Amend the
  spec first, then return it for owner approval.

## Verification

- Each new test has been seen red: the helper's and the card's against the bug or a
  mutation, and the e2e against a build with step 2 reverted.
- Full dashboard and backend gates rc=0, with no floor touched. The bundle grows by less than
  3,000 bytes.
- CI's e2e job runs the new flow green. The D3 row says exactly what it does and does not
  prove.
- Manual check (D9): on staging, with the browser zone set to London and the system date set
  to July, the weekly-time card and the Schedule page show the same hour.
