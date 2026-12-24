---
name: ntf-reminders
phase: v1 (wave 4, notifications stream)
modules: [scheduling, notifications]
status: draft
created: 2026-12-24
closed: null
---

## Goal

Nobody is reminded of a session today: scheduling tells people when a booking changes, and never
that a booked session is near. This unit sends a reminder 24 hours and 1 hour before each session to
its student, the student's linked parents and its teacher, in the app and by email, in each person's
language and time zone.

**What it rests on.** Every product choice here is already in a committed document:

| Choice | Answer | Source |
| --- | --- | --- |
| When | 24 h and 1 h before | product spec BR-10, roadmap Phase C, `D-ntf-reminder-timing` |
| Who | the teacher, the student, and every linked parent | BR-10 "both parties"; `D-ntf-parent-recipients` (owner, 2026-11-22) |
| Can it be switched off | yes, by each person | `D-ntf-mandatory-kinds`: only security, payment and cancellation are locked |
| Names | none: no child, teacher or subject | `D-ntf-pii-in-emails` (owner, 2026-11-22) |
| Word | "session", not "lesson", in copy | `dec-cur-terminology` |

## User flow

1. **A day before**, each person gets "A session starts within 24 hours".
2. **An hour before**, each gets "A session starts within the hour".
3. The bell shows the title. The email adds the date, time and zone. Both open `/schedule`.
4. Each kind has its own switches in the existing settings card on `/account`, and its email carries
   the existing one-click unsubscribe.

| Kind | Title | Email body |
| --- | --- | --- |
| `scheduling.session_in_a_day` | A session starts within 24 hours | This is a reminder of your session on {date} at {time} ({zone}). |
| `scheduling.session_in_an_hour` | A session starts within the hour | the same sentence |

A parent's body says "your session" as the booking notices do; `/schedule` shows which child. The
titles stay true when a reminder goes out late, which is why neither says "tomorrow" or "in 1 hour".
The Arabic is a draft for `hg-arabic-review`.

**What is due.** A sweep runs every 10 minutes and looks at each `scheduled` session that has not
started. `T` is the session's start.

| Now | Reminder due |
| --- | --- |
| before `T - 24 h` | none |
| from `T - 24 h` until `T - 1 h` | the day one, only if the session was booked at least 24 h ahead |
| from `T - 1 h` until `T` | the hour one, whenever it was booked |
| from `T` | none |

**When a session was booked** is not always when its row was written. A session from a weekly time was
booked when that time was claimed (`RecurringSlot.created_at`): its row comes from the nightly
`generate_sessions`, which covers one billing cycle, so after a renewal it writes sessions only hours
ahead. Those still get the day reminder. A rebooked session (`rescheduled_from` set) was booked when
its row was written.

- **A missed sweep** is made up by the next one, because due is a range and not a moment. Two hours of
  outage send the day reminder two hours late. The day one is dropped once the hour one is due.
- **Booked 10 hours ahead:** the hour reminder only. **Booked 40 minutes ahead:** the hour reminder at
  the next sweep, which is still true and useful.
- **Cancelled, or its weekly time or assignment ended:** nothing. Every one of those paths moves the
  session out of `scheduled`.
- **Moved.** A rebook cancels nothing in place: it makes a new session, which gets its own reminders,
  and the old one is already cancelled. If a start is ever edited in place, the new time gets
  reminders of its own, because the start is part of the key.
- **An email that waits.** A reminder can sit in the queue while the mail provider or the worker is
  down, and today a waiting email is sent up to 24 hours later. A reminder is checked again just
  before sending: if the session was cancelled, moved or has started, or if the day one has reached
  its last hour, the email is not sent and the log says `no_longer_due`.
- **Email not configured** (staging today, `hg-ses-production`): the in-app reminder works; the email
  is recorded as `channel_unconfigured`, and is not sent later when credentials arrive.

**Accepted limits.** A cancellation in the second between the last check and the provider accepting
the mail cannot be recalled; the cancellation notice follows it. A reminder already in the bell stays
there, with the cancellation above it. A parent linked after a reminder went out gets the next one.
24 h is elapsed time, so across a clock change the reminder's own wall-clock hour shifts; the session
time it prints is right.

## Data model delta

**No table and no migration.** What is due is worked out from `Session` at each sweep, and what was sent
is `Notification`, whose unique constraint on `(recipient, kind, dedupe_key)` is the once-only
guarantee in the database.

- Dedupe key: `session:{id}:{start, UTC, to the minute}`.
- Params: `session_id: int`, `starts_at: datetime`.

This departs from the roadmap's `ReminderSchedule` table and `schedule_reminder()`. A stored schedule
would have to be corrected by each path that cancels, ends, rebooks or erases, and a missed one sends
a wrong reminder. The unit records that in an **ADR** (number from the conductor). Consequence for
`asm-report-notices`: its report-due reminder has its rule in `assessment`, which scheduling may not
import, so it gets a small sweep of its own in this shape instead of sharing this one.

