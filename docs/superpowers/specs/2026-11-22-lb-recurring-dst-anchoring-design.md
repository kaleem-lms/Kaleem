---
name: lb-recurring-dst-anchoring
phase: C
modules: [scheduling]
status: draft
created: 2026-11-22
closed: null
---

# Recurring lessons across DST: keep UTC, fix the weekly-time label, warn ahead of a clock change

Programme unit `lb-recurring-dst-anchoring` (stream `sched`, wave 2). Decision
`lb-dec-recurring-dst`. It builds on `lb-recurring-dst-spike`, whose evidence is in
`2026-11-22-lb-recurring-dst-spike-design.md` and
`backend/kaleem/scheduling/tests/test_dst_characterization.py`. Code was read at backend
`origin/main` 5728869 and dashboard `origin/main` c7bce31, plus the local branches
`feat/ntf-inapp-feed` (backend f00ced6, dashboard c85255c) and `feat/ntf-email-foundation`
(backend 5e695c6), which this unit merges in (Plan).

## Goal

The owner answered `lb-dec-recurring-dst` on 2026-11-22:

- **Keep UTC anchoring.** A weekly lesson keeps its UTC instant all year, so a person whose
  zone changes its clocks sees the lesson move on their clock. No anchoring change, no
  column, no data migration. Recorded as **ADR-0071**.
- **Q1, warn ahead of a clock change: yes.** A notice on the weekly-time card in the week
  before a switch, and a notification a few days before it (in-app feed and email, through
  `notify()`).
- **Q2, a clock change pushes a lesson outside someone's declared availability: warn both
  sides.** The student, their linked parents and the teacher each get a notification that
  links to the existing reschedule flow. The lesson stands.

Part A is the ADR, the label fix and its e2e flow, exactly as before. Part B is the two
warnings.

## What the code does today (and keeps doing)

- `RecurringSlot.weekday` and `start_time` are UTC. `booking._occurrences` adds exactly 7 UTC
  days, so every `Session.starts_at` of a slot is the same UTC instant every week.
- `WeeklyAvailability` is local wall time in `User.timezone` (an IANA name, default `UTC`).
  `services.to_utc_intervals(user, reference_date)` turns one week of it into UTC windows
  with `zoneinfo`.
- `claim_slot` checks the shared window for one reference week. After a switch, a booked
  lesson can sit outside a person's declared hours until the next switch back. Under this
  decision that is accepted. Part B tells people about it. It does not prevent it.
- **The label bug.** `ClaimSlotCard.formatSlot` builds an instant from
  `KALEEM_WEEK_ANCHOR_UTC` (Sat 6 Jan 2024) plus the slot's UTC weekday and time, then
  formats it in the viewer's zone. So it always prints the January offset. For the e2e seed
  slot (`booked`, Saturday 11:00Z, `seed_e2e_matching`), a London viewer in July reads
  "Saturday 11:00 AM", but that week's lesson is at 12:00 PM. The Schedule page formats each
  session's real instant, so the two disagree all summer (`ISSUES.md`, Dashboard).
- **Why `next_session_at` is not the fix.** `booking.reschedule_session` creates a session
  with the same `slot` at a different `starts_at`. A label taken from it would show a
  one-off rebooked time as the standing weekly time.
- **The reschedule flow that exists** (`sched-reschedule`) works per lesson, from
  `/schedule`. The family cancels a lesson in time and rebooks its refunded unit. A teacher
  cancels, which always refunds the unit, and the family then rebooks. Both warnings link to
  `/schedule`. `notify()` accepts only an app-relative path with no query string, so the
  link cannot point at one session's dialog.
- `notify(kind, recipient_ids, link, dedupe_key, params)` writes at most one row per
  (recipient, kind, dedupe key), under a unique constraint. Params can only be `int` or an
  aware `datetime`. The feed shows the kind's static title in the request's language and
  never the params. The email adapter renders `notifications/email/kinds/<kind>.txt|html`
  in the recipient's current language and zone, and falls back to a generic line.

## Detecting a coming clock change (both sides use the same rule)

All of it uses the tz database: `zoneinfo` on the server and the browser's own zone on the
card. Nothing is hardcoded about which zones change their clocks or when.

