---
spec: 2026-12-24-ntf-reminders-design.md
status: draft
---

**Worktrees** (runbook §1): `backend-ntf-reminders` and `dashboard-ntf-reminders` on
`feat/ntf-reminders`; meta is `meta-ntf-reminders`. Base the backend on `origin/main` once
`feat/ntf-beat-liveness` has merged; otherwise merge `origin/main` before handing back. Scratch files go
in a folder named `ntf-reminders`.

**TDD loop:** `_tools/backend-gate.sh <worktree> <test path>`. Each step starts with its failing tests.

## Steps

### Backend, release 1 (`feat/ntf-reminders`)

1. [x] **The send-time check** (`notifications`).
   Tests first:
   - `tests/test_kinds.py`: `test_a_kind_may_carry_a_still_due_check`,
     `test_registering_the_same_check_twice_is_a_no_op`
   - `tests/test_email_adapter.py`: `test_a_notice_no_longer_due_is_not_sent` (nothing in the outbox,
     delivery `failed` with `no_longer_due`), `test_a_notice_still_due_is_sent`,
     `test_a_kind_without_a_check_is_sent`, `test_the_check_gets_decoded_params` (a real `datetime`)

   Then `Kind.still_due: Callable[[Mapping[str, Any]], bool] | None = None` in `kinds.py`, the argument on
   `services.register_kind`, and the check in `email._send` between finding the kind and `_transmit`.
   Log the delivery id only.

2. [x] **`notified_keys`** (`notifications/dispatch.py`, exported from `services`).
   Test first, `tests/test_notify.py`: `test_notified_keys_returns_only_this_kinds_used_keys`,
   `test_notified_keys_ignores_rows_older_than_since`, `test_notified_keys_with_no_keys_asks_nothing`.
   One query on `kind`, `dedupe_key__in` and `created_at__gte=since` (the indexed column).

3. [x] **Kinds and copy** (`scheduling/reminders.py`).
   Tests first, new `scheduling/tests/test_reminders.py`: `test_kinds_registered` (default channels, not
   mandatory, params `session_id` and `starts_at`, a check each), `test_registering_twice_changes_nothing`.
   New `scheduling/tests/test_reminder_emails.py`, on the shape of `test_notice_emails.py`: both kinds in
   `en` and `ar`, UTC and `Africa/Cairo`, subject, sentence, `lang`/`dir`, the unsubscribe header, no
   full name or address in either part, and a body reads only `params`.

   Then `register_kinds()`, called from `SchedulingConfig.ready()`; four templates
   `templates/notifications/email/kinds/scheduling.session_in_a_day.{txt,html}` and
   `scheduling.session_in_an_hour.{txt,html}` (date, time and zone filters copied from
   `scheduling.session_rebooked.*`); the msgids in scheduling's `ar` catalogue.
   `still_due` is two module-level functions, because a lambda or `partial` would make a second
   registration look like a conflict.

