---
spec: docs/superpowers/specs/2026-12-14-msg-retention-design.md
status: approved
---

Worktree: `backend-msg-retention` on `feat/msg-retention` (runbook section 1). Backend only:
no migration, no dependency change, no env var, no dashboard change. Never edit a coverage
floor. Run tests only through `_tools/backend-gate.sh`. Merge `origin/main` (never rebase)
right before each hand-back. Two parts, because a new task name deploys one release before
its beat entry (blue-green rule).

## Steps

### Part 1: the job, no beat entry

1. [ ] **`scheduling.services.link_ends`.** Tests first, in
   `kaleem/scheduling/tests/test_read_api.py`:
   - a pair with one `ACTIVE` and one ended assignment → `None`;
   - a pair with two ended assignments → the later `ended_at`;
   - a pair whose only ended row has `ended_at=None` → no key;
   - an unknown pair, and a pair sharing a teacher or student with a requested pair but not
     itself requested → no key;
   - empty input → `{}` with no query; any input → exactly one query
     (`django_assert_num_queries(1)`).

   Implement as one `values_list("teacher_id", "student_id", "status", "ended_at")` over
   `teacher_id__in` and `student_id__in`, folded in Python to the requested pairs. Add it to
   the module docstring's id-scoped reads ("THE CALLER AUTHORIZES").
2. [ ] **Clock start.** Tests first, in a new `kaleem/messaging/tests/test_chat_retention.py`
   (keep `test_retention.py` for moderated content). Use the conftest helpers (`assign`,
   `link_parent`, `make_group`) and set `ended_at` explicitly: `end_assignment` sets only the
   status, which is exactly the null-`ended_at` fallback case. Cover every row of the spec's
   "Clock" test plan through `services.purge_expired_chats(now=...)` with fixed instants
   (365 days exactly is due; one second inside is not). Implement the private helpers in
   `services.py`: candidates (`Greatest(created_at, last_message_at) <= cutoff`, excluding the
   hold set, keyset by id), then per-batch link ends (one `link_ends` call, one
   `ChatMembership` query for group seats, `identity_services.get_children` once per distinct
   parent).
3. [ ] **Hold.** Tests: open report kept; resolved 11 months ago kept; resolved 12 months ago
   purged; a report inserted after the scan (monkeypatch the candidate step to insert it)
   keeps the chat. Implement the per-chat transaction: `select_for_update` on the chat row,
   then re-check the hold with one `exists()`.
4. [ ] **Attachments.** Tests, using the autouse `uploads_store` and `stored_objects`: a purged
   chat's upload row is gone and its object is gone after commit
   (`django_capture_on_commit_callbacks(execute=True)`); a missing upload row is skipped;
   with the `not_configured` fixture the chat, its messages and its attachment row all
   survive and the skip is logged (`caplog`, chat id only, no body); another chat's file is
   untouched. Implement: collect upload ids, `delete_upload` each (suppress `NotFoundError`),
   catch `content_services.StorageNotConfigured` around the chat's atomic block.
5. [ ] **Cascade.** Tests: messages, memberships, attachment rows and an old resolved report
   go with the chat; a `MessagingSuspension` that cited the report stays with
   `report_id is None`; a second, not-due chat is untouched.
6. [ ] **Batches, idempotence, task.** Tests: `RETENTION_BATCH_SIZE=2` with five due chats
   and three not-due chats interleaved by id → 5 purged, terminates; a second run → 0; add
   `test_the_purge_task_runs_the_service` beside the existing task test. Implement
   `tasks.purge_expired_chats` as a thin wrapper, export `purge_expired_chats` in `__all__`,
   add it to the services docstring's retention bullet, and log one summary line through a
   module `logger` (counts only). Update the `tasks.py` docstring: three tasks, beat entry in
   the next release.
7. [ ] **Mutation checks.** For each regression test above, revert the line it guards and see
   red: the `>=` boundary, the `ACTIVE` short-circuit, the activity floor, the `left_at`
   minimum, the hold re-check, the `StorageNotConfigured` rollback, the keyset advance. Record
   each in the hand-back.
8. [ ] **Full gate.** `_tools/backend-gate.sh <wt>`: migrate, `makemigrations --check` (no
   migration expected), pytest with coverage, ruff, ruff format, lint-imports.
9. [ ] **Hand-back** with the close-out notes: `docs/architecture/messaging.md` (the retention
   bullets now name the job and its clock; the scheduling read in the public API table),
   `docs/architecture/scheduling.md` (the new read), the `ISSUES.md` attachment line closed,
   a D3 row ("message retention: no e2e by design, 12-month clock, backend tests"), and a
   journal line.

### Part 2: the beat entry (one release after Part 1 deploys)

10. [x] In `config/settings/base.py`, add `messaging-purge-expired-chats` →
    `kaleem.messaging.tasks.purge_expired_chats` at the conductor's slot (04:37 is free on
    main today). **Done 2026-12-15** in the beat follow-ups (meta #366), at 04:37 UTC. Tests first in `kaleem/messaging/tests/test_beat_schedule.py`: the entry
    exists and names a registered task, its crontab, its registered name; the existing
    no-collision test covers the slot. Full gate again.

## Risks

- **Run time.** `CELERY_TASK_SOFT_TIME_LIMIT` is 60 s. Each chat commits alone, so a stopped run
  keeps its progress and the next night continues. The first real run purges nothing (no link
  has been ended for 12 months yet).
- **Per-parent reads.** `get_children` runs once per distinct parent among a batch's
  `parent_teacher` candidates. Bounded and nightly; no new identity API in this unit.
- **A link restarting during the run.** If an assignment is re-created between the scan and the
  delete with no message posted yet, the old chat is deleted and the next message opens a new
  one. The old history was due at scan time. Accepted, noted in the spec (What the job does, step 3).
- **Storage not configured on staging** (credentials deferred): attachments cannot exist
  there, so nothing is skipped; the skip path is covered by the `not_configured` fixture.
- **Wrong deletion is irreversible.** Mitigated by the activity floor, the hold re-check under a
  row lock, and boundary tests on every clock input.

## Verification

Each step: its focused tests red first, then green, through
`_tools/backend-gate.sh <wt> kaleem/<app>/tests/<file>.py`. The whole: the full backend gate
green; every regression test mutation-checked; `makemigrations --check` clean; CI green on
the conductor's push. No e2e (spec, Test plan). Staging: after Part 2, the beat log shows the
task dispatched and returning 0.
