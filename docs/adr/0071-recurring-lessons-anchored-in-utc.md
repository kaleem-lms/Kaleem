---
number: 0071
title: Recurring lessons stay anchored in UTC, and people are warned before a clock change
status: proposed
date: 2026-11-22
---

<!-- The number is provisional: the conductor allocates ADR numbers. Renumber on land. -->

## Context

`lb-dec-recurring-dst`: a weekly lesson is stored as a UTC weekday and time
(`RecurringSlot`), while availability is stored as local wall-clock time in the owner's zone
(`WeeklyAvailability`). The two meet as instants in `to_utc_intervals`, one reference week at
a time. So when one person's zone changes its clocks, the lesson keeps its UTC instant and
that person's local hour moves by the size of the change.

`lb-recurring-dst-spike` measured this
(`backend/kaleem/scheduling/tests/test_dst_characterization.py`, 19 cases; the spike spec has
the three cross-zone pairs). The measurements in short:

- Generation adds exactly seven UTC days, so every lesson of a slot is the same instant. No
  session is skipped, doubled or shifted by a switch.
- A lesson claimed against both people's hours can sit outside one person's declared hours
  for the weeks between their switch and the other's, or until the next switch back.
- `ClaimSlotCard` printed the January offset all year, so in summer the "Your weekly time"
  card disagreed with the Schedule page by an hour for any viewer whose zone changes.

The spike recommended anchoring the lesson in the teacher's local time. The owner chose to
keep UTC.

## Decision

1. **Recurring lessons stay anchored in UTC (owner, 2026-11-22).** A weekly lesson keeps its
   UTC instant all year. There is no anchoring change, no new column and no data migration.
   `RecurringSlot`, `generate_sessions`, `claim_slot` and `booking.py` are unchanged.
2. **What a person sees is that instant in their own zone, always.** The weekly-time card
   names the next real occurrence in the viewer's zone, so it agrees with the Schedule page
   in every season. The anchor-based label is removed.
3. **People are told before a clock change moves their lesson.**
   - On the card, in the week before a switch (an informational notice, not an alert).
   - By a notification a few days before it (`scheduling.clock_change`: in-app and email,
     through `notify()`), to each person whose own zone is about to change: the student, each
     linked parent and the teacher.
   - When the change pushes a lesson outside someone's declared availability
     (`scheduling.lesson_outside_hours`), to the student, their linked parents and the teacher
     alike, each with a link to the existing reschedule flow. The lesson stands. Nothing
     prevents or moves it.
4. **A coming switch is found from the tz database, never from a list of zones.** An
   occurrence is shifted when its UTC offset in the person's zone differs from the previous
   week's. The switch instant is found by bisection to the minute. The server reads the
   recipient's `User.timezone` through `zoneinfo`, and the card reads the browser's zone.
5. **Notices are idempotent per person per switch** (`dedupe_key` per switch for one kind,
   per lesson and switch for the other), so a repeated run writes nothing new.

## Consequences

- A person in a zone that changes its clocks sees their lesson move by an hour twice a year,
  and the other person does not. This is the cost of the decision, and it is now announced
  rather than discovered.
- A lesson can sit outside one person's declared hours until the next switch back. It is
  reported, not prevented.
- No migration, so nothing to expand or contract. The previous release ignores the new
  locale key.
- The new Celery task name ships one release before its beat entry (blue-green rule), so the
  notices start only when the follow-up beat PR deploys.
- `test_dst_characterization.py` stays green, unchanged, and is now the regression guard
  for this ADR rather than evidence for a decision.
- Browser zone and `User.timezone` can differ. The card follows the browser, because that is
  the zone its label is printed in. The notification follows the profile, because it is
  rendered on the server in that zone. Each is right for its own surface.

## Alternatives considered

- **Anchor in the teacher's local time (the spike's recommendation).** Keeps the lesson at
  the same hour for the teacher and moves it for the student. It needs a stored zone on the
  slot, a data migration, a new rule for every switch-week session and a conflict check that
  works in two directions. Not chosen by the owner.
- **Anchor in the student's local time.** The mirror image, with the same costs, and a
  student who travels would move their teacher's lesson.
- **Keep UTC and say nothing.** The status quo. People would find out when the lesson was
  an hour off. Rejected: Q1 asks for a warning.
- **Prevent out-of-hours lessons at the switch.** Moving or cancelling a lesson without
  the family's say would make a refund and a child's schedule the system's decision.
  Rejected in favour of telling both sides and linking to the existing reschedule flow.
