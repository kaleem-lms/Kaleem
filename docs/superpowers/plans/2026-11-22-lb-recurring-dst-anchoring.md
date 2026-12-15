---
spec: docs/superpowers/specs/2026-11-22-lb-recurring-dst-anchoring-design.md
status: draft
---

# Plan: lb-recurring-dst-anchoring

About two days. Part A (steps 1 to 4) lands first in each branch. Part B (steps 5 to 9)
follows on the same branches. The beat entry is a **separate follow-up PR** (step 11); it
landed 2026-12-15 (meta #366), so `send_clock_change_notices` now runs daily at 05:37 UTC.

- `R` = `/home/abdulkhalek/Projects/kaleem-worktrees`. Worktrees per runbook §1, all on
  `feat/lb-recurring-dst-anchoring`:
  - `${R}/backend-lb-recurring-dst-anchoring`
  - `${R}/dashboard-lb-recurring-dst-anchoring`
  - `${R}/meta-lb-recurring-dst-anchoring` (exists)
- **Dependencies first (step 0).** Merge the local, unlanded branches, never rebase:
  - backend: `git merge feat/ntf-inapp-feed`, then `git merge feat/ntf-email-foundation`
  - dashboard: `git merge feat/ntf-inapp-feed`

  Right before hand-back, `git merge origin/main` in each. Whichever ntf branch has landed
  by then resolves to a no-op.
- No migration, no dependency, no env var, no route, no endpoint, no beat entry. No floor
  edit (dec-floor-ownership). Nothing security-sensitive, so no private file.
- ADR number: **ADR-0071** (allocated by the conductor).

## Files

| File | Change |
| --- | --- |
| `dashboard/src/features/booking/weekly-time.ts` (+ `.test.ts`) | new: `nextWeeklyOccurrence`, `upcomingClockChange` |
| `dashboard/src/features/booking/components/ClaimSlotCard.tsx` (+ test) | label from the next occurrence; the notice `Alert` |
| `dashboard/src/locales/{en,ar}/booking.json` | `clockChangeNotice` |
| `dashboard/e2e/weekly-time-dst.spec.ts` | new: two flows |
| `backend/kaleem/scheduling/clock_change.py` | new: detection, kinds, `send_clock_change_notices` |
| `backend/kaleem/scheduling/tasks.py` | `send_clock_change_notices` task (no beat entry) |
| `backend/kaleem/scheduling/apps.py` | `clock_change.register_kinds()` in `ready()` |
| `backend/kaleem/scheduling/templates/notifications/email/kinds/scheduling.{clock_change,lesson_outside_hours}.{txt,html}` | new email bodies |
| `backend/kaleem/scheduling/locale/ar/LC_MESSAGES/django.po` | two titles, two bodies (Arabic drafted, for hg-arabic-review) |
| `backend/kaleem/scheduling/tests/test_clock_change.py` | new |
| `backend/kaleem/scheduling/tests/test_dst_characterization.py` | module docstring only |
| `docs/adr/0071-recurring-lessons-anchored-in-utc.md` | new |
| `docs/architecture/scheduling.md` | "Two clocks": ADR-0071, the label, the two warnings |
| `ISSUES.md` | the `ClaimSlotCard.formatSlot` entry marked FIXED |
| `CLAUDE.md` D3 e2e table | a row for `weekly-time-dst`, scoped like its neighbours |

`booking.py` is not edited (shared file). `clock_change.py` imports `booking._occurrences`
and `booking.SESSION_DURATION_MINUTES`.

## Steps

0. [ ] Create the two submodule worktrees (runbook §1) and do the dependency merges above.
   Run `pnpm install --frozen-lockfile` in the dashboard worktree. Then run
   `"${R}/_tools/backend-gate.sh" "${WT}" kaleem/notifications` green, so that any
   merge-conflict damage shows up before anything else is written.

### Part A

1. [ ] **`nextWeeklyOccurrence`, test first** (`weekly-time.test.ts`, red because the module
   is missing). Each call passes in `now`:
   - `(0, "11:00:00")` from Wed 2026-07-01T12:00Z gives Sat 2026-07-04T11:00Z.
   - From Sat 10:59Z it gives the same day. At exactly 11:00Z it gives the same day. At
     11:01Z it gives 2026-07-11.
   - `(6, "23:30")` from Fri 2026-07-03T23:45Z gives Fri 2026-07-10T23:30Z.

   Implement it. Mutation: map weekday 0 to JS day 0, and the tests go red.
2. [ ] **The card label, test first.** In `ClaimSlotCard.test.tsx`, add a `describe` that sets
   `process.env.TZ = "Europe/London"` and `vi.useFakeTimers({ toFake: ["Date"] })`, and
   restores both in `afterEach` (the pattern in `src/lib/wall-time.test.ts`). First assert
   that `Intl.DateTimeFormat().resolvedOptions().timeZone === "Europe/London"`. Cases:
   - Frozen at 2026-07-01T12:00Z, the description and the end button's name contain
     `Intl.DateTimeFormat("en", {weekday:"long", hour:"numeric", minute:"2-digit",
     timeZone:"Europe/London"})` of the next occurrence.
   - Frozen at 2026-12-02T12:00Z, the same check passes, and the two strings differ.
   - A rebooked `next_session_at` leaves the label as it is.

   This is red on the July case. Swap `formatSlot` over to `nextWeeklyOccurrence(...,
   new Date())`, delete `KALEEM_WEEK_ANCHOR_UTC`, and add a comment saying why
   `next_session_at` is not used. Mutation: restore the anchor, and July goes red.
3. [ ] **e2e flow 1** in `e2e/weekly-time-dst.spec.ts`. Use the pattern in
   `e2e/timezone.spec.ts`:
   - `browser.newContext({ timezoneId: "Europe/London", locale: "en-US" })`, then
     `login(page, "booked")`.
   - Only then, `page.clock.setFixedTime(...)`, then `page.goto("/schedule")`.
   - Capture `GET .../scheduling/slots/` for `weekday`/`start_time`. Compute the expected
     label in-page (`page.evaluate`, explicit `timeZone`).
   - Assert the "Your weekly time" card in July 2026, then in December 2026 after a reload.
     The two must differ.
   - Positive controls: the resolved zone, and an in-page `Date.now()` equal to the frozen
     instant.
4. [ ] **Docs for Part A.**
   - `test_dst_characterization.py`: the docstring now says these assertions guard
     ADR-0071. No code change. Run the focused gate: 19 pass.
   - Write ADR-0071:
     - Context: the spike's measurements.
     - Decision: UTC, owner 2026-11-22.
     - Consequences: the hour shifts on a switching person's clock; a lesson can sit outside
       someone's declared hours until the next switch, and Part B warns about it; no
       migration.
     - Alternatives: teacher-local (recommended by the spike, not taken) and student-local.

### Part B

5. [ ] **Detection, test first** (`test_clock_change.py`, red because the module is missing).
   - `switch_between(zone, a, b) -> datetime | None`:
     - For London 2026-10-24T11:00Z to 2026-10-31T11:00Z, New York around 1 Nov 2026 and
       Sydney around 5 Apr 2026, assert `offset(T − 1 min) != offset(T)` and
       `offset(T) == offset(b)`. Read offsets from `zoneinfo`, not from a typed constant.
     - `UTC` and `Asia/Riyadh` give `None`.
   - `due_change(slot, zone, now, lead) -> (F, T) | None`. It applies the rule in the spec
     (`T − lead ≤ now < F`).

   Implement both, with `zoneinfo` only and full type hints (mypy runs in the gate).
   Mutation: compare `o` with `o + 7d` instead of `o − 7d`, and the London case goes red.
6. [ ] **B2, test first.** Use the fixtures:
   - A London student with a Riyadh teacher, plus one London parent and one Riyadh parent.
   - A slot on Saturday 11:00Z, claimed in September.
   - `now` = 2026-10-22T05:37Z.

   Assertions:
   - After `send_clock_change_notices(now=...)`, the student and the London parent each
     hold one `scheduling.clock_change` row with `starts_at` = 2026-10-31T11:00Z,
     `link="/schedule"` and the key `clock-change:20261025T0100Z`. The teacher and the
     Riyadh parent hold none. Read the rows through the public feed API.
   - No row at 2026-10-21T00:00Z (before the lead), none at 2026-10-31T11:00Z (at `F`), and
     none for an ended slot or an ended assignment.
   - At 2026-10-26T05:37Z (after `T`, before `F`), a slot created at 2026-10-25T02:00Z gets
     no row. The September slot, run at that same moment, still gets one: that is the
     positive control.
   - Run it twice, and give the student a second slot on Wednesday: still one row each, and
     its `starts_at` is the earlier `F`.

   Implement it, with one query each for slots, parents (`get_parents_of_students`) and
   zones (`get_recipient_locales`), and the switch cached per `(zone, week)`. Mutations:
   - Drop the `created_at < T` filter, and the late-slot test goes red.
   - Key on the slot id, and the two-slot test goes red.
7. [ ] **B3, test first.** Use the same fixtures:
   - The student's availability is Saturday 12:00–14:00 London, so the slot fits on 24 Oct
     (12:00 BST) and not on 31 Oct (11:00 GMT). Each of the student, the parent and the
     teacher gets one `scheduling.lesson_outside_hours` row with the key
     `outside-hours:<slot>:20261031T1100Z`.
   - A New York teacher whose hours the 1 Nov switch pushes the lesson out of: all three are
     warned.
   - Hours that fit both weeks, or fit neither week: no row.

   Implement it with `services.to_utc_intervals` over `F`'s week ±1. Mutation: drop the
   "fit before" check, and the fits-neither test goes red.
8. [ ] **Kinds, copy, task.**
   - `register_kinds()` registers both kinds, with `pgettext_lazy("notification", ...)`
     titles and `params={"starts_at": dt.datetime}`.
   - Add the email bodies (each `{% load i18n %}`, `{{ params.starts_at|date:"DATETIME_FORMAT" }}`).
   - Add the Arabic `.po` entries, marked for review in the hand-back.

   Tests:
   - Both kinds are in `list_kinds()`.
   - Under `translation.override("ar")`, `feed_item(row).title` is not the English string.
   - `_render`-equivalent rendering through `kaleem.platform.email.render_email` for a London
     `en` recipient contains `date_format(localtime(F, ZoneInfo("Europe/London")),
     "DATETIME_FORMAT")`, and for `ar` contains the Arabic body.
   - `tasks.send_clock_change_notices` calls the service. Its name is **not** among
     `settings.CELERY_BEAT_SCHEDULE`'s tasks.
9. [ ] **B1, the card notice, test first.**
   - `weekly-time.test.ts` (`TZ=Europe/London`, restored in `afterEach`):
     - `upcomingClockChange(0, "11:00:00", 2026-10-20T12:00Z)` gives 2026-10-31T11:00Z.
     - It gives `null` at 2026-10-17T12:00Z, at 2026-10-31T11:00Z and at 2026-07-01.
     - It gives `null` under `TZ=Asia/Riyadh`.
   - `ClaimSlotCard.test.tsx`: frozen at 20 Oct, a `status` region holds the `en` notice,
     with its date and time computed by `Intl` (`timeZone: "Europe/London"`). Frozen in July,
     there is no notice.
   - Add `clockChangeNotice` to `en` and `ar`.

   Implement it with the existing `Alert` and `AlertDescription`. Mutation: lead 0, and the
   20 Oct case goes red.
10. [ ] **e2e flow 2** in the same spec file:
    - Frozen at 2026-10-20T12:00Z, the card's notice text equals the in-page computation.
    - Frozen at 2026-07-01, the notice is absent, and the absence is asserted only after the
      label is visible, so it is not vacuous.
    - Mutation: run both flows against a build with steps 2 and 9 reverted, and record the
      failing lines for the hand-back.
    - Local run in an e2e port slot is optional (runbook §2). CI is the authority.
    - Then the arch doc, ISSUES and the D3 row (step 4's files).
11. [ ] **Gates and hand-back.**
    - Run the full `dashboard-gate.sh` (heavy slot, Node 22). The bundle grows by less than
      3,000 bytes.
    - Run the full `backend-gate.sh` (pytest + coverage, ruff, lint-imports, mypy,
      `makemigrations --check`).
    - Run `gitleaks-range.sh` per repo.
    - Commit with explicit paths, `PIP_CONFIG_FILE=/dev/null` and Conventional Commits:
      `fix(booking): ...`, `feat(scheduling): ...`, `test(e2e): ...`, `docs: ...`.
    - `git merge origin/main` (and `origin/master` in meta), then re-run the focused tests.
    - Tell the conductor that the follow-up beat PR is owed. Its whole diff is:
      - `"scheduling-send-clock-change-notices": {"task":
        "kaleem.scheduling.tasks.send_clock_change_notices", "schedule": crontab(hour="5",
        minute="37")}`
      - the flipped beat test

      It goes in only after this unit has deployed. **Landed 2026-12-15** in the beat
      follow-ups (meta #366).

## Risks

- **The ntf branches are unlanded and behind main.** Merging them can conflict in
  `notifications/services.py`, the notifications `.po` or `seed_e2e`. Resolve by keeping both
  sides. If a conflict touches another unit's migration, stop and escalate (programme
  trigger).
- **TZ leaking between vitest tests.** Restore `process.env.TZ` in `afterEach`, never at
  the end of a test body.
- **ICU spacing** (U+202F before AM/PM). Never type an expected time by hand. Compute it
  with `Intl`, or with Django's `date_format`, in the runtime under test.
- **The Playwright clock and sign-in.** Freeze the clock only after `login`. If
  `setFixedTime` disturbs React Query, use `clock.install` + `pauseAt` instead, and say
  which one held.
- **The `booked` fixture moves.** The flows read `weekday`/`start_time` from the API, and
  fail on a missing card rather than pass vacuously. Flow 2's date assumes the October
  switch. If the seed's weekday changes, the in-page computation still holds.
- **Browser zone ≠ `User.timezone`.** The card follows the browser and the notification
  follows the profile. Both are right for their own surface. The spec states this, so a
  reviewer does not "fix" it.
- **mypy on `zoneinfo` arithmetic.** Keep the helpers returning `dt.datetime | None` with
  explicit tuples, not `Any`.

## Verification

- Every new test has been seen red: against the bug, or against the mutation named in its
  step. Each e2e flow has been seen red against a build with its fix reverted.
- The full dashboard and backend gates finish with rc=0, no floor is touched, and no
  migration is generated.
- CI's e2e job runs both flows green. The D3 row says what they do and do not prove.
- `hg-arabic-review` has the four backend strings and `clockChangeNotice`.
- Manual check (D9), on staging, with the browser zone set to London:
  - With the date set to 20 Oct 2026, the card shows the notice, and the Schedule page
    agrees with the label.
  - With the beat entry on master (meta #366, 2026-12-15), `send_clock_change_notices` run by hand in the
    week before the next switch produces one feed row per affected test account.
