---
spec: docs/superpowers/specs/2026-11-22-msg-notifications-design.md
status: draft
---

Size S. The backend work is in `backend`. One e2e flow goes in `dashboard/e2e`. There is
no migration, no endpoint and no dependency change. Do not start until the owner has
approved the spec's three proposals.

## Setup

Both worktrees are created as runbook section 1 says, on `feat/msg-notifications`.

1. **Backend.** In `${R}/backend-msg-notifications`, merge the local branches
   `feat/ntf-email-foundation` and then `feat/ntf-inapp-feed` (merges, never rebases).
   Merge `origin/main` again right before hand-back. Run a focused gate on
   `kaleem/notifications kaleem/messaging` to confirm the merged base is green before
   writing anything.
2. **Dashboard.** In `${R}/dashboard-msg-notifications`, merge the local branch
   `feat/ntf-inapp-feed`, because the bell lives there. Then run
   `pnpm install --frozen-lockfile`.

## Steps

1. [ ] **The kind (red, then green).** Write `kaleem/messaging/tests/test_notices.py::test_the_new_message_kind_is_registered`.
   It asserts `get_kind("messaging.new_message")` has `channels == {"in_app", "email"}`,
   `mandatory is False` and `params == {}`, and that its title is lazy. It fails with
   `UnknownKindError`. Then:
   - Add `kaleem/messaging/notices.py` with `NEW_MESSAGE`, `_TITLE = pgettext_lazy("notification", "New message")`
     and `register_kinds()`.
   - Call `register_kinds()` from `MessagingConfig.ready()`.
2. [ ] **Who is told (red).** Write these tests using the conftest cast (`teacher`,
   `student`, `child`, `parent`):
   - `test_a_teachers_message_notifies_the_student_only`
   - `test_a_students_message_notifies_the_teacher_only`
   - `test_parent_teacher_chat_members_notify_each_other`
   - `test_the_childs_parent_is_not_told_about_the_childs_chat`
   - `test_the_link_is_the_thread`, which expects `/messages/<id>`

   Read the rows only through `notifications.services.list_feed` / `unread_count` /
   `feed_item`, never the models. Add `notify_new_message(chat, message)`, which reads the
   other member's `last_read_message_id` from `ChatMembership` (0 if the row is absent)
   and calls `notify(..., recipient_ids=[other], link=..., dedupe_key=f"chat:{chat.id}:after:{pointer}")`.
   Call it inside `send_message`'s existing `atomic()` block, after `Message.objects.create`.
   That is the only edit to `services.py`.
3. [ ] **Coalescing.** Write these tests:
   - `test_two_messages_before_a_read_make_one_notice_and_one_email`
   - `test_a_message_after_mark_read_makes_a_new_notice`
   - `test_the_recipients_own_pointer_decides_not_the_authors`. The author has read
     everything and the recipient has not, so one notice still goes out.

   **Mutation check:** change the key to `f"message:{message.id}"`. The first test must
   go red ("2 != 1"). Revert it.
4. [ ] **No content in the email.** Write `test_the_email_carries_no_message_text_or_sender_name`.
   - Set `settings.NOTIFICATIONS_EMAIL_CHANNEL = "kaleem.notifications.email.EmailChannelAdapter"`
     and `settings.FRONTEND_URL`. The test settings run Celery eagerly and use the locmem
     backend.
   - Send a body containing a distinctive token, from an author whose `full_name` is
     distinctive, inside `django_capture_on_commit_callbacks(execute=True)`.
   - Assert that `mail.outbox` has one message, and that its subject, its text and its
     HTML alternative contain neither token.

   **Mutation check:** temporarily pass the body through a param or a kind-specific
   template, and see the test go red. Revert it.
5. [ ] **Transaction and refusals.** Write these tests:
   - `test_no_email_before_commit` (callbacks captured, not executed: outbox empty)
   - `test_a_rolled_back_send_leaves_no_notice` (wrap the send in `atomic()` and raise)
   - `test_refused_sends_notify_nobody`, parametrised: an empty body, a read-only chat
     (the assignment ended), an unknown chat
   - `test_email_switched_off_still_writes_the_in_app_item` (`set_preference(..., enabled=False)`)
6. [ ] **Query bound.** Write `test_send_message_query_count_is_bounded` with
   `django_assert_max_num_queries(N)`. Set N to the measured count. Record the count
   without notices in the commit message, so the reviewer sees what notices added. That
   should be about 4: the pointer, the preferences, the `get_or_create` and the delivery
   insert.
