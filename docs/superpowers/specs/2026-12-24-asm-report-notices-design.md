---
name: asm-report-notices
phase: v1 (wave 5, assessment stream)
modules: [assessment, notifications, scheduling]
status: draft
created: 2026-12-24
closed: null
---

## Goal

A family is not told when a teacher files a session report, and a teacher who skips one hears nothing
more about it. This unit adds two notices, in the app and by email: **a report is ready**, to the student
and their linked parents, and **a session has no report yet**, once, to its teacher.

| Choice | Answer | Source |
| --- | --- | --- |
| Is a report required | No, it is prompted. The reminder is a friendly nudge, never blocks anything and never mentions a consequence | `asm-d-report-mandatory`, option 2 |
| Do parents hear | Yes, every linked parent | `D-ntf-parent-recipients` |
| What a notice says | The session's date and time and a link, as in `ntf-reminders`. No name of a child, teacher or subject, and no report text | `D-ntf-pii-in-emails` |
| Can it be switched off | Yes, each kind, by each person | `D-ntf-mandatory-kinds` |
| Word | "session" | `dec-cur-terminology` |
| **When the teacher is reminded** | **Once, a day after the session was recorded as held, and never for a session that started 7 or more days ago** | **The conductor's choice: no committed document gives a number** |

**Why "recorded as held" and not "started".** For a session closed out on the day, both mean the day
after. A teacher who closes one out three days late is taken straight to the report form; counted from
the start, the reminder would arrive while they are writing. **Why 7 days:** it is the existing close-out
window (`scheduling.services.CLOSE_OUT_WINDOW`), after which a teacher can no longer file a report. It
also limits what the first run sends.

## User flow

1. **A teacher files a report.** The student and each linked parent get "A session report is ready". It
   opens that report (`/assessments/reports/<session id>`).
2. **The teacher edits it, or staff correct it.** Nothing more is sent.
3. **A held session has no report a day later.** Its teacher gets "A session has no report yet". It opens
   the report form for that session.
4. Each kind has its switches in the settings card on `/account`, and its email has the one-click
   unsubscribe.

| Kind | Title | Email body |
| --- | --- | --- |
| `assessment.report_ready` | A session report is ready | The report of your session on {date} at {time} ({zone}) is ready to read. |
| `assessment.report_reminder` | A session has no report yet | There is no report yet for your session on {date} at {time} ({zone}). A few words are enough, and your student can read them. |

The bell shows the title only. A parent's email says "your session", as the booking notices do; the page
it opens shows which child. The Arabic is a draft for `hg-arabic-review`.

**No reminder** for a session that is not held (scheduled, cancelled, student or teacher absent), one that
has a report, one whose window has closed, or one whose teacher no longer teaches that student.
"Teaches" keeps its ADR-0049 meaning: an active assignment between the two, in any subject.

**Edge cases.**

- **An email that waited.** The rules above are checked again just before the reminder email is sent. If
  one no longer holds, the email is not sent and the log says `no_longer_due`. An item already in the
  bell stays.
- **A missed sweep** is made up by the next one while the window is open.
- **Closed out in the last day of the window:** no reminder. Reports due still lists the session.
- **The report is filed at the moment of the sweep:** the teacher may get one needless item in the bell.
  Accepted: it is harmless, and assessment cannot lock scheduling's row.
- **A teacher who is also the student's parent** is not told about a report they wrote.
- **A parent linked later** hears about the next report, not earlier ones.
- **Email not configured** (today): the in-app notice works; the email is recorded `channel_unconfigured`
  and is not sent later.

## Data model delta

**No table and no migration.** What is due is worked out from the rows (ADR-0085), and what was sent is
`Notification`, unique on `(recipient, kind, dedupe_key)`.

| Kind | Dedupe key | Params |
| --- | --- | --- |
| `report_ready` | `report:{report id}` | `starts_at` |
| `report_reminder` | `session:{session id}` | `session_id`, `starts_at` |