**Personal data (ADR-0023).** No new kind of data. *What:* who was reminded of which session and when;
some are children. *Why:* so people come to their session. *How long:* 90 days, the notification log's
existing purge. *Who sees it:* the recipient. Export and erase are `notifications.records`, unchanged.

**Expand/contract, two releases.**

1. The task, the kinds, the templates and the send-time check. Nothing calls the task.
2. The beat entry, from its own branch. By then both colours' workers know the task and both kinds;
   an older worker would record the new kinds as `unknown_kind` for good.

## API delta

None. The feed and the preferences endpoints list any registered kind.

## Frontend

No dashboard code. The bell and the settings card show the two kinds as they are. The dashboard repo
gains one e2e spec, its accounts and a mail-count helper.

## Module boundaries

`scheduling` owns the rule, the kinds and the task (`kaleem/scheduling/reminders.py`, beside
`clock_change.py`). It uses the edges it has: `notifications.services`, `identity.services`. No contract
changes. `notifications` gains two small things and still imports no producer:

- **`register_kind(..., still_due=None)`**: an optional function of the decoded params. The email adapter
  asks it immediately before sending and records `no_longer_due` when it says no. A kind without one
  behaves exactly as now. The push adapter must ask too when it is built.
- **`notified_keys(kind, keys, *, since) -> set[str]`**: which keys were already used, so a sweep does
  not redo the work for sessions it has handled. It saves queries; it is not the guarantee.

**The sweep**, `send_session_reminders(now=None, student_id=None) -> int`:

1. Read the scheduled sessions starting within 24 hours (the `(status, starts_at)` index), work out the
   one kind due for each, and drop those `notified_keys` already has.
2. For each, in its own transaction: lock the session row (`of=("self",)`, `skip_locked`), check that
   status and start are unchanged, and call `notify()` for `notices.parties()`. A row locked by a
   cancellation or by the other colour's sweep is left for the next run.
3. A database error on one session is logged with its id and the sweep goes on, so one bad row cannot
   hold back everyone else's reminder.

`student_id` narrows it for the e2e seed, as `generate_sessions` already does.

**The beat slot:** `scheduling-send-session-reminders`, `crontab(minute="2-59/10")`, for the conductor
to confirm. Ten minutes equals the event-bus sweep, the shortest schedule, so `ntf-beat-liveness`'s
25-minute limit and its test hold unchanged; five would break that test. Minute 2 is free of every
other entry, and sessions usually start on the hour or half hour, so a reminder is normally 2 minutes
after its due moment and never more than 10 while beat runs.

## Out of scope

- Push (no sender), SMS and WhatsApp; user-chosen lead times; quiet hours; one digest for a teacher
  with many sessions in a day (each session sends its own, and the switch is the relief).
- The report-due reminder (`asm-report-notices`).
- Notices about sessions `generate_sessions` creates overnight.
- Email credentials (`hg-ses-production`) and the cleanup of throwaway staging accounts
  (`hg-staging-throwaway-cleanup`), which comes before email is switched on, not before this merges.

## Test plan

- **Due rule**, with a fixed `now`: both edges of each range; booked 25 h, 24 h, 10 h and 40 min ahead;
  started; cancelled; completed; weekly time ended; a rebooked session; a start edited in place.
- **Booked when:** a row the generator writes 7 h ahead after a renewal, on a weekly time claimed long
  before, gets the day reminder; a weekly time claimed 10 h ahead gets the hour one only for its first
  session; a rebooked row reads its own write time. `reschedule_session` offers nothing under 24 h
  ahead today, so that last case is written directly in the test.
- **Recipients:** teacher, student and both of two parents, each once; a switched-off kind is
  suppressed for that person only; a person who is two parties is told once.
- **Once:** a second sweep, and two at the same time on two connections, write one row per person and
  one email. A sweep three hours late still sends; a held row is skipped and picked up by the next.
- **Send-time check:** cancelled, moved, started, and the day one inside its last hour, each between
  the row and the send: no email and `no_longer_due`. A kind without a check is unchanged.
- **Copy** in `en` and `ar`: the sentence, two zones, `dir="rtl"`, no name or address, and the existing
  guard that a body reads only `params`.
- **Cost:** a sweep with everything already sent takes a fixed number of queries.
- **Beat branch:** the entry names a registered task and collides with no other; the liveness test
  still passes.

**e2e (D3): one flow, about 15 s**, `dashboard/e2e/session-reminders.spec.ts`, on its own trio of
accounts. The seed puts one session 20 hours out, one 50 minutes out and one cancelled at 10 hours,
and runs the sweep twice for that student. Through the real worker and SMTP: the student's inbox holds
exactly one mail of each title, each linking to `/schedule` and naming nobody; the parent has both;
the student's bell shows each title once.

**Not proved by e2e:** the beat firing (CI runs no beat), the wait of a day, two real workers racing
(backend test), delivery by a real provider, Arabic in an inbox (backend tests), Safari and iOS.

## Open questions

None for the owner. For the conductor: the ADR number, the beat slot, and the change to
`asm-report-notices` above.
