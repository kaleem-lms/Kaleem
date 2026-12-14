---
name: msg-retention
phase: v1 (wave 5, msg stream)
modules: [messaging, scheduling]
status: approved
created: 2026-12-14
closed: null
---

## Goal

`dec-msg-retention` (resolved: **assignment plus 12 months**) says a chat is kept until 12
months after the teaching link behind it ended. Nothing deletes a chat today. Four specs
deferred the purge to this unit: msg-core-backend (no end-date field, "the end date is
scheduling's"), msg-group-chats (a group's clock starts when it has no actively taught
member), msg-moderation (`retention_hold_chat_ids` holds a reported chat) and msg-attachments
(the purge must delete a message's file with it, `ISSUES.md`). This unit adds one nightly job
that deletes a whole chat once its clock has run out, honouring the hold and taking every
attached file with it.

Decisions this follows: `dec-msg-retention`, `dec-safeguarding-under-18` (option 1),
`dec-msg-moderation`, `lb-dec-erasure-semantics`, `dec-spec-approval`, `dec-floor-ownership`.
`needs_adr: none`: the messaging → scheduling and messaging → content edges already exist
(ADR-0074 and the msg-core-backend ADR), and import-linter contracts do not change.

## User flow

None that a person drives. Twelve months after the teaching link behind a chat ended, the
chat, its messages, its files and its read pointers are gone. Anyone who still had it open
gets the existing "This chat isn't available" state (an unknown chat is already a 404). A
link that starts again later opens a new, empty chat through the existing get-or-create.

## When a chat is due

A chat is **due** when `now - clock_start >= 365 days` and it is **not held**.

`clock_start` is the latest of these, so a chat is never purged within 12 months of its own
last activity, whatever scheduling says:

| Chat kind | Link end (from scheduling) |
| --- | --- |
| `student_teacher` | The (teacher, student) pair's link end. |
| `parent_teacher` | The latest link end over (teacher, child) for the parent's **current** children. |
| `group` | The latest seat end. A seat ends at the earlier of its `left_at` and its (teacher, student) link end. The teacher's own seat is ignored. |

plus `chat.last_message_at` and `chat.created_at` in every case.

- **Link end** of a pair: no end while any assignment between the two is `ACTIVE` (in any
  subject), which makes the chat not due. Otherwise the latest `ended_at` of their ended
  assignments. A pair with no assignment, or only ended rows with no `ended_at`, has no link
  end, and the chat's own activity is the clock.
- **A parent who was unlinked from a child** has no current children for that teacher, so the
  chat runs on its last activity. It already became read-only at the unlink, so nothing can
  be posted after that moment anyway.
- **Held** means `services.retention_hold_chat_ids()`: an open report, or a report resolved
  less than 12 months ago (msg-moderation, unchanged here).

## What the job does

`messaging.tasks.purge_expired_chats` → `services.purge_expired_chats(now=None) -> int`.

1. Candidates: chats whose `Greatest(created_at, last_message_at)` is at least 365 days old,
   not in the hold set, walked by ascending id in batches of `RETENTION_BATCH_SIZE` (a keyset
   on id, because a candidate that turns out not due still matches the filter).
2. Per batch, gather link ends in a fixed number of queries: one scheduling read for every
   pair in the batch, one membership query for the groups, one parents-to-children read per
   distinct parent.
3. Per due chat, in its own transaction:
   - lock the chat row and re-check the hold (a report filed since step 1 wins);
   - for each `MessageAttachment` in the chat, `content.services.delete_upload(upload_id)`
     (the row now, the stored object after commit). A missing upload (`NotFoundError`) is
     already gone and is skipped;
   - delete the `Chat`. The cascade takes its memberships, messages, attachment rows and any
     reports left from more than 12 months ago (`MessagingSuspension.report` is `SET_NULL`).
   - only the hold is re-checked under the lock. If a teaching link starts again between the
     scan and the delete, the old chat (already due at scan time) is still deleted and the next
     message opens a new one; accepted.
4. If content raises `StorageNotConfigured`, that chat's transaction rolls back and it is
   skipped and retried the next night: a message row is never deleted while its file stays
   stored. Each skip is logged with the chat id only.
5. Logs one summary line (purged and skipped counts) and returns the purged count.

Idempotent: a second run, or both blue-green colours' beats, finds nothing more to do. Each
chat commits on its own, so a run stopped by the task time limit keeps its progress.

## Data model delta

None. No migration. The end date stays scheduling's, as msg-core-backend decided.

## API delta

No HTTP change. One new **scheduling public read** (Python, `kaleem/scheduling/services.py`):

```python
def link_ends(pairs: Iterable[tuple[int, int]]) -> dict[tuple[int, int], dt.datetime | None]:
    """For (teacher_id, student_id) pairs, in one query. The caller authorizes.
    Key with None: an ACTIVE assignment links the pair. Key with a datetime: none is
    active; the latest ended_at. No key: no assignment with a recorded end."""
```

## Frontend

None. The dashboard already answers an unknown chat with "This chat isn't available". No
route, component or locale string changes.

## Personal data (ADR-0023)

- **What:** deleted, not added: message bodies, authors and times, attachments (photos can
  show a child), memberships and read pointers, a group's title, and old reports cascading
  with their chat.
- **Why:** `dec-msg-retention`, storage limitation for chats between teachers and families,
  children included.
- **How long:** this unit *is* the "how long": 12 months from the clock start above. A held
  chat waits for the hold to lapse. The job keeps nothing; its log lines carry chat ids and
  counts only.
- **Who sees it:** nobody after the purge. The task runs as the system, with no staff read.

## Expand/contract and deploy

No schema change. The task name ships in this release with **no beat entry**; the beat entry
(`messaging-purge-expired-chats`, nightly, at a slot the conductor allocates; 04:37 is free on
main today) lands one release later, as msg-moderation-beat and lb-gdpr-retention-jobs-beat
did. The new scheduling read is additive.

## Module boundaries

Owned by `messaging`. Calls `scheduling.services.link_ends` (new),
`identity.services.get_children` and `content.services.delete_upload` (both existing). No
model import across modules, no event, no contract change.

## Out of scope

Rolling deletion of old messages inside a live chat (the decision is per link, not per
message); `platform.StaffRead` audit rows (ADR-0069, 12 months, their own job); the
notification log (90 days, its own job); the privacy-notice wording (`msg-privacy-docs`);
any staff tool to run, preview or pause the purge; parent-link history in identity (an
unlinked parent's chat runs on its activity instead).

## Test plan

Backend only (`e2e: None`, see below).

- **Clock, `student_teacher`:** link ended 365 days ago exactly → purged; one second inside →
  kept; still active (another subject active, one ended) → kept; ended long ago but a message
  within 12 months → kept; no `ended_at` on the ended row → clock from activity.
- **Clock, `parent_teacher`:** two children, one still taught → kept; both ended, latest end
  decides; parent with no current child → clock from activity.
- **Clock, groups:** a current seat still taught → kept; every seat ended or left, the
  latest seat end decides; a seat left while still taught ends at `left_at`; the teacher's
  seat never counts.
- **Hold:** open report → kept; resolved 11 months ago → kept; resolved 12 months ago → purged;
  a report created between the candidate scan and the delete → kept (lock and re-check).
- **Attachments:** the upload row and stored object are gone after commit; a missing upload
  does not stop the purge; `StorageNotConfigured` keeps the chat, its messages and its file
  row; another chat's file is untouched.
- **Cascade:** messages, memberships, attachment rows and an old report go; a suspension that
  cited that report stays with `report=None`; other chats untouched.
- **Batches and idempotence:** more chats than `RETENTION_BATCH_SIZE` with not-due chats mixed
  in (no infinite loop); a second run purges 0; the task returns the service's count.
- **`scheduling.link_ends`:** active, ended (latest of several), null `ended_at`, unknown
  pair, a pair not asked for never returned, empty input, one query.
- **No e2e.** No user-facing flow can be driven: the behaviour needs a 12-month clock and has
  no UI of its own. The D3 row says so.

## Open questions

None blocking. For the owner at approval, the three readings this spec makes of
`dec-msg-retention`: the clock never starts before the chat's last activity; an unlinked
parent's chat runs on its activity; a chat with a lapsed hold is purged on the next night
after the hold lapses (no extra grace period).
