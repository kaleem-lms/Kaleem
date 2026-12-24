---
number: 0085
title: Session reminders are worked out from the session, with no stored schedule
status: accepted
date: 2026-12-24
approval: spec approval by the conductor (dec-spec-approval)
related: ADR-0023 (personal data), ADR-0059 (who may call notifications), ADR-0071 (lessons keep their UTC instant), and the decisions `D-ntf-reminder-timing`, `D-ntf-parent-recipients`, `D-ntf-mandatory-kinds`, `D-ntf-pii-in-emails`
---

## Context

People are reminded 24 hours and 1 hour before a session. The roadmap sketched this as a
`ReminderSchedule` table filled by `notifications.schedule_reminder()` when a session is booked.

A session stops being true in several ways: it is cancelled, its weekly time or assignment ends,
it is rebooked into a new one, a person is erased. A stored schedule has to be corrected by every
one of those paths, including ones written later, and a path that forgets sends a reminder for a
session that will not happen.

## Decision

Nothing is stored about what is due. A beat task in `scheduling` runs every ten minutes, reads the
scheduled sessions starting within 24 hours, works out the one reminder due for each, and calls
`notify()`.

- **Due is a range, not a moment.** The day reminder is due from 24 hours before until the last
  hour, the hour one inside that hour, nothing from the start. A missed run is made up by the next.
- **"Booked" is when the person booked.** The day reminder is only for a session booked at least 24
  hours ahead. For a weekly session that is when the weekly time was claimed, not when the nightly
  generator wrote the row, which after a billing renewal can be hours before the start. For a
  rebooked session it is when the row was written.
- **Once is the database's job.** The dedupe key is `session:{id}:{start to the minute}`, on the
  unique `(recipient, kind, dedupe_key)` of the notification log. Each session is also locked
  (`SKIP LOCKED`) while its reminder is written, and re-read, so a cancellation in progress is not
  overtaken.
- **A queued email is checked again.** A kind may carry `still_due(params)`, which the email
  adapter asks just before sending. A reminder whose session was cancelled, moved or started is
  recorded `no_longer_due` and not sent. `notifications` still imports no producer.

## Alternatives considered

- **A `ReminderSchedule` table and `schedule_reminder()`.** Correct only while every path that
  changes a session also changes the schedule. It adds a table, a migration and personal data with
  its own export, erase and retention, to save a query that an index already answers.
- **A Celery task per booking with an `eta`.** The pending reminders would live only in the broker:
  lost with it, hard to see, and still needing a check at run time that the session is unchanged.
  Redis also redelivers a task whose `eta` is beyond its visibility timeout.
- **One sweep shared by every module's reminders.** A rule that lives in another module (a report
  falling due, in `assessment`) would have to be imported by the sweeper, which the module
  boundaries forbid. `asm-report-notices` gets a small sweep of its own in this shape.

## Consequences

- Cancel, end, rebook and erase need no reminder code.
- The work grows with the number of sessions in the next 24 hours, not with all sessions, and a run
  with nothing new costs a fixed number of queries.
- A reminder is normally a couple of minutes after its due moment and can be up to ten.
- A reminder already in the bell stays there when the session is cancelled afterwards; the
  cancellation notice follows it. A cancellation in the second between the last check and the mail
  provider accepting the message cannot be recalled.
- Adding a lead time is a code change: there is no per-user choice of times.