For one weekly slot and one zone `Z`:

- An occurrence `o` is **shifted** when `Z`'s UTC offset at `o` differs from its offset at
  `o − 7 days`.
- `F` is the first shifted occurrence after `now`. `T` is the switch: the instant in
  `(F − 7 days, F]` where `Z`'s offset changes, found by bisection to the minute. This
  assumes at most one switch a week, which holds for every zone in the tz database today.
- A warning is **due** when `T − lead ≤ now < F`. The lead is **7 days** for the card and
  **72 hours** for the notification. So the card shows from a week before the switch until
  the first lesson at the new hour starts, and the daily task (below) first sends 48 to 72
  hours before the switch.
- A zone with no switch (`UTC`, `Asia/Riyadh`) never has an `F`. Half-hour switches
  (`Australia/Lord_Howe`) and southern-hemisphere dates come from the same rule.

Which zone is `Z`:

- Card: the browser's zone. That is the zone the label is printed in.
- Notification: each recipient's own `User.timezone`. That covers the student, the teacher
  and each linked parent, read with `identity.services.get_recipient_locales`. The email
  prints times in that same zone. A parent whose zone does not switch gets no clock-change
  notice, even when the child's does.

## Part A: the label (unchanged)

The card "Your weekly time" names the weekday and clock time of the slot's **next real
occurrence** in the viewer's zone. That label also goes into the end button's accessible
name ("End the weekly time on ..."). In summer it agrees with the Schedule page, and after a
switch it shows the new local hour. A viewer near the UTC day boundary still sees the
weekday in their own zone.

## Part B1: the card notice (Q1, in-app)

On the weekly-time card (students, and parents for each child), while a warning is due, an
`Alert` (default variant, `role="status"`) sits under the description:

> Because of a clock change, from **{date}** this session is at **{time}** your time.

`{date}` is `F`'s weekday, month and day, and `{time}` is its clock time, both formatted with
`Intl` in the viewer's zone and `i18n.language`. Outside that window the notice is not
rendered at all. The card has no dismiss control. The notice disappears by itself once
`F` starts.

## Part B2: the clock-change notification (Q1, feed and email)

Kind `scheduling.clock_change`. Channels are in-app and email (the defaults). It is not
mandatory, so a person's preferences apply. Params: `starts_at` (datetime, `F`).

- **Who:** for each active slot with an active assignment, each of the student, the teacher
  and each linked parent for whom a warning is due in their own zone. A slot created after
  `T` is skipped: it was claimed against the new hours.
- **Idempotent per person per switch:** `dedupe_key = "clock-change:<T as %Y%m%dT%H%MZ>"`.
  A person with two weekly times gets one notice per switch. Its `starts_at` is the earlier
  of the two `F`s, worked out before `notify()` is called. Running the task twice, or once
  from each blue-green colour, writes nothing new.
- **Link:** `/schedule`.
- **Title (feed, and email heading and subject):** "A clock change moves your session time"
- **Email body:** "Because the clocks change where you are, your weekly session will be at a
  different time on your clock. Sessions stay at the same moment for everyone. Your first
  session after the change is on {starts_at}." `{starts_at}` uses Django's `date` filter with
  `DATETIME_FORMAT`, in the recipient's zone and language.

## Part B3: the outside-hours notification (Q2)

Kind `scheduling.lesson_outside_hours`. Channels are in-app and email. It is not
mandatory. Params: `starts_at` (datetime).

- **When:** for a slot whose student's or teacher's zone has a warning due (72-hour lead),
  take `F` for that zone. A person's hours **fit** a lesson when the whole lesson
  (`SESSION_DURATION_MINUTES`) lies inside one of their UTC availability windows. The
  windows are taken for `F`'s week and the weeks on either side, the way `_rebook_windows`
  does it. The warning goes out when the lesson fit at `F − 7 days` and does not fit at `F`,
  for the student's hours or the teacher's. "Fit before" keeps it to lessons that the clock
  change itself pushed out. A lesson that already sat outside someone's hours (for example,
  after an availability edit) is not this unit's to report.
- **Who:** both sides: the student, each linked parent and the teacher (owner, Q2).
- **Idempotent:** `dedupe_key = "outside-hours:<slot id>:<F as %Y%m%dT%H%MZ>"`. That is one
  notice per person, per lesson, per switch.
