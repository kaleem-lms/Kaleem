---
name: msg-unsent-file-hold
phase: v1 (wave 5, msg stream)
modules: [messaging, content]
status: approved
created: 2026-12-22
closed: null
---

## Goal

When a message is unsent, its photo or PDF follows the same rule as its words: hidden at once
from everyone in the chat, held for 30 days for a safeguarding review, then deleted. Staff can
open it only while the chat has an open report, through the audited routes that exist.

Decided by the owner on 2026-12-22 (30 days, same clock, hidden from the chat, staff only on
an open report). This spec stays inside that decision, so the conductor approves it
(`dec-spec-approval`).

## User flow

1. **Author** unsends within 10 minutes, as now. The thread shows "Message unsent".
2. **Everyone in the chat** (the author, the other members, a reading parent) sees no file, no
   name and no size, and `GET .../attachment/` answers the usual 404. A signed address issued
   before the unsend expires within five minutes of being issued; no new one is issued.
3. **Staff**, while the chat has an open report, see the file as a link in the review, next to
   "Unsent by the author on ...". Opening it writes a `StaffRead` row. With no open report the
   review and the file are both 404. The report may be filed before or after the unsend.
4. **The nightly job** deletes the file with the words 30 days after the unsend. An open report
   on the chat keeps both; once no report is open, the next run clears whatever is past 30 days.

## Data model delta

`content.UserUpload.held_at` (`DateTimeField`, null): set when the file's owner took it back
and the consumer keeps it for a limited time. Migration `content/0006`, additive and nullable.
Messaging has no migration: `Message.unsent_at` is the clock and the `MessageAttachment` row
now stays until the file goes.

## API delta

No new, changed or removed endpoint, and no payload change. In a staff report's thread, an
unsent message's `attachment` can be non-null, a shape the schema already allows.

Service changes:

| Function | Change |
| --- | --- |
| `messaging.unsend_message` | keeps the attachment row and calls `content.hold_upload`; it no longer needs the file store |
| `messaging.staff_attachment_url` | also signs an unsent message's file; never an erased one |
| `messaging.attachment_url`, `message_info` | unchanged: an unsent file is not found, and not shown |
| `messaging.blank_unsent_messages` | also deletes the file, its rows and its object. Same task name and beat entry |
| `content.hold_upload(upload_id)` | new: sets `held_at` once. `NotFoundError` for an unknown id |

**The purge.** A message with a file is cleared in its own transaction: lock the chat row,
check again that no report is open, `content.delete_upload`, delete the attachment row, blank
the body. The lock makes a report filed at that moment either hold the file or come after the
deletion. With no store configured the message is left whole, logged by id, and retried the
next night (the rule `purge_expired_chats` uses). Messages without a file keep today's batched
update.

**Quota.** A held file does not count against its sender's 1 GiB. So that storage per account
stays bounded, held files have an allowance of their own, also 1 GiB
(`policy.HELD_ALLOWANCE_BYTES`); only what goes over it counts against the quota.

## Personal data (ADR-0023)

- **What:** the file, its name, type and size, and when it was unsent. It can show a child.
- **Why:** safeguarding: staff can review what was sent in a reported chat.
- **How long:** 30 days from the unsend, or until no report on the chat is open if that is
  later. The bucket's older object version then expires within 30 days, as for every deleted
  file (`dec-cur-retention`, owed by `cur-content-retention`).
- **Who:** staff only, only while the chat has an open report, each read logged (ADR-0069).
- **Erasure keeps today's rule.** Erasing the sender's account deletes their files, held ones
  included, and blanks their unsent words at once, without waiting for the 30 days. It is
  refused with `erasure_on_hold` while a report about them is open.
- **Export:** the sender's download lists the file's name, type and size, as it includes their
  unsent words. No address and no key, as for any file.
- **Whole-chat purge** (`purge_expired_chats`) deletes held files with the chat.
- **The report's snapshot** stays text only; no file is copied into a report.

## Frontend

No production change. The staff review already renders an attachment and the unsent marker on
one message, and the member thread already drops the file of an unsent message.

**Copy checked, English and Arabic:** the unsend dialog says the message "is replaced by
'Message unsent' for everyone in this chat. This can't be undone." It says nothing about
deleting a file, so it stays. No other string in `messaging.json` or `staffMessaging.json`
mentions it.

## Documents

- `docs/architecture/messaging.md` and `content.md`.
- Four legal drafts (the owner approved committing them): the privacy notice, the retention
  schedule, the ROPA (row 11) and the DPIA (storage limits, risks 21 and 25). They describe
  the hold; they stay drafts pending counsel.

## Module boundaries

`messaging` decides who may see a file and for how long; `content` stores, signs and counts.
Messaging calls `content.services` only (ADR-0074). No new edge, event, task or ADR.

## Expand/contract

The column is nullable, so the previous colour runs unchanged against it. During the deploy
window the previous colour applies its own unsend rule; both leave a consistent state, because
the purge selects on what rows exist.

## Out of scope

- Copying a file into a report, or holding files past the closing of a report.
- Attachments in groups (none can be sent yet). The rule applies as is if they arrive.
- Revoking a signed address before its five minutes end.
- Object versions and orphan sweeps (`cur-content-retention`).

## Test plan

Backend, each mutation-checked:

- Unsend keeps the row and the object and sets `held_at`; the author, the other member and a
  reading parent see no file and get 404 (the access matrix gains an unsent column).
- Staff open an unsent file on an open report, filed before or after the unsend, with one
  `StaffRead`; 404 with no row once the report is closed; 404 for an erased message.
- Purge: 30-day boundary; file-only and file-with-caption messages; held by an open report and
  cleared after it closes; a second run does nothing; no store; an upload already gone.
- Quota: held files are free up to the allowance and count beyond it; per owner.
- Erasure, export and whole-chat purge with a held file.

Dashboard unit: a staff message that is unsent and has a file shows both the link and the
marker.

End to end, one new flow in `e2e/msg-moderation.spec.ts` (budget 20 s, existing accounts): the
guardian sends a PDF and unsends it; the teacher sees no file after a reload and its address
answers 404; the teacher reports the chat; staff see the file as unsent and download the same
bytes; after staff close the report the address answers 404.

**Not covered by e2e:** the 30-day deletion (clock-driven, backend tests), the audit row, S3
(CI stores on disk; staging has no bucket yet, so the staging check of a real file is owed at
the credentials step), and any browser but Chromium.

## Open questions

None.
