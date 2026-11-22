---
name: lb-recurring-dst-anchoring
phase: C
modules: [scheduling]
status: draft
created: 2026-11-22
closed: null
---

# Recurring lessons across DST: keep UTC, fix the weekly-time label

Programme unit `lb-recurring-dst-anchoring` (stream `sched`, wave 2). Decision
`lb-dec-recurring-dst`. It builds on `lb-recurring-dst-spike`, whose evidence is in
`2026-11-22-lb-recurring-dst-spike-design.md` and
`backend/kaleem/scheduling/tests/test_dst_characterization.py`. Code was read at backend
`origin/main` 86140c5 and dashboard `origin/main` c7bce31.

## Goal

The owner answered `lb-dec-recurring-dst` on 2026-11-22: **keep UTC anchoring.** A weekly
lesson keeps its UTC instant all year. In the weeks when two people's zones disagree, either
of them may see it move by an hour. The spike recommended anchoring to the teacher's local
time, and the owner did not take that option. So this unit changes no anchoring, adds no
column and needs no data migration.

What remains:

- **Part A (buildable now).** Record the decision in an ADR. Fix the one display bug the
  spike found: `ClaimSlotCard.formatSlot` labels a standing weekly time at the viewer's
  winter offset all year (`ISSUES.md`, Dashboard). Prove it in a real browser across a
  frozen-clock DST switch.
- **Part B (owner-gated, not specified yet).** Any warning about a shift. The owner's second
  answer conflicts with the option text, so the question goes back to the owner (Open
  questions). Nothing in Part B is built until it is answered.

## What the code does today (and keeps doing)

- `RecurringSlot.weekday` and `start_time` are UTC. `booking._occurrences` adds exactly 7 UTC
  days. Every `Session.starts_at` is the same UTC instant every week.
- `claim_slot` and `slot_options` check the shared window for one reference week. After a
  switch, a booked lesson can sit outside a person's declared local hours until the next
  switch back. Under this decision that is accepted behaviour, not a defect.
- **The bug.** `ClaimSlotCard.formatSlot` builds an instant from `KALEEM_WEEK_ANCHOR_UTC`
  (Sat 6 Jan 2024) plus the slot's UTC weekday and time, then formats it in the viewer's
  zone. So it always prints the January offset. For the e2e seed slot (Saturday 11:00Z), a
  London viewer in July reads "Saturday 11:00 AM", but the lesson that week is at 12:00 PM.
  The Schedule page formats each session's real instant, so the two pages disagree all
  summer.
- **Why `next_session_at` is not the fix.** The active-slot payload carries
  `next_session_at`, but `booking.reschedule_session` creates a session with the same
  `slot` at a different `starts_at`. A label taken from it would show a one-off rebooked time
  as the standing weekly time.

## User flow

Part A changes no flow. A student or parent with a claimed weekly time opens `/schedule`.
The card "Your weekly time" now names the weekday and clock time of the slot's **next
real occurrence** in their own zone. It also sets the end button's accessible name ("End
the weekly time on ..."). So in summer it agrees with the Schedule page, and after a switch
it shows the new local hour. Nothing else on the page changes. A viewer near the UTC day
boundary still sees the weekday in their own zone, as today.

## Data model delta

None. No migration.

## API delta

None. The dashboard already has what it needs (`weekday`, `start_time`, the client clock).

## Frontend

- Route `/schedule` (`_authed`), students and parents. Component `ClaimSlotCard`, active
  state only. Loading, empty and error states are unchanged.
- New pure helper `src/features/booking/weekly-time.ts`:
  `nextWeeklyOccurrence(weekday, startTime, now): Date`. It returns the first instant at or
  after `now` whose UTC weekday (kaleem Saturday-0, so JS day `(weekday + 6) % 7`) and UTC
  time match. `formatSlot` formats that instant with the same `Intl` options as today, and
  `KALEEM_WEEK_ANCHOR_UTC` is removed. `src/lib/wall-time.ts` keeps its own anchor. It
  formats a wall time with `timeZone: "UTC"`, so it is correct and out of scope.