- **Link:** `/schedule`, where each role finds the existing controls on that lesson's card.
- **Title:** "A clock change puts a session outside the set hours"
- **Email body:** "After a clock change, your session on {starts_at} is outside the weekly
  hours set as free in kaleem. The session still goes ahead. If that time no longer works,
  open your schedule to move it." This wording is true for whichever person's hours were
  missed, so one kind covers both sides.

## When it runs

`scheduling.clock_change.send_clock_change_notices(now)` does B2 and B3 in one pass. A thin
Celery task `kaleem.scheduling.tasks.send_clock_change_notices` wraps it, and is idempotent
through the dedupe keys. Its beat slot is **daily at 05:37 UTC**, which collides with none of
02:43, 03:17, 03:29, 03:47, 04:11, 04:23, 04:41, 05:23, the 6-hourly :07 and the `*/10`
entries.

**Release order (blue-green rule):** this unit ships the task name and **no** beat entry. A
test asserts that it is absent from `CELERY_BEAT_SCHEDULE`. The one-line beat entry ships
as a separate follow-up PR after this unit has deployed, and that PR flips the test.

## User flow

- A London student in mid-October opens `/schedule`. Their weekly-time card reads "...
  Saturday 12:00 PM, every week", with the notice "Because of a clock change, from Saturday,
  October 31 this session is at 11:00 AM your time." On about 22 October the bell shows
  "A clock change moves your session time", and an email with the same heading arrives. Its
  body gives the first lesson after the change in London time. A parent in London gets the
  same notification.
- If that lesson now falls before the hours the student declared, the student, the parent
  and the teacher each also get "A clock change puts a session outside the set hours". Each
  of them opens `/schedule` from it, where the family can cancel in time and rebook, or the
  teacher can cancel (refunded). Nobody has to act, and the lesson goes ahead.
- A Riyadh teacher of that student gets no clock-change notice, because their clock does
  not change.

## Data model delta

None. No migration. Notices are `notifications` rows written through `notify()`.

## API delta

None. The card computes everything from `weekday`, `start_time` and the client clock. The
feed and email already exist (merged in from the ntf branches).

## Frontend

- Route `/schedule` (`_authed`), students and parents. Component `ClaimSlotCard`, active
  state only. Loading, empty and error states are unchanged.
- `src/features/booking/weekly-time.ts`, pure, with the browser zone read through
  `Date#getTimezoneOffset`:
  - `nextWeeklyOccurrence(weekday, startTime, now): Date`. It returns the first instant at
    or after `now` whose UTC weekday (kaleem Saturday-0, so JS day `(weekday + 6) % 7`) and
    UTC time match. `formatSlot` formats that instant, and `KALEEM_WEEK_ANCHOR_UTC` goes.
  - `upcomingClockChange(weekday, startTime, now): Date | null`. It returns `F` when the
    card warning is due (7-day lead) and `null` otherwise.
  - `src/lib/wall-time.ts` keeps its own anchor, because it formats wall times with
    `timeZone: "UTC"`. It is out of scope.
- New key `booking:clockChangeNotice` in `en` and `ar` (`{{date}}`, `{{time}}`). The Arabic
  is drafted and goes to **hg-arabic-review** together with the two backend titles and
  bodies.
- Copy says "session" and "weekly time", never "lesson": the terminology guard
  (`src/locales/terminology.test.ts`) reserves that noun for curriculum copy, and the backend
  titles and bodies follow the same voice as the other booking notices.
- WCAG 2.2 AA and RTL: the notice is the existing `Alert` primitive (contrast already gated),
  plain text in the reading order, and `role="status"`, so it does not interrupt anyone.
  Dates come from `Intl` in `i18n.language`, so Arabic gets Arabic month names and the
  direction follows the document.
- Bundle: two small functions and one string, inside the +3,000-byte allowance. The gate
  runs on Node 22.

## Module boundaries

