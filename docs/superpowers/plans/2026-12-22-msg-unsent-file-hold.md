---
spec: docs/superpowers/specs/2026-12-22-msg-unsent-file-hold-design.md
status: approved
---

Worktrees `backend-`, `dashboard-` and `meta-msg-unsent-file-hold` on
`feat/msg-unsent-file-hold` (runbook section 1). No dependency, env var, beat entry or ADR.
Never edit a coverage floor. The repositories are public: comments and commits describe the
new behaviour only. The meta branch already contains `feat/msg-privacy-docs`.

Paths below are under `backend/kaleem/` unless a repo is named. Failing test first in each
step, then the code.

## Steps

1. [ ] **content: hold a file.** Tests in `content/tests/test_services.py`:
   - `test_holding_an_upload_records_when_and_keeps_the_object`
   - `test_holding_twice_keeps_the_first_time`
   - `test_holding_an_unknown_upload_is_not_found`
   - `test_a_held_file_does_not_count_against_the_quota`
   - `test_held_files_over_the_allowance_count_against_the_quota` (patch both constants small)
   - `test_another_owners_held_files_do_not_count`

   Code: `UserUpload.held_at` (null), `makemigrations content -n userupload_held_at` (0006),
   `policy.HELD_ALLOWANCE_BYTES = QUOTA_BYTES` (and its line in `test_policy.py`),
   `services.hold_upload`. `_stored_bytes` becomes one aggregate with two filtered sums:
   `live + max(0, held - HELD_ALLOWANCE_BYTES)`. `UploadInfo` and the export do not change.

