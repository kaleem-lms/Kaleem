---
spec: docs/superpowers/specs/2026-11-22-ntf-booking-notifications-design.md
status: approved
---

## Setup

- **Worktrees** (runbook §1), each on branch `feat/ntf-booking-notifications`:
  - `kaleem-worktrees/backend-ntf-booking-notifications`
  - `kaleem-worktrees/dashboard-ntf-booking-notifications` (e2e only)
- **Dependency:** in the backend worktree, run
  `git merge --no-edit feat/ntf-email-foundation`, the local branch. Merge `origin/main`
  again right before hand-back.
- **Shared files.** Keep both sides on a merge. These overlap with `sched-teacher-no-show`
  and `ntf-inapp-feed`:
  - `booking.py`
  - `test_close_out_matrix.py`
  - `config/e2e_seeds.txt`
  - `identity/.../seed_e2e.py`
  - `config/settings/base.py` (the beat schedule)
- **Merge order:** after `ntf-email-foundation` has **deployed**. The e2e flow's step 3
  needs `ntf-inapp-feed` to have merged first.

## Steps

1. [ ] **Kinds (red, then green).** Write `scheduling/tests/test_notices.py::test_kinds_registered` first:
   - five keys, each with `channels == {"in_app","email"}`;
   - `mandatory` true for `session_cancelled` and `weekly_time_ended` only;
   - params `{"starts_at": datetime}` or `{"weekly_at": datetime}`;
   - every title lazy.

   Then add `scheduling/notices.py` (`register()` with `pgettext_lazy("notification", …)`)
   and call it from `SchedulingConfig.ready()`.
2. [ ] **Recipients helper.** Test first: `notices.parties(assignment, exclude=actor_id)`
   returns the teacher, the student and every linked parent, minus the actor, with no
   duplicates. Cover two parents and an actor who is a parent. Implement it on
   `identity_services.get_parent_user_ids`.
3. [ ] **Cancel.** Test first, in `test_notices.py`, using `django_capture_on_commit_callbacks`:
   - teacher, student and parent each cancel, and the recipients are exactly the other
     parties;
   - the link is `/schedule`, the param is `starts_at`, and the dedupe key is
     `session:{id}:cancelled`;
   - a 403 or 409 writes no `Notification`.

   Then call `notices.session_cancelled(...)` from `cancel_session`, after
   `_apply_cancellation`, and not from inside it.
4. [ ] **End slot.** Test first: four future sessions plus `end_slot` give one
   `weekly_time_ended` per recipient and **zero** `session_cancelled`. `weekly_at` is the
   next occurrence. `end_slot_as_family` from a parent excludes that parent. Then
   implement.
5. [ ] **Claim and rebook.** Test first:
   - `claim_slot` sends `weekly_time_booked` to the teacher and the parents, and not to
     the student who claimed;
   - a parent claiming for a child notifies the teacher and the child;
   - `reschedule_session` sends `session_rebooked`, keyed by the new session's id, to the
     teacher;
   - a refused claim or rebook writes nothing.

   Then implement.
6. [ ] **Close-out step.** Extend `test_close_out_matrix.py` first:
   - a `notices` column in `_observed()`, read as
     `(kind, sorted roles)` from `Notification`;
   - `_before()` gives `()`;
   - the `_expect()` rule from the spec.

   Add `kaleem.scheduling.tests.* -> kaleem.notifications.models` to the scheduling
   mirror contract (ADR-0059 §2). Then add step 9 to `_close_out` and its docstring:
   `student_absent` → `notices.session_missed`. Leave the RESERVED line on step 8 for the
   other units.
7. [ ] **Email bodies.** Test first, in `test_notice_emails.py`: render each kind through
   `kaleem.notifications.email.send_delivery` with locmem and assert:
   - the subject equals the title;
   - the time is in the recipient's zone (Cairo and UTC);
   - in `ar`, `dir="rtl"` and an Arabic month name;
   - neither part contains either party's `full_name` or email.

   Then add `scheduling/templates/notifications/email/kinds/scheduling.<kind>.{txt,html}`
   and run `makemessages -l ar` for scheduling. The Arabic drafts are marked for
   `hg-arabic-review`.
