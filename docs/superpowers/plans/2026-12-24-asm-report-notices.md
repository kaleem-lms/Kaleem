---
spec: 2026-12-24-asm-report-notices-design.md
status: draft
---

**Worktrees** (runbook §1): `backend-asm-report-notices` and `dashboard-asm-report-notices` on
`feat/asm-report-notices`, and `meta-asm-report-notices`. `ntf-reminders` was not on the trunks when this
was written: branch from `feat/ntf-reminders` in each repo unless it has landed, and merge `origin/main`
(`origin/master` in meta) before handing back. Scratch files go in a folder named `asm-report-notices`.

**TDD loop:** `_tools/backend-gate.sh <worktree> <test path>`. Each step starts with its failing tests.

## Steps

### Backend, release 1 (`feat/asm-report-notices`)

1. [ ] **When a session was recorded** (`scheduling/services.py`).
   Test first, beside the other `SessionInfo` tests in scheduling:
   `test_session_info_says_when_the_outcome_was_recorded` (set after `complete_session`, `None` before).
   Then `outcome_recorded_at: dt.datetime | None = None`, last on `SessionInfo`, filled in
   `_session_info`. No serializer changes: none dumps the dataclass whole.

2. [ ] **The kinds and the copy** (`assessment/notices.py`).
   Tests first, new `assessment/tests/test_notices.py`: `test_kinds_registered` (default channels, not
   mandatory, the params in the spec, a check on the reminder only) and
   `test_registering_twice_changes_nothing`. New `test_notice_emails.py`, on the shape of scheduling's
   `test_reminder_emails.py`: both kinds in `en` and `ar`, UTC and `Africa/Cairo`, subject, sentence,
   `lang`/`dir`, the unsubscribe header; no name, address, subject or report text in either part; a body
   file in both formats for each kind.

   Then the registration, called from `AssessmentConfig.ready()`; the templates
   `assessment/templates/notifications/email/kinds/assessment.report_ready.{txt,html}` and
   `assessment.report_reminder.{txt,html}` (date, time and zone filters and escaping copied from
   `scheduling.session_in_a_day.*`); the msgids in assessment's `ar` catalogue, compiled.
   Titles use `pgettext_lazy("notification", ...)`. `still_due` is a module-level function, so that
   registering twice is not a conflict.

3. [ ] **Report ready.** Tests first, in `test_notices.py`:
   - `test_the_student_and_every_parent_are_told_once` (two parents; link and key as in the spec)
   - `test_editing_a_report_tells_nobody`, `test_a_staff_correction_tells_nobody`
   - `test_a_refused_save_tells_nobody` (not the teacher, window closed, invalid content)
   - `test_a_rolled_back_save_tells_nobody`
   - `test_a_teacher_who_is_the_parent_is_not_told_of_their_own_report`
   - `test_a_person_who_switched_it_off_gets_none`

   Then `notices.report_ready(report_id, info, *, author_id)`, and in `save_report` one
   `transaction.atomic()` around the write and, when `update_or_create` says it created the row, the call.
   `notices.py` must not import `services.py`, which imports it.

4. [ ] **The sweep** (`assessment/reminders.py`). Tests first, new `test_reminders.py`, always with a
   fixed `now`. The `make_session` helper in `conftest.py` gains `recorded_at=None`.
   - `test_what_is_due`, parametrised: recorded 23 h 59 m and 24 h ago; started just inside 7 days and
     exactly 7 days ago; `student_absent`, `teacher_absent`, no outcome, scheduled, cancelled; reported
   - `test_a_session_closed_out_late_waits_a_day_from_then`,
     `test_a_session_with_no_recorded_time_counts_from_its_start`
   - `test_a_teacher_who_no_longer_teaches_the_student_is_not_reminded`,
     `test_teaching_another_subject_still_counts`
   - `test_only_the_teacher_is_told`, `test_the_link_opens_that_sessions_report`,
     `test_a_teacher_who_switched_it_off_gets_none`
   - `test_a_second_sweep_writes_nothing`, `test_a_late_sweep_still_sends`,
     `test_teacher_id_narrows_the_sweep`
   - `test_a_sweep_with_nothing_new_costs_the_same_for_two_sessions_and_twenty`
   - `test_one_failing_session_does_not_stop_the_rest` (`notify` raises `DatabaseError` once; the id is
     logged; the next sweep sends it)
   - `test_still_due_says_no_when` (reported, re-marked `teacher_absent`, window closed, teaching ended,
     session gone), and one test through the email adapter: nothing in the outbox and `no_longer_due`

   `transaction=True`, two connections, in `test_reminders_concurrency.py` on the shape of
   scheduling's: `test_two_sweeps_at_once_remind_the_teacher_once`.

   Then `REMIND_AFTER = dt.timedelta(hours=24)`; one `_still_due(session_id, now)` (held, window open, no
   report, `is_active_teacher_of`; `NotFoundError` means no), used by the kind's check and again inside
   each session's transaction; and `send_report_reminders`. The 24 hours belong to the sweep, not to
   `_still_due`: once passed they stay passed. The window is asked of `close_out_window`, never copied.
   `since` for `notified_keys` is `now - CLOSE_OUT_WINDOW`. Catch `DatabaseError` only, outside the
   session's own `atomic()`.