**Personal data (ADR-0023).** No new kind of data. *What:* who was told about which session's report, and
when; some are children. *Why:* so a family reads the report and a teacher remembers to write it. *How
long:* 90 days, the notification log's existing purge. *Who sees it:* the recipient. Export and erase are
`notifications.records`, unchanged.

**Expand/contract, two releases.**

1. Both kinds, their templates, the report-ready notice and the reminder task. Nothing calls the task.
2. The beat entry, from `feat/asm-report-notices-beat`.

During release 1's deploy an old worker may take a report-ready email and record it `unknown_kind`. The
in-app notice is unaffected and no email is configured, so this is accepted.

## API delta

None. The feed and the preferences endpoints already list any registered kind.

## Frontend

No dashboard code. The bell, the settings card and the report page work as they are. The dashboard repo
gains one e2e flow.

## Module boundaries

`assessment` owns both rules, using edges it already has: `notifications.services` (ADR-0059),
`scheduling.services` (ADR-0051) and `identity.services`. No contract changes and no new ADR: ADR-0085
already gives this unit a small sweep of its own.

- **`assessment/notices.py`**: both kinds, and `report_ready()`, which `save_report` calls in its own
  transaction, only when it created the report.
- **`assessment/reminders.py`**: the due rule and `send_report_reminders(now=None, *, teacher_id=None)
  -> int`.
- **`scheduling.services.SessionInfo`** gains `outcome_recorded_at` (last, default `None`), read from the
  existing column. Where it is empty, the start is used.

**The sweep:**

1. Read the held sessions inside the window that started over 24 hours ago
   (`held_session_ids_between`), and drop those with a report and those `notified_keys` already has.
2. Read the facts of the rest (`sessions_by_id`), and drop those recorded less than 24 hours ago and those
   whose teacher no longer teaches the student (`link_ends`).
3. For each, in its own transaction, check again and call `notify()`. A `DatabaseError` on one is logged
   with its id and the sweep goes on.

There is no row lock. Two sweeps at once write one notice, because of the log's unique key. `teacher_id`
narrows the sweep for the e2e seed.

**The beat slot**, for the conductor to confirm: `assessment-send-report-reminders`,
`crontab(minute="19")`, hourly. No other entry uses minute 19. Hourly, because the reminder then arrives
at about the time of day the teacher closed the session out, whatever their time zone; one daily run
would reach some teachers at night.

## Out of scope

- A notice for an edited or corrected report, a hidden rating, or "rate your session".
- A second reminder, a digest of several sessions, a user-chosen delay, quiet hours, push.
- Telling staff about missing reports: they have the list on `/staff/assessment`.
- Email credentials (the final setup step).

## Test plan

- **Report ready:** the student and both of two parents once each; an edit, a staff correction and a
  refused save send nothing; a rollback sends nothing; the writer is never told.
- **Reminder due:** both edges of the day and of the window; closed out late; every outcome and status;
  reported; teaching ended, and ended in one subject but not another; no recorded time.
- **Once:** a second sweep, and two at the same time, write one notice. One failing session does not stop
  the rest. A sweep with nothing new costs a fixed number of queries.
- **Send-time check:** reported, re-marked absent, window closed or teaching ended between the row and the
  send: no email.
- **Copy** in `en` and `ar`: the sentence, two zones, `dir="rtl"`, no name, address or report text, and a
  switched-off kind suppressed for that person only.
- **Beat branch:** the entry names a registered task and collides with no other.

**e2e (D3): one flow, about 20 s**, added to `dashboard/e2e/report-form.spec.ts` after the report is
filed. The teacher edits the report. The student's bell and the parent's each hold exactly one "A session
report is ready" for that session, and the parent's opens the report. The teacher's bell holds one "A
session has no report yet" that opens another session's report page.

**Not proved by e2e:** the emails (backend tests), the beat firing (CI runs no beat; the seed sweeps), a
real day's wait, Arabic in an inbox, Safari and iOS.

## Open questions

None for the owner. For the conductor: the reminder's timing and the beat slot above.