`scheduling` only. The new backend module `kaleem/scheduling/clock_change.py` calls
`kaleem.notifications.services` (`register_kind`, `notify`), which ADR-0059 already allows
scheduling to do, and `kaleem.identity.services` (`get_parents_of_students`,
`get_recipient_locales`). It reads its own models and `services.to_utc_intervals`. It reuses
`booking._occurrences` and `SESSION_DURATION_MINUTES` read-only, and **does not edit
`booking.py`** (a shared file). Kinds are registered from `SchedulingConfig.ready()`. No
contract changes.

## Personal data (ADR-0023)

Nothing new is collected. The task reads zones, availability and family links that are
already held. It writes notification rows (recipient, kind, `/schedule`, `starts_at`) that
are covered by `notifications`' existing registry entry, retention and erasure. Only the
recipient sees their own rows. Email goes to the recipient's own address, resolved at send
time, and the address never enters the log or the task arguments.

## Expand/contract

Not applicable to the schema. The previous bundle ignores the new locale key. The task name
deploys a release before its beat entry (above). Double dispatch is a no-op.

## The spike's conditions, under UTC

None of the spike's four anchoring-change conditions applies. `test_dst_characterization.py`
becomes the regression guard for ADR-0071. Its docstring changes and its 19 cases stay
green, unchanged.

## Out of scope

- Any change to anchoring, `RecurringSlot`, `generate_sessions`, `claim_slot` or
  `booking.py`.
- Preventing out-of-hours lessons, or moving them automatically.
- A teacher-side weekly-time card. Teachers are warned through B2 and B3.
- A notice when someone changes `User.timezone` (that is not a clock change).
- The beat entry (follow-up PR, above). Push (no kind lists it).

## Test plan

- **Backend (pytest), `kaleem/scheduling/tests/test_clock_change.py`:**
  - The switch instant for London, New York and Sydney is asserted by its offsets on either
    side (never typed by hand). There is no switch for `UTC` or `Asia/Riyadh`.
  - B2:
    - A London student with a Riyadh teacher and a London parent: the student and the
      parent each get exactly one notice. The teacher and a Riyadh parent get none.
    - `starts_at` equals `F`.
    - Before the lead, after `F`, for a slot created after `T`, for an ended slot and for an
      ended assignment: nothing.
    - Two runs, and a student with two slots: one row per person.
  - B3:
    - Pushed out of the student's hours: all three people are warned.
    - Pushed out of the teacher's hours (New York teacher): all three people are warned.
    - Still fits, or never fitted: nothing.
  - Kinds: registered with lazy titles. The titles resolve in Arabic through the feed's
    public API. The email body renders `starts_at` in the recipient's zone and language,
    with the expected value computed with Django's formatter.
  - The task delegates to the service, and the task is **not** in `CELERY_BEAT_SCHEDULE`.
- **Dashboard (vitest):**
  - `weekly-time.test.ts`: the next-occurrence cases.
  - `upcomingClockChange` under `TZ=Europe/London`: due on 20 Oct 2026, giving `F` = 31 Oct
    11:00Z. Null on 17 Oct (more than 7 days ahead), at `F`, and in July. Null under
    `TZ=Asia/Riyadh`.
  - `ClaimSlotCard.test.tsx`: the July and December labels differ, and `next_session_at`
    does not change them. The notice is shown on 20 Oct and absent in July. Expected text
    comes from `Intl` with an explicit `timeZone`.
- **e2e (D3), `dashboard/e2e/weekly-time-dst.spec.ts`, two flows** (a `Europe/London`
  context, `booked`, read-only, about 15 s):
  1. The label follows the lesson's real instant across a frozen-clock switch (July
     against December). The expected labels are computed in-page from the real
     `GET scheduling/slots/` response.
  2. In the frozen week before the October switch, the card shows the clock-change notice
     with the in-page-computed date and time. In July it shows no notice.

  Positive controls: the resolved zone, and the frozen `Date.now()`.
  **What it does not prove:**
  - The notifications. There is no beat in CI. Their rendering in the feed is
    `ntf-inapp-feed`'s flows, and their content is the backend tests above.
  - Real mail.
  - Any zone other than London.

## Open questions

None. The owner answered the anchoring decision, Q1 and Q2 on 2026-11-22. The lead times (7
days on the card, 72 hours for the notification), the copy and the per-person zone rule are
this spec's reading of "the week before", "a few days before" and "both people's zones". The
Arabic for all copy goes to `hg-arabic-review` before merge.