2. [ ] **messaging: unsend holds the file.** In `messaging/tests/test_attachments_in_moderation.py`
   rewrite the unsend tests to the new rule:
   - `test_unsend_holds_the_file_and_shows_it_to_no_one_in_the_chat`: attachment row, upload
     and object remain, `held_at` set, `info.attachment is None`; history and polling carry no
     file for the author, the other member and a reading parent (an under-18 student's chat),
     and `attachment_url` is `NotFoundError` for each
   - `test_unsend_works_without_a_file_store`
   - `test_an_unsend_rolls_back_whole_if_the_file_cannot_be_held` (patch `hold_upload`)
   - `test_unsend_tolerates_an_upload_content_already_removed`: unsent, and staff get a 404

   In `test_access_matrix.py`, add `test_nobody_in_a_chat_can_open_an_unsent_file`,
   parametrized over the whole `MATRIX`: 404 for every caller.

   Code: `_delete_attachment_of` becomes `_hold_attachment_of` (`hold_upload`, suppressing
   `NotFoundError`; the attachment row stays).

3. [ ] **messaging: staff open it on an open report.** Same test file:
   - `test_staff_open_an_unsent_file_while_a_report_is_open`, parametrized: report filed before
     the unsend, and after it (a whole-chat report). Thread row has `unsent: true` and the
     file's details; the route is 302 with one `StaffRead`
   - `test_an_unsent_file_closes_to_staff_with_the_last_open_report` (404, no `StaffRead`)
   - `test_an_erased_messages_file_is_gone_for_staff`

   Code: `_signed_url_of(chat_id, message_id, *, for_staff=False)`; only `staff_attachment_url`
   passes `True`, which drops the `unsent_at` filter and keeps the `erased_at` one.

4. [ ] **messaging: the purge.** Tests in `messaging/tests/test_retention.py`, with
   `django_capture_on_commit_callbacks(execute=True)` and `stored_objects`:
   - `test_an_unsent_file_goes_with_its_words_after_thirty_days` (with and without a caption):
     upload row, attachment row and object gone, body blank, message row kept
   - `test_the_thirty_day_boundary_is_inclusive_for_a_file`
   - `test_an_open_report_holds_the_file_and_closing_it_releases_it`
   - `test_a_report_filed_as_the_purge_runs_holds_the_file` (patch so the report appears after
     the ids are chosen: proves the check inside the transaction)
   - `test_a_file_that_was_not_unsent_is_never_purged`
   - `test_purging_unsent_files_twice_is_harmless`
   - `test_without_a_store_the_message_stays_whole_and_the_next_one_is_cleared` (log has the id,
     no text or file name)
   - `test_an_upload_that_is_already_gone_does_not_stop_the_purge`

   Code, in `blank_unsent_messages`: the due filter becomes "body not empty, or has an
   attachment". Rows with no attachment keep the batched update. Rows with one are walked by
   ascending id (`pk__gt=after`, so a kept row cannot loop) through
   `_clear_unsent_file(message_id, chat_id) -> "cleared" | "kept" | "unstored"`, shaped like
   `_purge_chat`: `select_for_update` on the chat, re-check open reports, `delete_upload`
   suppressing `NotFoundError`, delete the attachment row, blank the body.

5. [ ] **messaging: personal data and whole-chat purge.** Existing code should pass; these pin
   it. `test_personal_data.py`: `test_export_lists_an_unsent_file_like_its_words`,
   `test_erase_removes_a_held_file_and_its_object`,
   `test_erase_is_on_hold_while_a_report_about_the_sender_is_open_and_keeps_the_file`.
   `test_chat_retention.py`: `test_a_purged_chat_takes_its_held_files`.
   Update the docstrings that describe the unsend: `messaging/services.py` (module,
   `message_info`, `unsend_message`, `staff_attachment_url`, `blank_unsent_messages`),
   `messaging/tasks.py`, `messaging/models.py`, `test_attachments_in_moderation.py`.

6. [ ] **Backend gate:** `_tools/backend-gate.sh` in full. Commit
   `feat(messaging): hold an unsent file for staff review for 30 days`.

7. [ ] **Dashboard.** `src/features/admin/messaging/components/ReportReview.test.tsx`:
   `it("links the file of an unsent message beside its unsent marker")`. In
   `e2e/msg-moderation.spec.ts` add the spec's flow after the text unsend and before the
   Arabic flow: a PDF from `e2e/files/worksheet.pdf` (a PDF is stored byte for byte, a photo is
   re-encoded), the attachment address read from the guardian's link before the unsend, bytes
   compared through `page.request`, and the report dismissed so nothing stays open. Update the
   file's header (ordering, and what is not covered). Check once more that no English or Arabic
   string says a file is deleted on unsend. Run `_tools/dashboard-gate.sh` in full, and the spec
   in an e2e slot if one is free (CI is the authority). Commit
   `test(messaging): cover the held file of an unsent message`.

8. [ ] **Meta docs.** `docs/architecture/messaging.md` (moderation retention, "Unsend, erasure,
   retention", who sees it, how long, tests) and `content.md` (`held_at`, `hold_upload`, quota).
   In `docs/decisions/2026-12-16-*`:
   - privacy notice: staff see unsent "words and files" not yet removed; under **Messages**, an
     unsent file is hidden at once and removed on the same clock as the words, and staff can
     open it only if the chat is reported. Keep the older-versions sentence and its note, now
     about a deleted file.
   - retention schedule: "Files in messages" drops the unsend as an immediate end; "Unsent
     message text" becomes "Unsent messages: text and file", 30 days or later while a report is
     open. Rename the row where the ROPA cites it.
   - ROPA row 11: that row name; staff access covers an unsent file.
   - DPIA: storage limits; risk 21 (unsending hides the file at once and deletes it after the
     hold; erasure and the chat purge delete it); risk 25 (text and file cleared together after
     30 days, or once no report is open).

   Grep the drafts for "unsen" and "at once" afterwards. Gitleaks range scan. Commit
   `docs: describe how an unsent file is held`. The D3 row for `CLAUDE.md` goes to the conductor
   in the hand-back.

## Mutation checks

Revert each, see red, restore: the member `unsent_at` filter in `_signed_url_of`; `for_staff`
on the staff call; the in-transaction report check; the `pk__gt` walk (use a no-store row, and
run it under a shell `timeout`); the attachment half of the due filter; the held sum in the quota; the
allowance overflow; and `&& !message.unsent` added to the review's file link.

## Migrations

`content/0006_userupload_held_at`: one nullable column, no data step. Content's leaf on
`origin/main` is 0005 and no branch adds one today; the later lander renumbers.

## Risks

- **`messaging/services.py` is shared.** `plat-staff-read-coverage` is in flight around staff
  reads. Merge `origin/main` (never rebase) and re-run the gate before hand-back.
- **Rollback.** The previous release does not delete held files, so after a rollback they wait
  until this release returns or the chat is purged. They stay hidden from the chat.
- **A failed object delete** is logged by `content` and leaves an unreachable object for
  `cur-content-retention`, as for every delete.
- **Order of landing.** After `msg-privacy-docs` (`merge_after`), whose drafts step 8 edits.

## Verification

Each step by its named tests; the whole by both full gates, the mutation checks and CI's e2e
run. On staging after deploy: unsend a text message and review it as staff through a report,
then close the report. A real file waits for the bucket (credentials step).
