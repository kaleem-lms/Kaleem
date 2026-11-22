---
spec: docs/superpowers/specs/2026-11-22-msg-moderation-design.md
status: approved (owner approved the spec, 2026-11-22)
---

Size L. Repos: backend, dashboard; meta for docs. Worktrees per runbook section 1:
`backend-msg-moderation`, `dashboard-msg-moderation`, branch `feat/msg-moderation`.

**Base.** `platform.staff_reads` (ADR-0069) lands with `adm-families-and-subscriptions`.
If that unit's backend is not on `origin/main` when building starts, create the backend
worktree from `origin/feat/adm-families-and-subscriptions` and merge `origin/main` (never
rebase) before hand-back. The dashboard worktree starts from `origin/main`. Its staff
routes sit beside families' and touch the same `StaffHomePage.tsx` and `routeTree.gen.ts`,
so merge whichever lands second and regenerate the route tree.

Every step: write the failing test, see it red, write the code, see it green. Each
regression test is mutation-checked: revert the fix and see it red. Focused runs use
`_tools/backend-gate.sh <wt> <test path>` / `_tools/dashboard-gate.sh <wt> <test path>`.

## Steps

### Backend (`kaleem/messaging/`)

1. [x] **Models + migration `0003_moderation`** (first numbered `0002`; renumbered when it was reconciled with `msg-group-chats`' `0002_group_chats`). Tests first in `tests/test_models.py`:
   - the two partial unique constraints, with a duplicate open report raising
     `IntegrityError` and a resolved one plus a new open one allowed;
   - the length checks on `note`, `staff_note` and `snapshot`.

   Then add `Message.unsent_at`, `MessageReport` and `MessagingSuspension` exactly as in the
   spec. Run `makemigrations messaging`. The gate's `makemigrations --check` must be clean.
2. [x] **Policy.** In `tests/test_policy.py`, add `member_suspended` rows:
   - a member on POST turns READ;
   - a reading parent stays READ;
   - a non-member stays NONE.

   Add the field to `ChatFacts` and the branch to `access`.
3. [x] **Suspension facts.** In `tests/test_services.py`, write a batch
   `_active_suspended_ids(user_ids, now)` and test it: lifted is ignored, `ends_at` in the
   past is ignored, and `ends_at == now` counts as ended. Wire it into `_facts_for` with one
   query per call. Then extend the access matrix (`test_access_matrix.py`): every chat of a
   suspended teacher is READ for both members. Bound the query count on `GET chats/` again
   with 20 chats.
4. [x] **Unsend.** `services.unsend_message(user, chat_id, message_id, now=None)` and
   `UNSEND_WINDOW = 10 min`. Tests:
   - author only;
   - 9:59 allowed, 10:00 refused;
   - a second unsend refused;
   - an unreadable chat answers 404 before validation;
   - `message_info` blanks the body and sets `unsent` for members;
   - `messages_after` returns `unsent_ids` (last hour);
   - the unread subquery excludes unsent.

   Then add the view and URL `chats/<id>/messages/<mid>/unsend/`, and add `unsent` to
   `MessageSerializer`.
5. [x] **Reports (member).** `services.report(user, chat_id, *, message_id, reason, note)`
   and `services.my_reports(user, chat_id)`. Tests:
   - each reader role may report (member, reading parent, a child);
   - staff are refused with 403;
   - a non-reader gets 404, identical to an unknown chat;
   - a message from another chat is 404;
   - a repeat returns the same report with `created=False`;
   - `reported` is the message author, or for a whole-chat report the teacher when the
     reporter is a parent or student, else the counterpart;
   - the snapshot equals the body and survives `unsend` and `erase_chats`;
   - the reason must be in the choices, and a 1,001-character note is 400.

   Then add the views `chats/<id>/reports/` (201/200) and `reports/mine/`, and the
   `chat-report` throttle: `base.py` 10/hour, raised in `local.py` and `test.py`, with the
   real rate tested via `override_settings`. CSRF is tested with `enforce_csrf_checks=True`.
6. [x] **Staff reads.** Services:
   - `staff_report_queue(status, page)`;
   - `staff_get_report(report_id)`, which raises `NotFoundError` unless the chat has an open
     report;
   - `staff_reported_messages(report_id)`, a queryset that includes unsent bodies.

   Views in `messaging/api/staff_views.py` with `permission_classes = [IsStaff]`, each
   calling `staff_reads.record(...)` with the three action names before it answers.
   Tests in `tests/test_staff_api.py`:
   - non-staff get 403 on every route;
   - the StaffRead row is written with the right subjects (the queue: every reporter and
     reported person listed; review and messages: both chat members);
   - patching `staff_reads.record` to raise fails the request with no body, under
     `transaction=True`;
   - after the last open report is resolved, review is 404;
   - an empty queue writes no row.
7. [x] **Resolve, suspend, lift.** `staff_resolve(actor, report_id, outcome, staff_note)`
   raises `ConflictError` when already resolved. `staff_suspend(actor, report_id, user_id,
   reason, note, ends_at)`:
   - the target must be a member of the report's chat;
   - a staff target is 403;
   - an `ends_at` in the past is 400.

   `staff_lift(actor, suspension_id)` and `GET suspension/` complete the step. Tests cover
   each rule and the end-to-end effect on `send_message`.
8. [x] **Personal data.** Write `personal_data_reports.py`, registered from
   `MessagingConfig.ready()` as `messaging.reports`. It exports the reports a person filed
   and their own suspensions. Erase refuses (as billing's hook does) while an open report
   names the person as reported; otherwise it blanks the notes and snapshots of their
   reports. Extend `erase_chats` to blank unsent bodies too. Tests:
   - `assert_hooks_honour_contract`;
   - the platform coverage guard;
   - refusal leaves nothing changed.
9. [x] **Tasks and hold.** `messaging/tasks.py`: `blank_unsent_messages` (30 days) and
   `purge_moderation_records` (12 months after resolution or after a suspension ends),
   both batched and idempotent. `services.retention_hold_chat_ids(now)` returns the chats
   with an open report or one resolved in the last 12 months. Tests cover the boundaries
   and a double run. No beat entry yet; it lands in a follow-up release, recorded in
   `ISSUES.md`.
10. [x] **i18n.** Every new user-facing string uses gettext with an Arabic entry in
    `messaging/locale/ar/LC_MESSAGES/django.po`. Compile the catalogue; the server-strings
    test stays green.
11. [x] **Seed.** (Checked: nothing to add. The e2e opens the parent-and-teacher chat through the
    UI, as the teacher, in its first flow.) If `seed_e2e` does not already create the `e2e.guardian`/`e2e.teacher`
    parent_teacher chat, the e2e opens it through the API in `beforeAll`. No new seed
    command is planned. Check this first, and if a seed is needed, add it to `seed_e2e_all`.

### Dashboard

12. [x] **Schemas and API.** `schemas.ts` gets `unsent`, `unsent_ids`, `Report` and
    `Suspension`. `api.ts`/`queries.ts` get `reportMessage`, `myReports`, `unsend` and
    `suspension`. The `thread.ts` merge applies `unsent_ids`. Tests come first in
    `thread.test.ts` and `queries.test.tsx`.
13. [x] **Member UI.**
    - `ReportDialog.tsx` + test: the reasons, the note count at 1,000, submit, the repeat
      state, and each `error_code`.
    - `MessageItem` actions + test: Report only on others' messages, Unsend only on own
      messages inside the window (fake timers), "Message unsent".
    - `ChatThread`'s **Report this chat**, and `SuspendedNotice` in `MessagesLayout`.
    - The `messaging` catalogue keys in `en`/`ar`.
14. [x] **Staff UI.** `src/features/admin/messaging/` (`schemas`, `queries`,
    `ReportQueue`, `ReportReview`, `SuspendDialog`) and the routes `staff/reports.tsx` and
    `staff/reports/{-$reportId}.tsx`, plus a **Reports** link on `StaffHomePage`. Add the
    `staffMessaging` catalogue to `i18n-namespaces.ts` (the parity and lazy-loader tests
    cover it). Tests cover the tabs, the empty, error, 404 and resolved states, the
    highlight, snapshot and unsent marking, and resolve/suspend/lift.
15. [x] **e2e.** Write `e2e/msg-moderation.spec.ts` with flows 1 to 4 of the spec, serial,
    with a per-run suffix. The guardian opens the thread before reporting, so no unread
    count is left behind for `messaging.spec.ts`'s badge assertions. Add `/staff/reports`
    to `e2e/routes/admin.ts` for the Arabic and reflow sweeps, and put the review route in
    `NOT_SWEPT`, citing flow 4.

### Meta (in `meta-msg-moderation`)

16. [x] Update `docs/architecture/messaging.md`: owns, public API, the staff surface, and
    personal data. Add a messaging moderation row to the CLAUDE.md D3 e2e table, stating
    that suspension is unit-tested only. Add an `ISSUES.md` line for the deferred beat
    entries. Write the journal line.

## Gates

- `_tools/backend-gate.sh <backend wt>` in full: migrate, `makemigrations --check`,
  pytest with coverage at the floor, ruff, format, `lint-imports` (no contract change
  expected). Also mypy, as backend CI runs it.
- `_tools/dashboard-gate.sh <dashboard wt>` in full (Node 22): tsc, lint, coverage at the
  floor, build, the built-CSS check, and the initial-JS budget at no more than +3,000
  bytes.
- `_tools/gitleaks-range.sh` per repo. Floors are never edited (dec-floor-ownership).
- The e2e flows are optional locally in a port slot; CI is the authority.

## Migrations

`messaging/0003_moderation` only. It adds a nullable column and three tables, with no
backfill and no data migration. It is safe with the previous release running (expand
only).

## Risks

- **StaffRead not on main yet.** Build on the families branch as above. If that unit
  changes `record`'s signature before merging, adapt; there is no fallback table
  (ADR-0069 forbids one).
- **Owner answers change scope.** Q3 "block" adds a model and an endpoint. Q6 "no unsend
  with minors" removes the blanking task. Q1's "20 messages around it" changes step 6's
  queryset. Re-plan before step 1 if any answer differs.
- **Counsel (Q5).** If counsel rejects refusing erasure, step 8's hook keeps reports and
  blanks only the person's notes. That is a contained change.
- **Policy regression.** `member_suspended` touches the safeguarding rule. The access
  matrix and the policy table are the guard, and they are mutation-checked.
- **Query count.** Suspension facts add one batched query. The existing bound test catches
  any per-chat query.
- **e2e cross-spec state.** Seeded chats are shared with `messaging.spec.ts`. Suspension
  is kept out of e2e, and reads clear unread counts. Every flow is checked against both
  spec orders.
- **Bundle.** Member UI code sits in the lazy messaging chunk. If the initial-JS budget is
  touched, move the report dialog behind a dynamic import.

## Verification

Each step's own tests are written first and mutation-checked. Then the full gates on
both worktrees, the four e2e flows in CI, and a manual click-through on staging as a
guardian, a teacher, a student and staff, in both themes, in Arabic RTL and at 320 px
(dec-d9-substitute). `hg-arabic-review` holds closure.