5. [ ] **The task.** Test first, new `assessment/tests/test_tasks.py`:
   `test_send_report_reminders_calls_the_service`. Then the thin task in `tasks.py`, no autoretry; its
   docstring says the beat entry follows one release later.

6. [ ] **The e2e seed.** Test first, in `test_seed_e2e_assessment.py`: after the seed the assessment
   teacher has one reminder, for `heldUnreported`; the student and the parent have one report-ready
   notice, for `heldReported`; no other teacher is reminded. Then, after `seed_e2e_assessment`'s
   transaction, call `send_report_reminders(now=<now + REMIND_AFTER>, teacher_id=teacher.id)`: the seed
   closes its lessons out at the moment it runs, so the sweep's clock is moved and the shared lesson
   fixture is not. No new account, command or line in `config/e2e_seeds.txt`.

### Backend, release 2 (`feat/asm-report-notices-beat`, branched from `feat/asm-report-notices`)

7. [ ] **The beat entry**, one commit. Test first: add to `FOLLOWUPS` in
   `tests/test_beat_schedule_followups.py`
   `"assessment-send-report-reminders": ("kaleem.assessment.tasks.send_report_reminders", "*", "19")`.
   Then the entry in `config/settings/base.py` and the task docstring. Run the collision test with
   `feat/ntf-reminders-beat` merged in as well (its minutes are 2, 12, 22 and so on).

### Dashboard

8. [ ] **The flow**, in `e2e/report-form.spec.ts` after "a filed report persists...", as the spec
   describes. Rows are matched by title **and** by the session's link, never by the bell's total. The
   parent's click must show the text just saved. The teacher's reminder is for `heldUnreported`, which
   `report-panels.spec.ts` may already have filed, so expect a report page (`/session report$/`) and not
   the empty form. A retry finds the first attempt's notice and the count is still one. Update the file's
   header and the notes in `e2e/accounts/assessment.ts`.

### Meta

9. [ ] **Docs.** `docs/architecture/assessment.md`: a "Notices" section, "Boundaries" (it now calls
   `notifications.services`), "Not here yet", and the seed. `docs/architecture/notifications.md`: the
   producer rows and the list of callers. `docs/architecture/scheduling.md`: the new `SessionInfo` field,
   if it lists them. No ADR. Hand the conductor the D3 row and the journal line.

**Migrations:** none; `makemigrations --check` proves it.

## Gates

- `_tools/backend-gate.sh <worktree>` in full on both backend branches; `_tools/dashboard-gate.sh
  <worktree>` in full. e2e locally only if a slot is free; CI is the authority.
- `_tools/gitleaks-range.sh` on every branch and `_tools/semgrep-unit.sh asm-report-notices` once all is
  committed. No coverage floor is edited.

**Mutation checks**, each seen red, then restored:

| Break | Goes red |
| --- | --- |
| notify on every save, with a random key suffix | `test_editing_a_report_tells_nobody`, the e2e counts |
| count the day from the start | `test_a_session_closed_out_late_waits_a_day_from_then` |
| drop the teaching check in the sweep's filter **and** in `_still_due` | `test_a_teacher_who_no_longer_teaches_the_student_is_not_reminded` |
| drop the report check in `_still_due` | `test_still_due_says_no_when` |
| add a random suffix to the reminder's key | the second-sweep and two-sweeps tests |
| remove `notified_keys` from the sweep | the query-count test only |
| remove the call in `save_report` | the report-ready tests, the e2e flow |

## Landing

1. Release 1: backend `feat/asm-report-notices` and the dashboard, one meta PR with the docs, after
   `ntf-reminders` has landed.
2. After it has deployed: backend `feat/asm-report-notices-beat` as a pin bump, with `origin/main` merged
   in first. Never in the same release as step 1.

## Verification

**Staging, by the conductor, after release 2,** with the pool accounts (their mail is suppressed, so this
checks the bell):

1. File a report as the pool teacher: the student and the parent each have one item, and it opens the
   report. Edit the report: still one.
2. A held session recorded over 24 hours ago with no report: within the hour its teacher has one item that
   opens the form. It is still one after the next run.
3. The bell and the settings card in Arabic at 320px, both themes.

## Risks

- **First run.** It reminds each teacher of every held, unreported session of the last week, at once.
  Expected; the window is the limit.
- **A teacher who writes no reports** gets one notice per session. The switch is the relief; a digest is
  out of scope.
- **Seeds file reports**, so the assessment and oversight students and the linked parent now start with
  notices in the bell. A spec that counts those bells would change; none does today.
- **Noise while email is unconfigured.** `notify()` logs one ERROR per call, as for every notice.
- **Parallel units.** Conflicts are likely in `assessment/services.py`, `base.py` and
  `test_beat_schedule_followups.py`; all are additive.
