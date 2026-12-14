---
name: msg-attachments
phase: v1 (msg stream)
modules: [messaging, content]
status: approved
created: 2026-11-22
closed: null
---

## Goal

People in a direct chat can send a photo or a PDF (a worksheet, a page of mushaf with the
teacher's marks, a homework scan) and the other side sees it in the thread. Files go through
`content.services.upload_user_file`, the only way into the `uploads` store, so they get the
`cur-upload-safety` checks: type from the bytes, size caps, quota, images re-encoded without
metadata. They are read through a 300-second signed URL handed out only after messaging's own
access check (ADR-0062 decision 3).

Decisions applied: `dec-msg-attachments` (images and PDF; the owner-approved limits are
`content.policy`'s `message_attachment` row: image 10 MB and 30 MP, re-encoded; PDF 20 MB;
1 GiB per owner; 60 uploads per hour), `dec-safeguarding-under-18` option 1 ("images from
teachers only" for under-18s), `dec-msg-visibility` option 1, `dec-msg-retention`,
`lb-dec-erasure-semantics`, `dec-spec-approval` (owner: children's data, new product
behaviour). The rules marked **(Q1)** to **(Q5)** are the owner's answers to the question of that
number at the end (all approved as proposed on 2026-11-22).

## User flow

1. **Who may attach (Q1).** Anyone who may post in a direct chat (`access: post`) may attach
   one file per message, with an optional caption. In a `student_teacher` chat whose student is
   under 18, the **student may attach a PDF and never an image**; the teacher may attach
   either. Adults (an 18+ student, a parent, a teacher in a `parent_teacher` chat) may attach
   either. A chat that is read-only, a reading parent, and any chat kind other than the two
   direct kinds cannot attach.
2. **Attaching.** The composer has an **Attach** button. It opens the dashboard's
   `FileUpload` control, which shows progress and offers Cancel and Retry. The picker offers
   only what this person may send (`image/jpeg, image/png, image/webp, .pdf`, or `.pdf` alone).
   A finished upload becomes a message at once and the panel closes.
3. **Seeing it.** An image shows inline in the thread, at most the bubble's width, with
   `alt` "Image: {file name}". A PDF shows as a link with an icon, its name and size; opening
   it downloads the file. Both reach the file through the API, which checks access and then
   redirects to a fresh signed URL, so a thread left open for an hour still loads its images.
4. **Who may open (Q2).** Whoever may read the chat: both members, for good (also after the
   link ends and the chat turns read-only), and the linked parent of an under-18 student.
   Nobody else, staff included. A caller who may not read the chat gets the same 404 as for an
   unknown id.
5. **Refusals.** Nothing is posted and the reason is shown on the file's row, chosen by
   `error_code`:
   - `upload_type_not_allowed`: "This type of file can't be sent here." (also an image from
     an under-18 student that got past the picker);
   - `upload_too_large`: "Too large. Images up to 10 MB, PDFs up to 20 MB.";
   - `upload_unreadable`, `upload_quota_exceeded`: `content`'s cases, in messaging's words;
   - 429 `throttled`, 403 `permission_denied` (the chat turned read-only), 404 `not_found`;
   - 503 `storage_not_configured`: "Attachments aren't available yet." This is staging today:
     AWS credentials are deferred, so attaching answers 503 there until the setup step.
6. **Erased, removed, retained (Q3).** An attachment lives and dies with its message.
   Erasing the author removes it (the message is blanked as today). `msg-retention`'s purge
   (assignment end plus 12 months) removes it with the message. Nobody can delete an
   attachment in this unit; it counts against the sender's 1 GiB until one of those happens.

## Data model delta

`messaging` migration `0004_message_attachment`, after `0002_group_chats` and
`0003_moderation` (renumbered at freshness if another messaging migration lands first; it was
`0002` when this spec was written). Additive: one new table, no column on an existing one.

```
Message 1 ──── 0..1 MessageAttachment
                     upload_id   (content's UserUpload id: an integer, not a foreign key)
                     name, content_type, size   (copied from UploadInfo at send time)
```

- `message`: `OneToOneField(Message, CASCADE, related_name="attachment")`. One attachment is
  a fixed property of one message, not something that happens over time, so a one-to-one is
  the honest shape (the don't-do rule 7 is about subscriptions and memberships).
- `upload_id`: `PositiveBigIntegerField(unique=True)`. Not a foreign key: messaging never
  touches content's tables (ADR-0062 decision 3, import-linter), and content's erase hook
  deletes uploads without needing to know who points at them.
- `name`, `content_type`, `size`: copied so a page of history costs no call into content.
  Uploads never change after they are stored.

`Message.body` may now be empty when the message has an attachment. The database check
(at most 4,000 characters) is unchanged.

## API delta

All under `/api/v1/messaging/`.

| Method and path | Result |
| --- | --- |
| `POST chats/<id>/attachments/` multipart `{file, body?}` | 201, the message (below). 400 `validation_error` (no file, caption over 4,000), 400 `upload_*`, 403, 404, 429, 503 |
| `GET chats/<id>/messages/<message_id>/attachment/` | 302 to the signed URL, `Cache-Control: no-store`. 404 when the caller may not read the chat, the message is not in it, has no attachment or was erased. 503 when storage is not configured |

- **Check order on POST:** the throttles (`chat-send` and content's `UploadThrottle`, scope
  `upload`), then the read check (404), the post and attach check (403), the caption, then
  `upload_user_file` (which checks storage first, then type, size and quota). The upload, the
  message and the attachment row are written in one transaction; nothing is written on a
  refusal.
- **Messages payload** (history, polling and the POST answer) gains
  `attachment: null | {name, content_type, size}`. The URL is never in the payload: it would
  expire inside the history cache.
- **Chats payload** gains `attachment_types: string[]`: `["image", "pdf"]`, `["pdf"]` or `[]`,
  what the caller may attach in that chat now. The dashboard uses it for the button and the
  picker; the server enforces it on its own.
- The existing JSON `POST chats/<id>/messages/` is unchanged and still refuses an empty body.

## Frontend

`dashboard/src/features/messaging` (lazy messaging chunk and catalogue; nothing new in the
entry chunk). Same routes as today (`/messages`, `/messages/$chatId`), every role that chats.

- **Composer:** an Attach button (icon and visible text, 44 px target) when
  `attachment_types` is not empty. It toggles a panel holding `FileUpload` with `accept` and
  `maxBytes` (20 MB) from `attachment_types`, uploading through `src/lib/api.ts` with progress
  and `AbortSignal`. `describeError` maps the codes above to the messaging catalogue.
- **MessageItem:** an image or a PDF row under the caption. URLs are built from the
  configured API base (`api.getUri`), never hardcoded. Names render with `dir="auto"` and
  truncate. Arabic entries for every new string; RTL and 320 px without sideways scroll.
- **States:** uploading (progress), refused or failed (reason, Retry where it can help),
  done (the message appears and the panel closes), and an image that fails to load shows the
  PDF-style row instead of a broken image.

## Module boundaries

- **New edge: `messaging -> content.services`.** An ADR, numbered by the conductor, records it
  and its contract: messaging's sibling contract drops `kaleem.content`, and a new mirror
  forbids `kaleem.content.models` with `allow_indirect_imports`. Content's own contract is
  unchanged (it never imports messaging). No cycle: nothing content imports reaches messaging.
- **Content change:** one new `UploadKind`, `message_document`, with the policy row
  `{pdf}`. Messaging uploads an under-18 student's file under it, so the refusal of an image
  is content's own sniffed check, not a second check in messaging.
- **Access** is messaging's: `content.download_url` is called only after `get_access`.
- **Personal data (ADR-0023).** *What:* the file (a photo can show a child), its name, type,
  size, who sent it and when. *Why:* lesson communication. *How long:* with its message:
  until the author's erasure or `msg-retention`'s purge (`dec-msg-retention`). *Who sees it:*
  whoever reads the chat (flow 4); nobody else through the API. Images are stored without
  their metadata (`cur-upload-safety`). Export: each of the person's messages gains its
  attachment's name, type and size; `content.uploads` already exports the upload rows. Erase:
  messaging deletes the person's attachment rows (default order), then `content.uploads`
  (order 900) deletes the rows and objects.
- **Expand/contract:** a new table, two new endpoints and two new payload fields. The previous
  dashboard bundle ignores the fields; during a deploy window it shows an attachment-only
  message as an empty bubble. Nothing is renamed or dropped.
- **Infra and env:** no new variable. The upload store uses the existing
  `DJANGO_UPLOADS_BUCKET`, `DJANGO_UPLOADS_REGION`, `DJANGO_UPLOADS_ACCESS_KEY_ID` and
  `DJANGO_UPLOADS_SECRET_ACCESS_KEY` (`hg-vps-env` is the deferred setup step). The `infra`
  repo is not changed.

## Out of scope

- Deleting or unsending an attachment, reports and staff reads (`msg-moderation`; it reaches
  an attachment through its message id).
- The retention purge itself (`msg-retention`), push and notifications, several files in one
  message, previews or thumbnails, PDF rendering inside the page, video and audio.
- Attachments in any chat kind beyond the two direct kinds.
- The CSP `img-src` entry for the object store's own origin (setup checklist, row 11). The API
  origin entry is NOT out of scope: see "As built".

## Test plan

- **Policy and services:** the attach matrix (each member by chat kind, adult and under-18
  student, read-only chat, reading parent, outsider); `attachment_types` per caller; an
  under-18 student's image refused with `upload_type_not_allowed` and nothing written; a PDF
  from the same student accepted; a refusal or a failed insert leaves no message and no row.
- **API:** multipart send 201 with the payload; each refusal code; 404 identical for unknown
  and unreadable chats on both endpoints; the redirect for every reader in flow 4, its
  `no-store`, and 404 for an erased message; 503 with storage not configured; both throttles
  (real rates under `override_settings`).
- **Personal data:** export carries the attachment; erase removes attachment rows and, with
  content's hook, the object.
- **Dashboard (vitest):** Attach shown only when allowed; picker `accept` per
  `attachment_types`; error code to copy; image and PDF rendering; failed image fallback.
- **e2e (`dashboard/e2e/messaging-attachments.spec.ts`)**, budget 20 s, real build and real
  Django on sibling subdomains: (1) the teacher sends a PNG to `e2e.booked`; the student sees
  it after a reload, with the image actually decoded (`naturalWidth > 0`), so the cookie,
  the redirect and the store are all proven; (2) a text file named `.png` is refused with its
  reason and nothing appears after a reload; (3) `e2e.booked` (under 18) is offered PDF only,
  sends one, and the teacher sees its link. Not covered: S3 itself (CI uses the filesystem
  store), Safari, a real phone (`hg-phone-pass`, deferred).

## Owner answers (2026-11-22)

The owner approved this spec (commit 6bb9a98) and Q1 to Q5 as recommended.

- **Q1 Who may attach.** Posting members of direct chats. An under-18 student sends PDFs only,
  never images; images come from teachers only (`dec-safeguarding-under-18` option 1).
- **Q2 Who may open.** Whoever may read the chat: both members (also after the teaching link
  ends) and the linked parent of an under-18 student. Staff: nobody until `msg-moderation`.
- **Q3 Retention.** An attachment lives and dies with its message. The sender cannot delete one
  in this unit.
- **Q4 Moderation hook.** None built here. `msg-moderation` reaches an attachment through its
  message id, and its unsend must also delete the attachment (`content.delete_upload`). Recorded
  as an `ISSUES.md` line naming `msg-moderation`.
- **Q5 Privacy notice.** The `msg-privacy-docs` addendum naming attachments is OWED, but legal
  work is deferred by the owner, so **this unit's merge does not wait for it.** It is recorded as
  an `ISSUES.md` line and on the programme's setup-and-deployment checklist.

Other settled inputs: `cur-upload-safety` is on `main` (#313), so this unit builds on
`content.services.upload_user_file` directly; AWS credentials are deferred (staging answers 503
`storage_not_configured`); `hg-phone-pass` is deferred and nothing here depends on it; the
`messaging -> content.services` edge is recorded in ADR-0074; a messaging migration may be
renumbered at freshness if `msg-group-chats` or `msg-moderation` lands first.

## As built (2026-12-06)

The unit landed after `msg-notifications`, `msg-group-chats` release 1 and `msg-moderation`, so
the build merged that branch first and the owner's later instructions widened three rules. What
differs from the text above:

- **Migration `0004_message_attachment`**, depending on `0003_moderation`. One new table.
- **Groups (`msg-group-chats`).** A chat can have no `counterpart`, so nothing here reads it for
  a group. Attaching stays direct-chat only (a group's `attachment_types` is empty and an attach
  is a 403), but opening follows the chat's own read policy: a current member, the parent of a
  minor member, a suspended member (who reads but cannot post or attach). A removed member reads
  nothing. The access matrix covers every group fixture.
- **Moderation (Q4, changed).** `unsend_message` now deletes the attachment row and, through
  `content.delete_upload`, the stored upload, in the unsend's own transaction (the object goes
  after commit). Consequence, stated plainly: the unsend takes the file from staff too, while
  the unsent text stays for them for 30 days; a report filed against a file that is then unsent
  has its text snapshot only.
- **Staff access (Q2, changed).** Staff open a file in a chat that has an open report, through
  `GET staff/reports/<id>/messages/<mid>/attachment/`: the same 302, with a
  `messaging.staff_reported_attachment_viewed` audit row naming every member, written in the
  request before the redirect. The review lists a file as a link, never an inline image, so each
  open is a deliberate, logged read.
- **Suspension.** A suspended member reads and opens files but cannot attach (`access` is read).
- **Notices.** A file sends the same "New message" notice as text, inside the same transaction.
- **Messages payload** also carries `unsent` (moderation); an unsent message shows no file.
- **e2e:** four flows, not three (`dashboard/e2e/msg-attachments.spec.ts`): the fourth reads the
  thread with a photo and a PDF in Arabic at 320px in both themes under axe. It sorts after
  `messaging.spec.ts` on purpose, and the five `Send` button queries in `messaging.spec.ts` and
  `msg-moderation.spec.ts` became exact: an own message younger than ten minutes carries an
  "Unsend" button whose name also contains "send", so the substring match found four buttons.
- **CSP.** The shipped nginx sets `img-src 'self' data:` and CI serves the e2e build through
  it with the policy ENFORCED, so a photo whose address is on the API's origin (a sibling
  subdomain) is blocked unless that origin is in `img-src`. The unit therefore carries the
  one-word change in `docker/40-kaleem-runtime-config.sh` and its `test-runtime-config.sh`
  line, identical to `cur-profile-photo`'s commit `c98c7ce`, so either lands first and the other
  merges cleanly. Reverting it turns flow 1 red under nginx with the policy enforced (checked:
  `img-src 'self' data:` only, the image blocked, flow 1 failed). Production still ships the
  policy report-only until the owner flips it; the object store's own origin (the 302 lands there
  once credentials exist) is added at the credentials step, setup checklist row 11.
- **A photo that fails to load** becomes the file row, named "name, image, size" (not "PDF").

Mutation checks are recorded in the plan.