- No new copy and no new locale key, so Part A needs no Arabic review. The current string
  "You and your teacher meet {{time}}, every week." stays as it is. Whether it should mention
  that the hour can shift is Q1.
- WCAG 2.2 AA and RTL: no markup or style change. The label is plain text and an
  `aria-label`, and both follow `i18n.language`.
- Bundle: one small function, well inside the +3,000-byte unit allowance.

## Module boundaries

`scheduling` (dashboard `features/booking`). No backend production code, no new
import-linter contract and no event. The backend change is a docstring in a test file
(Plan).

## Personal data (ADR-0023)

None new. The label is computed from data the page already holds.

## Expand/contract

Not applicable. Nothing in the schema, the API or cookies changes, and an open tab on the
previous bundle keeps working.

## The spike's conditions, under UTC

The spike listed four conditions for an anchoring change. None applies now. No assertion in
`test_dst_characterization.py` flips: it becomes the regression guard for this decision, and
its docstring is changed to say so. The one-week claim check stays as it is (see above).
There is no anchor zone to re-anchor when a teacher changes zone. Lesson instants are UTC,
so they always exist. Only availability resolves skipped and repeated hours (`fold=0`,
unchanged).

## Out of scope

- Any change to anchoring, `RecurringSlot`, `generate_sessions`, `claim_slot` or
  `booking.py`.
- Every Part B item until the owner answers Q1 and Q2: an in-app or email notice, an
  out-of-hours flag, and a reschedule offer.
- Per-user profile timezones (`ntf-recipient-locale-tz`).

## Test plan

- **Unit (vitest), `weekly-time.test.ts`:** Saturday-0 mapping. Later the same UTC day,
  exactly at the start, and just after it (which rolls to next week). Friday across UTC
  midnight. `HH:MM` and `HH:MM:SS`.
- **Component (`ClaimSlotCard.test.tsx`):** under `process.env.TZ = "Europe/London"`, with
  the system time frozen at 1 Jul 2026 and then at 2 Dec 2026, the active description and the
  end button's name carry the London time of the next occurrence, so the two seasons differ
  by an hour. Expected strings come from `Intl` with an explicit `timeZone`, never typed by
  hand. A `next_session_at` at a rebooked time does not change the label. Mutation check:
  restore the January anchor and watch the July case go red.
- **e2e (D3), `dashboard/e2e/weekly-time-dst.spec.ts`, one flow:** the weekly-time label
  follows the lesson's real instant across a frozen-clock DST switch. A `Europe/London`
  context (`en-US`) signs in as `booked`. The Schedule page's weekly-time card is read twice:
  once with `page.clock.setFixedTime` in July 2026 and once in December 2026. Each time the
  label must equal what the same Chromium computes, in the page, for the next occurrence of
  the slot's `weekday`/`start_time` (taken from the real `GET scheduling/slots/` response)
  with an explicit `timeZone`. The two labels must differ. Positive controls: the page's
  resolved zone is `Europe/London`, and its `Date.now()` is the frozen instant. Read-only: no
  spec ends the `booked` slot. Budget about 10 s. **What it does not prove:** any
  server-side behaviour across a switch, which the backend characterisation tests own, or
  any zone other than London.
- Backend: `test_dst_characterization.py` stays green unchanged (19 cases).

## Open questions

**For the owner (blocks Part B only, not Part A).** On 2026-11-22 the owner chose "Keep UTC",
whose option text said "no warning added". The same answer also said that a lesson which a
shift puts outside the student's declared hours stands, "with a warning offering a
reschedule". These conflict. Please answer each:

- **Q1. A warning ahead of a shift: yes or no?** For example, on the weekly-time card in the
  weeks before a switch: "From Sat 31 Oct this lesson is at 5:00 PM your time." It could be
  in-app only, or also sent through `ntf-*`.
- **Q2. A warning when a shift puts a lesson outside the student's declared hours: yes or
  no?** If yes, should it offer the existing reschedule flow (`sched-reschedule`), and should
  it cover the student only or both people?

If both are no, Part A is the whole unit. If either is yes, this spec gets a Part B section
(data, API, copy for Arabic review under `hg-arabic-review`, and its own e2e) and goes back
for owner approval before any Part B code.