8. [ ] **Beat entries.** Test first: `CELERY_BEAT_SCHEDULE` holds
   `notifications-purge-expired` (daily) and `notifications-sweep-pending-email` (every 5
   minutes), each naming an existing task. Ask the conductor for the daily slot. Skip any
   entry another producer has already landed (check at freshness).
9. [ ] **e2e seed.** Test first, in `test_seed_e2e_booking_notices.py`:
   - it refuses when `DEBUG=False`;
   - two runs converge on one weekly time with four sessions, the farthest more than 24 h
     ahead.

   Implementation:
   - two accounts in `identity`'s `seed_e2e` (`e2e.notice.teacher@` and
     `e2e.notice.student@kaleem.test`);
   - `seed_e2e_booking_notices`, modelled on `seed_e2e_rebook`;
   - one line appended to `config/e2e_seeds.txt`.
10. [ ] **e2e flow.** In the dashboard worktree:
    - add `e2e/booking-notices.spec.ts`, plus its entries in `e2e/accounts/booking.ts`;
    - use `clearInbox`/`waitForMail` from `e2e/support/inbox.ts`;
    - the steps are in the spec's test plan.

    Mutation-check both halves: remove `notify()` and see red at step 2; break the commit
    and see red at step 3.
11. [ ] **Mutation-check the unit tests.** Each of these must turn its test red:
    - move the cancel notice into `_apply_cancellation`, and the end-slot test goes red;
    - stop excluding the actor;
    - drop `mandatory=True`;
    - print `{{ user }}` in a body template.
12. [ ] **Gates and hand-back:**
    - `backend-gate.sh <wt>` (full: pytest, coverage, ruff, `lint-imports`, mypy);
    - `dashboard-gate.sh <wt>` (full), which lints the new e2e file even though there is no
      `src` change;
    - the optional e2e slot run;
    - `gitleaks-range.sh` for both worktrees;
    - the hand-back block from runbook §3.

    Update `docs/architecture/scheduling.md` and `notifications.md` (the first producer and
    the kinds table) in the meta worktree.

## Migrations

None. `makemigrations --check` must stay clean.

## Risks

- **The transitive contract (ADR-0059 §4).** Assessment and messaging import
  `scheduling.services`. Both are producers, so they may reach `notifications.services`.
  Analytics does not import scheduling on `origin/main`. If `lint-imports` breaks anyway,
  that is an ADR matter: escalate rather than widen.
- **Seeds now send notices.** `seed_e2e_*` and `seed_staging_pool_lessons` call
  `claim_slot` and `complete_session`. The pool domain is suppressed. The e2e mail goes to
  mailpit, and specs clear their own inbox. `seed_load_scheduling` uses
  `load.kaleem.test`, which is **not** suppressed. Find out where the load harness runs.
  If it is staging, add that domain to `EMAIL_SUPPRESSED_DOMAINS` and pin it with a test.
- **Staging logs ERROR** for each email delivery until `hg-ses-production`
  (`channel_unconfigured`). This is the behaviour `ntf-core` decided, and it is expected.
  Note it in the staging verification.
- **The e2e depends on the bell.** If `ntf-inapp-feed` has not merged, step 3 cannot run.
  The conductor orders it first. Step 3 is not dropped.
- **Merge conflicts with `sched-teacher-no-show`** in `_close_out` and the matrix: each
  unit adds its own column and step, and both are kept.
- **Arabic copy** is held for `hg-arabic-review`. That holds spec closure, not the merge.

## Verification

- **Each step:** its focused test goes red before the code and green after, run with
  `backend-gate.sh <wt> <test path>`.
- **The whole unit:**
  - the full backend gate is green;
  - the e2e flow is green in CI, and the run log names `booking-notices.spec.ts`;
  - the mutation checks in steps 10 and 11 were observed red;
  - after the deploy, a staging click-through per `dec-d9-substitute`: a cancellation
    shows in the teacher's bell, in both themes, in Arabic RTL and at 320px.