7. [ ] **Catalog.** Add the `msgctxt "notification"` / `"New message"` entry to
   `kaleem/messaging/locale/ar/LC_MESSAGES/django.po`. The proposed Arabic is
   `"رسالة جديدة"`, flagged for `hg-arabic-review`. Compile it the way the repo does.
   Then `tests/test_translation_catalogs.py` must pass.
8. [ ] **Beat entries (conditional).** At hand-back, if no producer has merged yet,
   `CELERY_BEAT_SCHEDULE` on `origin/main` still lacks `notifications-purge-expired` and
   `notifications-sweep-pending-email`. In that case add both in the beat slot the
   conductor assigns, and copy the schedule style from the neighbouring entries. Their
   cadence is the conductor's call. Then extend the existing beat-schedule test, if one
   pins the set, and report `needs: beat slot` in the hand-back. If another producer
   added them first, skip this step.
9. [ ] **e2e (dashboard).** In `e2e/messaging.spec.ts`'s serial describe, add one test
   after flow 1. It reuses the `chatId` that flow 1 sets.
   - The teacher sends a second message.
   - The `booked` student logs in. Their bell panel has exactly one list item whose link
     `href` is `/messages/${chatId}` and whose text is "New message". Clicking it lands on
     `/messages/${chatId}`.
   - The `guardian` logs in. Their bell panel has no link to `/messages/${chatId}`.
   - Match by href and title, never by the bell's total.
   - The file's header gets one line saying what this covers and what it does not: the
     email, which the backend tests own.
   - Make sure the later flows' badge assertions still hold: that unit measured the nav
     badge, not the bell.

   **Mutation check:** with the `notify_new_message` call removed from `send_message`, the
   flow must fail at the first bell assertion. Run that locally in an e2e slot, or say in
   the hand-back that it was not run.
10. [ ] **Docs (meta worktree).**
    - In `docs/architecture/messaging.md`, line 36 ("will" becomes "does") and line 163,
      plus one short "Notices" section with the kind, the dedupe rule and the parent rule.
    - In `docs/architecture/notifications.md`, note that messaging is the first or a
      further producer.
    - Add one `ISSUES.md` line: "Opening a chat directly does not mark its bell notice
      read; needs a notifications 'read by link' service".

## Gates

- TDD loop: `"${R}/_tools/backend-gate.sh" "${R}/backend-msg-notifications" kaleem/messaging/tests/test_notices.py`.
- Before hand-back, run the full backend gate (migrate, `makemigrations --check`,
  pytest with coverage, ruff, format, lint-imports), plus mypy as CI runs it. Run the
  dashboard gate on the dashboard worktree (tsc, lint, the coverage run, build): the only
  change there is an e2e file, and the merged bell branch must stay green. CI is the
  authority for e2e.
- Run `gitleaks-range.sh` over `origin/main..HEAD` in both worktrees, and the runbook
  section 3 freshness, cleanliness and floor-untouched checks. Never edit a floor.
- `lint-imports` must stay at all contracts kept, with no new `ignore_imports`.

## Migrations

None. `makemigrations --check` must stay clean. The kind lives in the Python registry, so
no notifications migration is written either.

## Risks

- **The dependency branches move before landing.** Re-merge them, never rebase, and
  re-run the full gate. If `notify()`'s or the feed's signature changes, adjust
  `notices.py` only.
- **Blue-green.** A previous-colour worker may record `unknown_kind` for an email in the
  overlap window on the first deploy. The spec accepts this. If the reviewer rejects it,
  the fallback is two releases: register the kind first, then call `notify` in the
  following PR.
- **Staging logs an ERROR for every message notice** (`channel_unconfigured`) until the
  mail credentials step. That is by design (ntf-core). Say so in the hand-back, so nobody
  reads it as a regression.
- **The e2e flow shares the seeded chat** with the existing serial flows. Adding a second
  message changes what later flows see in the thread. Those flows match their own
  per-run bodies, but re-check every later assertion that counts messages or unread
  items.
- **Coverage.** All new code is covered by the tests above. If the merged base comes in
  below the floor, escalate. Never lower it.

## Verification

- Every step's named test is red before its code and green after it. The mutation checks
  in steps 3, 4 and 9 are each recorded in the hand-back as a red line and a green line.
- The full gates are green, and gitleaks is clean.
- On staging after deploy (conductor or owner): one account sends a message, and the
  other's bell shows "New message" linking to the thread. A second message adds nothing.
  The guardian's bell shows nothing for the child's chat. Email can only be verified
  after the mail credentials step.