4. [x] **The sweep.** Tests first, in `test_reminders.py`, always with a fixed `now`:
   - `test_what_is_due` (parametrised over the spec's table and both edges of each range)
   - `test_a_late_booking_gets_only_the_hour_reminder` (10 h, 40 min)
   - `test_a_weekly_session_written_by_a_renewal_gets_the_day_reminder` (through `generate_sessions`),
     `test_a_weekly_time_claimed_inside_a_day_gets_only_the_hour_reminder_first` (through `claim_slot`),
     `test_a_rebook_is_booked_when_it_is_made_not_when_the_weekly_time_was`
   - `test_no_reminder_for_a_session_that_is_not_scheduled` (cancelled through `cancel_session`, ended
     through `end_slot`, completed)
   - `test_a_rebooked_session_gets_its_own`, `test_a_start_edited_in_place_is_reminded_again`
   - `test_the_teacher_the_student_and_every_parent_are_told_once`
   - `test_a_person_who_switched_it_off_gets_none`
   - `test_a_second_sweep_writes_nothing`, `test_a_sweep_three_hours_late_still_sends`
   - `test_student_id_narrows_the_sweep`
   - `test_a_sweep_with_nothing_new_costs_the_same_for_two_sessions_and_twenty`
   - `test_one_failing_session_does_not_stop_the_rest` (`notify` patched to raise `DatabaseError` once;
     the id is logged; the next sweep sends it)
   - `test_still_due_says_no_when` (cancelled, moved, started, gone, the day one in its last hour)

   `transaction=True`, two connections, in `test_reminders_concurrency.py` on the shape of
   `test_notify_concurrency.py`:
   - `test_two_sweeps_at_once_remind_each_person_once`
   - `test_a_session_locked_by_a_cancellation_is_skipped`: hold the row, sweep, commit the
     cancellation, sweep again: no reminder at any point

   Then `send_session_reminders(now=None, *, student_id=None) -> int`. `DAY` and `HOUR` are named
   once and used by the due rule and by both checks. Catch `DatabaseError` only, outside the session's
   own `atomic()`.

5. [x] **The task.** Test first, `scheduling/tests/test_tasks.py`:
   `test_send_session_reminders_calls_the_service`. Then the thin task in `tasks.py`, no autoretry; its
   docstring says the beat entry follows one release later.

6. [x] **The e2e seed.** Test first, `test_seed_e2e_reminders.py`: refuses with `DEBUG=False`; the state
   below; a second run converges; no other student's session is reminded.
   - `seed_e2e.py`: `e2e.reminder.teacher@`, `.student@` and `.parent@kaleem.test`, the parent linked
   - `seed_e2e_reminders.py` in scheduling, on the shape of `seed_e2e_close_out`: a weekly time that
     overlaps no other seed, four sessions: one moved to +20 h, one to +50 min, one cancelled and then
     moved to +10 h, one left alone. Set the weekly time's `created_at` back two days, which is when its
     sessions were booked, so that only its status keeps the cancelled one quiet. After that
     transaction commits, call
     `send_session_reminders(student_id=...)` twice
   - one line at the end of `config/e2e_seeds.txt`

### Backend, release 2 (`feat/ntf-reminders-beat`, branched from `feat/ntf-reminders`)

7. [x] **The beat entry**, one commit. Test first: add to `FOLLOWUPS` in
   `tests/test_beat_schedule_followups.py`
   `"scheduling-send-session-reminders": ("kaleem.scheduling.tasks.send_session_reminders", "*", "2-59/10")`.
   Then the entry in `config/settings/base.py`, and the task docstring. The collision test there and
   `test_the_limit_follows_the_shortest_schedule` must pass unedited.

### Dashboard

8. [x] **The flow.** `e2e/accounts/reminders.ts`, spread into `e2e/fixtures.ts`; `countMail(request,
   {to, subject})` in `e2e/support/inbox.ts`; `e2e/session-reminders.spec.ts` as the spec describes. Wait
   for each mail first, then count, so a count of one is not read too early. The flow only reads, so a
   retry is safe. It must not call `clearInbox`: the mail is sent by the seed.

### Meta

9. [x] **Docs.** The ADR (ADR-0085; the conductor may renumber): reminders are worked out from the session, with no
   `ReminderSchedule`; the alternatives (a stored schedule, a Celery `eta` per booking) and why not.
   `docs/architecture/scheduling.md`: a "Session reminders" section.
   `docs/architecture/notifications.md`: the producer rows, `still_due`, `notified_keys`,
   `no_longer_due`, and the "Not here" line. Hand the conductor the D3 row and the journal line.

**Migrations:** none; `makemigrations --check` proves it.

## Gates

- `_tools/backend-gate.sh <worktree>` in full on both backend branches.
- `_tools/dashboard-gate.sh <worktree>` in full. e2e locally only if a slot is free; CI is the
  authority. `_tools/gitleaks-range.sh` on every branch. No coverage floor is edited.

**Mutation checks**, each seen red, then restored:

| Break | Goes red |
| --- | --- |
| drop the booked-ahead condition | `test_a_late_booking_gets_only_the_hour_reminder` |
| read the session row's `created_at` for a weekly session, in either of the two reads | `test_a_weekly_session_written_by_a_renewal_gets_the_day_reminder` |
| read the weekly time's `created_at` for a rebooked session | `test_a_rebook_is_booked_when_it_is_made_not_when_the_weekly_time_was` |
| add a random suffix to the dedupe key | `test_a_second_sweep_writes_nothing`, the two-sweeps test, the e2e counts |
| remove the start from the key | `test_a_start_edited_in_place_is_reminded_again` |
| remove the re-check under the lock, and the lock | `test_a_session_locked_by_a_cancellation_is_skipped` |
| remove the check in `email._send` | `test_a_notice_no_longer_due_is_not_sent` |
| remove `notified_keys` from the sweep | the query-count test, and only that one: the database key still holds |
| beat at `*/5` | the liveness limit test |

## Landing

1. Release 1: backend `feat/ntf-reminders` and the dashboard, one meta PR with the docs.
2. After it has deployed: backend `feat/ntf-reminders-beat` as a pin bump. Merge `origin/main` into it
   first. Never in the same release as step 1.

## Verification

**Staging, by the conductor, after release 2,** with one unit's pool accounts (their mail is
suppressed, so this checks the bell):

1. A session 24 h 15 min out: within 25 minutes the student, the parent and the teacher each have one
   "within 24 hours" item. An hour before it, one "within the hour".
2. Cancel another due session before its sweep: no reminder.
3. Deploy, or run a second beat, across a due moment: still one each.
4. The bell and the settings card in Arabic at 320px, both themes.

`hg-staging-reminder-check` (the owner) covers the email half once credentials exist, after
`hg-staging-throwaway-cleanup`.

## Risks

- **First run.** The first sweep reminds everyone with a session in the next 24 hours, at once and
  correctly. Expected; not a fault.
- **Noise while email is unconfigured.** `notify()` logs one ERROR for each call, so staging gets one per
  session per reminder. Existing behaviour for every notice; if error tracking lands first, tell the
  conductor.
- **Lock order.** The sweep holds a session row and inserts rows that reference users, the order
  `cancel_session` already uses. It locks no assignment, so it never blocks a booking. A deadlock with
  an erasure loses one session's transaction, which step 4 logs and the next sweep repeats.
- **Seeds.** The e2e sweep must stay narrowed to its student: an open one would put reminders in the
  bells other specs count.
- **A long-lived local database** keeps earlier runs' mail and notices, so the counts fail on a second
  seed there (the existing `ISSUES.md` limit on `seed_e2e_booking_notices`). CI starts empty.
- **Parallel units** edit `scheduling`; conflicts in `apps.py`, `tasks.py` and `e2e_seeds.txt` are
  additive.
