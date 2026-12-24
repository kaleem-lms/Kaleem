# messaging — architecture

Direct chats between a teacher and a student, or a teacher and a parent, and a teacher's
**groups**: one teacher and 1 to 20 of the students they actively teach (ADR-0072). A message
is text; in a direct chat it can also carry one photo or PDF (see "Attachments" below).
The dashboard polls (ADR-0050). Since `msg-realtime` it is also told when a chat has something
new, over a socket held by a separate process, `inbox`; Django itself holds no socket. See
"Real time" below.

**Describes backend `feat/msg-core-backend`** (unit `msg-core-backend`, written 2026-10-18).
A change to the module updates the section it touches in the same PR. **Group chats** were
added by `msg-group-chats` (2026-11-22) in two releases: migration `0002_group_chats` and the
read path, then the create and manage endpoints. Spec: `2026-11-22-msg-group-chats-design.md`.
The moderation added by `msg-moderation` (2026-11-22) and the attachments added by
`msg-attachments` (2026-11-22) each have their own section below.

Spec: `2026-10-18-msg-core-backend-design.md` · ADRs: 0023 (personal data), 0048 (export and
erase hooks), 0050 (chat transport), 0055 (the messaging to scheduling edge), 0072 (group
chats without a class entity), 0074 (the messaging to content edge). Product
decisions applied: `dec-msg-visibility`, `dec-safeguarding-under-18` (option 1 each),
`dec-msg-retention`, `lb-dec-erasure-semantics`.

## The four fixed fields

### Owns

Three tables in `kaleem/messaging/models.py`, migrations `0001_initial` and `0002_group_chats`,
two more from `msg-moderation` (migration `0003_moderation`, see "Moderation" below) and one
from `msg-attachments` (`0004_message_attachment`, see "Attachments" below). No other module reads or
writes them. None is registered in the Django admin: staff reads go through the audited
report review.

- **Chat**: `kind` (`student_teacher`, `parent_teacher` or `group`), `teacher`, `counterpart`
  (the student or the parent; **null for a group**), `title` (a group's name; a database
  default of `""` so the previous blue-green colour can still insert direct chats),
  `created_at`, `last_message_at`. Unique on `(kind, teacher, counterpart)`: the pair is the
  identity, so opening is get-or-create (Postgres treats NULLs as distinct, so a teacher may own
  many groups). A check constraint `chat_counterpart_iff_direct` says a group has no counterpart
  and every other kind has one. Never deleted when an assignment ends; it becomes read-only,
  which is a rule, not a column.
- **ChatMembership**: `chat`, `user`, `last_read_message_id` (an id, not a foreign key; `0` is
  "nothing read"; it only moves forward), `left_at`. Two rows are written with each direct
  chat; a group has the teacher's row and one per student. Unique on `(chat, user)`. A parent
  who reads a child's chat has no row and no pointer. `left_at` ends a group seat (a removed
  student): the row stays so membership over time is visible, and re-adding clears it (and
  starts `created_at` again). A seat that ended with the teaching also holds
  `reads_up_to_message_id` (ADR-0083).
- **Message**: `chat`, `author`, `body` (database check: at most 4,000 characters),
  `created_at`, `erased_at`. Never edited. Index `(chat, -id)` serves both history and polling.

### Public API

`kaleem.messaging.services`. It returns frozen DTOs (`Contact`, `ChatSummary`, `MessageInfo`,
`Person`), never models, except `open_direct_chat` and `readable_messages`, which the module's
own views use. Other modules do not call it. The moderation functions are in the
"Moderation" section.

| Function | Does |
| --- | --- |
| `list_contacts(user)` | who `user` may open a chat with, with the chat id or `None`, and `blocked="guardian_required"` for an under-18 student with no linked parent |
| `open_direct_chat(user, other_user_id, kind=None)` | get-or-create; `(chat, created)`. `kind` only when one person is a contact two ways |
| `list_chats(user, chat_id=None)` | the user's chats plus their under-18 children's (a group too, through the child's current seat), newest first, with `access`, `parent_visible`, `unread_count`, and for a group `title`, `members` and `can_manage`. A fixed number of queries however many groups and members |
| `get_access(user, chat_id)` | `Access.READ` or `Access.POST`; anything else is `NotFoundError` |
| `readable_messages(user, chat_id)` | an authorised queryset for cursor paging |
| `messages_after(user, chat_id, after_id)` | polling: newer messages, ascending, at most 100, plus `has_more` |
| `send_message(user, chat_id, body)` | needs `Access.POST`; tells the other member (see Notices) |
| `mark_read(user, chat_id, up_to_message_id)` | members only; forward only; another chat's id is ignored |
| `create_group(user, title, member_ids)` | a teacher makes a group of 1 to 20 students they actively teach; `PermissionDeniedError` for a non-teacher, `ValidationError` (with `field`) otherwise |
| `add_member(user, chat_id, user_id)` | the group's teacher seats a student: `True` made or restored, `False` already in; same rules as create |
| `remove_member(user, chat_id, user_id)` | the group's teacher ends a student's seat (`left_at`); not their own; `NotFoundError` when not a current member |

Every one of them answers a chat the caller may not read exactly like an unknown id
(`NotFoundError`), so existence cannot be probed. Age-dependent functions take an optional
`today` so the 18th-birthday boundary is testable.

### Depends on

- `identity.services`: `get_users`, `get_children`, `get_parent_user_ids` and the batch
  `get_parents_of_students` (added by this unit), for birthdates and parent links.
- `scheduling.services`: `active_assignments(user, role=...)`, for who is actively linked to
  whom. The edge is ADR-0055. The import-linter contract names the one transitive edge it
  tolerates (`scheduling.services -> billing.services`) and a mirror forbids
  `scheduling.models`.
- `content.services` (ADR-0074): `upload_user_file`, `download_url`, `delete_upload`,
  `UploadThrottle`, and the types `UploadKind` and `UploadInfo`. Nothing else of `content`; a
  mirror contract forbids its models.
- `platform`: `exceptions`, `pagination` (`NewestFirstCursorPagination`, new, for history),
  `personal_data`.
- `notifications.services`: `register_kind` and `notify`, for the notice below. The edge is
  ADR-0059; a mirror contract forbids `notifications.models`.

### Depended on by

Nothing yet by import. `notifications` holds messaging's notices as rows, not as a dependency.

## Notices (`msg-notifications`)

`kaleem/messaging/notices.py` registers one kind, `messaging.new_message` (in-app and email,
not mandatory, no params), from `MessagingConfig.ready()`. `send_message` calls
`notify_new_message(chat, message)` inside its own `transaction.atomic()`, so a rolled-back
send notifies nobody and the email goes out only on commit.

- **Who is told:** the other member of a direct chat, or every other current member of a group,
  and only them. Never the author, never a parent who can read their child's chat, never staff. A parent is told about their own
  `parent_teacher` chats like any member. An under-18 student is told like anyone else.
- **How often:** one notice per chat per run of unread messages. The dedupe key is
  `chat:<id>:after:<the recipient's last_read_message_id>`: it stays fixed until the recipient
  reads, so every later message in the run is skipped by `notify()`, and the next message after a
  read opens a new run. No digest, no delay, no quiet hours.
- **What it says:** the title "New message", a link to `/messages/<chat_id>`, and the generic
  email body. Nothing from the chat: no text, no author name, no chat kind, no params.
- **Not done:** opening a chat directly does not mark its bell notice read (`ISSUES.md`).

## The access rule

`kaleem/messaging/policy.py` is pure functions over facts that `services` has already looked
up in batches, so each branch is one table row in `tests/test_policy.py`.

- A **member** reads their chat for good and posts while the link holds. The link is an
  ACTIVE teaching assignment between the pair (`student_teacher`), or between the teacher and
  any of the parent's children (`parent_teacher`). Once it ends the chat is read-only for both
  members, history intact.
- A student **under 18 with no linked parent** cannot chat: the chat is read-only for both
  until a parent links, opening is refused, and contacts show `guardian_required`.
- A **linked parent of a student under 18** reads that student's chat and never posts. From
  the student's 18th birthday the parent reads nothing, history included. A parent's
  read access follows age, not only the link.
- **Under 18** is evaluated per request from `User.birthdate`. No birthdate counts as under
  18. The 18th birthday itself is an adult; a 29 February birthday turns 18 on 1 March in a
  year with no 29 February.
- While staff have **suspended** either member from messaging, the chat is read-only for both
  members, history intact. A reading parent is unaffected: they never post.
- Anyone else reads nothing. Staff included: the only way in is the report review below, which
  `get_access` does not grant.

**Groups** (`group_access`, ADR-0072) carry the same ideas over, answering the owner's
Q0 to Q3 (2026-11-22):

- A **current member** reads for good. The **teacher** posts while at least one current member
  is actively taught; a **student** posts while their own link to the teacher holds.
- A student **under 18 with no linked parent** reads only.
- **Under-18 and adult students are never in one group (Q3).** Adding refuses it. A member who
  turns 18 while others are still under 18 keeps the seat and reads, but does not post while
  the group has any current under-18 student.
- A **linked parent of a current under-18 member reads the WHOLE group (Q2)**, other families'
  children included, and never posts; the thread tells every member when one can. From the
  child's 18th birthday that parent reads nothing. A parent of an adult or of a removed member
  reads nothing.
- A **removed member** (`left_at` set) loses the group entirely, history included; their past
  messages stay in the thread under their name. `remove_member` also clears any
  `reads_up_to_message_id` the seat carries, such as one restored by the previous release.
- A seat that **ended because the teaching did** (ADR-0083) is not a removal. The former member,
  and a linked parent while they are under 18, read up to the last message sent by then, on
  every path (history, polling, attachment, report), and never post. The list marks the chat
  `former`, shows the people who were in it then and the time of the last message they can read,
  and gives no unread count. `end_group_seats` does it from the teaching port; `add_member`
  restores the whole group. A parent with another child still in the group reads it whole.

## API surface

Mounted at `/api/v1/messaging/`. Session auth and CSRF as everywhere; an anonymous caller gets
the project-wide 403.

| Method and path | Result |
| --- | --- |
| `GET chats/` | `{id, kind, access: post\|read, counterpart:{id,name}\|null, student:{id,name}\|null, parent_visible, unread_count\|null, last_message_at, title, members:[{id,name}]\|null, can_manage}`, page-number paginated. For a group `counterpart` and `student` are null, `members` lists current seats and `can_manage` is true for its teacher only; for a direct chat `title` is `""` and `members` null |
| `GET chats/contacts/` | `[{user_id, name, kind, chat_id\|null, blocked: null\|"guardian_required", age_group: null\|"minor"\|"adult"}]`; `age_group` is set on a teacher's student contacts |
| `POST chats/` `{user_id, kind?}` | 201 new or 200 existing; 403 not a contact or blocked; 400 ambiguous without `kind` |
| `GET chats/<id>/messages/` | cursor page, newest first; with `?after=<id>`, ascending with `has_more` (at most 100) |
| `POST chats/<id>/messages/` `{body}` | 201; 403 read-only or a parent; 400 empty or over 4,000 characters after trimming; 429 |
| `POST chats/<id>/read/` `{up_to_message_id}` | 204; 403 for a reading parent |
| `POST realtime/` | 200 `{url, token}` for the caller's own socket, or both null while real time is not configured; `Cache-Control: no-store` (see "Real time") |
| `POST groups/` `{title, member_ids}` | 201 with the chat summary; 403 not a teacher; 400 `validation_error` on `title` (empty, over 80) or `member_ids` (not a list, none, over 20, a student not actively taught or waiting for a guardian, under-18 and adult mixed) |
| `POST groups/<id>/members/` `{user_id}` | 201 seat made or restored, 200 already in; 403 a member who is not the group's teacher; 404 unknown, unreadable or not a group; 400 on `user_id` |
| `DELETE groups/<id>/members/<user_id>/` | 204; 400 for the teacher's own seat; 404 not a current member, or as above; 403 as above |

404 is both "unknown chat" and "a chat you may not read", with bodies that differ only in the
id; a bad `after`, body or message id on such a chat is still 404, never 400. Sending is
throttled by scope `chat-send`: 30 per minute per user in `base.py`; `local.py` (e2e) and
`test.py` raise it.

## Personal data (ADR-0023)

- **What:** message bodies, who wrote them and when, chat membership (a group's title, who is
  or was in it and when they left), read positions.
- **Why:** lesson-related communication between a teacher and a family.
- **How long:** until `purge_expired_chats` deletes the chat 12 months after the teaching link
  behind it ended (`dec-msg-retention`; see "Retention of whole chats" below). No field stores
  the end date: it is scheduling's, read through `scheduling.link_ends`.
- **Who sees it:** the members; a linked parent of an under-18 student (of an under-18 member
  of a group, the whole group), read-only; nobody else through this API. Staff only through
  `msg-moderation`'s audited reads, which work on a group unchanged (it is one more chat id).

Registered from `MessagingConfig.ready()` as `messaging.chats` (ADR-0048). Export returns the
person's own chats (id, kind, created, a group's `title` and the person's own `left_at`) and
the messages they wrote. Erase blanks the body of the person's messages and sets `erased_at`
(once; a second erase keeps the first time), resets their read pointers, ends their seat in
every group they are in (`left_at`, once), and leaves the thread for the other members.

## Frontend (`dashboard/src/features/messaging`, `msg-dashboard-ui`)

The dashboard consumes the API above and adds no endpoint. Messages are fetched by
**polling** (ADR-0050); the socket of "Real time" only makes it ask sooner.

- **Routes.** `/messages` is a layout (list column, plus the open thread beside it from `md`
  up); `/messages/$chatId` is a thread. The layout's loader brings in the lazily loaded
  `messaging` catalogue. A chat id the caller cannot read answers 404 like an unknown one, and
  the thread shows "This chat isn't available"; a non-numeric id shows the same without a
  request.
- **Polling.** The nav badge sums `unread_count` over `chats/?page_size=100` every 30 s. The
  open list refetches every 30 s. An open thread asks `messages/?after=<newest id held>` every
  10 s, and again at once while `has_more`. Results are folded into the history cache by id,
  so a message is never shown twice. React Query pauses every interval in a hidden tab.
- **Read state is the caller's own.** Unread counts, a "New messages" divider (decided once
  per opening, from the first fresh summary) and the read pointer moving to the newest message
  held, only for a member (`unread_count !== null`), only while the tab is visible, never twice
  for one id. A "Seen" mark for the other side needs a backend field and is not built
  (`ISSUES.md`).
- **Groups.** A group row shows its title and member count; each message from someone else
  names its author from `members` (a removed author reads "Former member"); a members
  disclosure in the header lists who is in. Only a teacher is offered **New group**: a name and
  up to 20 of their own students as a checkbox list in a `fieldset`, a student waiting for a
  parent disabled with the reason, and the other age group disabled once one student is ticked.
  The group's own teacher (`can_manage`) gets **Manage members**: add, and remove after a
  confirmation (a removed student loses the whole group). Field errors from the API show in
  their field; a 403 or 404 is worded by the client, and a 404 closes the dialog and says the
  group is gone. Both dialogs ship in the lazy messaging chunk.
- **A parent reading a child's chat** has `access: read` and `unread_count: null`: no
  composer, no pointer, titled "{teacher} · {child}".
- **Send errors** are chosen by `error_code` (`throttled`, `permission_denied`, `not_found`,
  `validation_error`), never by message text; the draft is kept on failure.
- **Stored nowhere.** Bodies, names and read state live only in the React Query cache for the
  life of the tab; no draft or message reaches `localStorage`.
- **Bundle.** Only `features/messaging/unread.ts` (and `api.ts`) is in the entry chunk, for
  the badge, imported by path from the shell.

## Moderation (`msg-moderation`)

Spec: `2026-11-22-msg-moderation-design.md` · ADR-0069 (staff reads) · decisions
`dec-msg-moderation`, `dec-safeguarding-under-18`. Owner answers Q1 to Q7 were approved as
recommended on 2026-11-22; counsel's review of Q5 (the legal basis for keeping reported
content and refusing erasure while a report is open) is owed and recorded in `ISSUES.md`.

Four things: reports, a staff review of reported chats only, messaging suspension, and unsend.

### Groups

A group (`msg-group-chats`) has no `counterpart` and many seats, so moderation reads
`ChatMembership` rows (`left_at` null) plus the teacher, never the pair. A suspended member
reads but does not post (`GroupFacts.member_suspended`); a suspended teacher makes the group
read-only for everyone, a suspended student only for themselves. A report names one person: a
message's author, else the group's teacher, and the teacher must name a message. Staff see a
reported group's title and every seat it has had (`former` marks an ended one); the audit
row names all of them. The rules are in the moderation spec's "Group chats" section.

### Tables (migration `0003_moderation`, additive only)

- **Message** gains `unsent_at` (null). An unsent message keeps its body in the row, and its
  file, both hidden from members (`body` reads as `""`, `attachment` as null, with
  `unsent: true`), for staff to open if the chat is reported. Both are removed 30 days later.
- **MessageReport**: `chat`, `message` (null: the whole chat), `reporter`, `reported`, `reason`
  (`not_for_a_child`, `harassment`, `off_platform`, `spam`, `other`), `note` (at most 1,000),
  `snapshot` (the reported message's text when it was reported), `status`
  (`open`, `dismissed`, `actioned`), `staff_note`, `resolved_at`, `resolved_by`. Partial unique
  constraints allow one open report per reporter per message, and per reporter per chat for a
  whole-chat report.
- **MessagingSuspension**: a row over time, never a flag. `user`, `reason`, `note`, `report`,
  `created_by`, `ends_at` (null: until lifted), `lifted_at`, `lifted_by`. Active means not
  lifted and not past `ends_at`, evaluated per request.

### Public API (`services`)

| Function | Does |
| --- | --- |
| `report(user, chat_id, message_id=, reason=, note=)` | anyone who may read the chat (a member, a reading parent, a child), not staff; `(row, created)`, a repeat returns the open report |
| `my_reports(user, chat_id)` | the caller's own reports as `{id, message_id, status: open\|closed}` |
| `unsend_message(user, chat_id, message_id)` | the author, within `UNSEND_WINDOW` (10 minutes) |
| `my_suspension(user)` | whether the caller is suspended, and until when |
| `staff_report_queue`, `staff_report_rows`, `staff_get_report`, `staff_reported_messages` | the staff reads; a chat opens only while it has an open report, otherwise `NotFoundError` |
| `staff_resolve`, `staff_suspend`, `staff_lift` | the staff writes, recorded on the rows themselves |
| `blank_unsent_messages`, `purge_moderation_records`, `retention_hold_chat_ids` | retention of moderated content, run by `messaging.tasks`; `blank_unsent_messages` clears an unsent message's text and deletes its file, and returns how many messages it cleared |
| `purge_expired_chats(*, now=None)` | deletes every chat whose retention clock has run out, with its messages, memberships and files; returns how many; run by `messaging.tasks` (see "Retention of whole chats") |

### API (all under `/api/v1/messaging/`)

| Method and path | Who |
| --- | --- |
| `POST chats/<id>/reports/` `{message_id?, reason, note?}` | a reader, not staff; 201 or 200 for a repeat; throttle `chat-report` (10/hour in `base.py`, raised in `local.py` and `test.py`) |
| `GET chats/<id>/reports/mine/` | the same |
| `POST chats/<id>/messages/<mid>/unsend/` | the author, within 10 minutes |
| `GET suspension/` | the caller's own state |
| `GET staff/reports/?status=open\|closed` | `IsStaff`; an audit row names every reporter and reported person listed |
| `GET staff/reports/<id>/`, `GET staff/reports/<id>/messages/` | `IsStaff`; 404 once the chat has no open report; an audit row per read naming every member of the chat (a group's former members included) |
| `POST staff/reports/<id>/resolve/` | `IsStaff`; 409 if already closed |
| `POST staff/suspensions/`, `POST staff/suspensions/<id>/lift/` | `IsStaff`; the target must be a member of the report's chat; never staff |

The message payload gains `unsent`; the polling form gains `unsent_ids` (ids unsent in the last
hour); `unread_count` stops counting unsent messages. Staff audit actions:
`messaging.staff_report_queue_viewed`, `messaging.staff_reported_chat_viewed`,
`messaging.staff_reported_messages_viewed`. Every staff GET writes its `platform.StaffRead` row
in the request's transaction, and fails with no body if it cannot (ADR-0069 rule 7). The
reported person is never told, and the reporter sees only a status.

**Staff alert and count** (`cur-content-moderation`). Each new report also alerts every active
staff user (`messaging.chat_reported`, in app and email, linking to `/staff/reports/<id>`, no
name, reason or text; see `notifications.md`), and `count_open_reports` is registered with
`kaleem.platform.staff_queues` for the staff Home.

### Personal data (ADR-0023)

- **What:** who reported whom, about which message, the reason and note, a copy of the reported
  message's text, staff outcomes and notes, suspensions, and when a message was unsent. A
  report never holds a copy of a file.
- **Why:** safeguarding children and adults in teacher and family chat.
- **How long:** an unsent message's text and file are removed 30 days after the unsend (kept
  while its chat has an open report). A report with its snapshot and notes is deleted 12 months after it was
  resolved. A suspension is deleted 12 months after it ended or was lifted, whichever was
  first. A chat with an open report, or one resolved in the last 12 months, is held from
  `purge_expired_chats`. Staff reads stay ADR-0069's 12 months.
- **Who sees it:** the reporter sees their own report's status; staff see the queue and, while
  a report is open, the chat; the reported person sees nothing; a suspended person sees that
  they are suspended and until when.
- **Hooks** (`messaging.reports`, `personal_data_reports.py`): export returns the reports the
  person filed and their own suspensions, not reports about them, and not staff's notes. Erase
  runs first (order 100, as billing's does) and is refused with `erasure_on_hold` while a
  report about the person is open, without saying why; otherwise it blanks the note and
  snapshot of the reports they filed. The existing `messaging.chats` erase also blanks unsent
  bodies and removes unsent files at once, without waiting for the 30 days, since they are the
  person's own messages.

### Tasks

`messaging.blank_unsent_messages` (30 days) and `messaging.purge_moderation_records` (12
months) are idempotent. Unsent messages without a file are cleared in batches; one with a file
is cleared in its own transaction, which locks the chat row and reads its open reports again, so
a report filed during the run keeps the file. With no store configured that message is left
whole, logged by id and retried the next night. Both have daily beat entries (03:53 and 04:29
UTC), added after the task names had deployed, as the blue-green rule requires.
`messaging.purge_expired_chats` (below) shipped the same way: the task in `msg-retention` part 1,
its beat entry one release later (04:37 UTC, landed in meta #366 on 2026-12-15).

### Retention of whole chats (`msg-retention`)

`services.purge_expired_chats(now=None) -> int`, run by `tasks.purge_expired_chats`. A chat is
**due** when 365 days (`CHAT_RETENTION`) have passed since the latest of: its last message, its
creation, and the end of the teaching link behind it. It is **never** due while a link is still
taught, or while `retention_hold_chat_ids` holds it.

| Chat kind | Link end (read from scheduling) |
| --- | --- |
| `student_teacher` | the (teacher, student) pair's end |
| `parent_teacher` | the latest end over (teacher, child) for the parent's **current** children; one child still taught keeps the chat; a parent with no current child runs on the chat's activity |
| `group` | the latest seat end: a seat ends at the earlier of its `left_at` and its (teacher, student) link end; a seat still open on a pair still taught keeps the group; the teacher's own seat is ignored |

A pair's end is the latest `ended_at` of their assignments, and none while any assignment is
`ACTIVE` in any subject. An ended assignment with no recorded `ended_at` gives no end: the
chat's own activity is the clock. The walk is by ascending id in batches of
`RETENTION_BATCH_SIZE`: the candidate filter is "activity at least a year old and not held",
and per batch the inputs are read in a fixed number of queries (one `scheduling.link_ends`, one
membership query, one `identity.get_children` per distinct parent).

Each due chat is deleted in its own transaction: lock the row, re-check the hold (a report
filed since the scan wins), delete each attached upload through `content.delete_upload` (a
missing upload is skipped), then the chat; the cascade takes memberships, messages, attachment
rows and old reports (`MessagingSuspension.report` is `SET_NULL`). If `content` has no store
(`StorageNotConfigured`) that chat's transaction rolls back and it is retried the next night:
a message row never goes while its file stays stored. Logs carry counts and chat ids only.
Idempotent, so both blue-green colours' beats are harmless. Not here: rolling deletion of old
messages inside a live chat, and any staff tool to run or pause it.

### Dashboard

Member side (`features/messaging`): a `ReportDialog` for a message or the whole chat, Report
and Unsend on `MessageItem` (Unsend only on the caller's own message younger than 10 minutes,
and the button goes by itself as the window passes), "Message unsent" in the unsent message's
place for both sides, a state chip on a reported message ("Reported", then "Closed"), "Report
this chat" in the thread header, and a `SuspendedNotice` above the chat list. Errors are
chosen by `error_code`. Staff side (`features/admin/messaging`, routes `/staff/reports` and
`/staff/reports/$reportId`, the lazy `staffMessaging` catalogue): the queue with Open and
Closed views, the review with the report, the members, the thread (unsent messages marked, the
reported one highlighted), Dismiss and Action taken, Suspend and Lift. Resolving replaces the
page with a confirmation and reads nothing more, because the chat answers 404 once its last
open report is closed. Staff reads are never refetched on focus: each one is audited.

### Tests

Backend: the policy table rows for `member_suspended`, the access matrix with a suspended
member, `test_unsend.py`, `test_reports.py`, `test_suspension.py`, `test_staff_api.py`
(non-staff 403 on every route, the audit rows and their subjects, a failing `record` failing
the request under `transaction=True`), `test_personal_data_reports.py` and `test_retention.py`.
Every regression test was mutation-checked. End to end, `dashboard/e2e/msg-moderation.spec.ts`:
a report persists after reload; staff review, resolve, and the guardian sees it closed; an
unsend seen by the other side after a reload; the review in Arabic at 320px in both themes with
axe. Suspension is covered by unit tests only, because it would make the shared seeded chats
read-only for every other spec.

## Attachments (`msg-attachments`)

Spec: `2026-11-22-msg-attachments-design.md` · ADR-0074 · decisions `dec-msg-attachments`,
`dec-safeguarding-under-18` (option 1), `dec-msg-retention`. The owner approved the spec and
Q1 to Q5 as recommended on 2026-11-22; Q2 and Q4 were widened when `msg-moderation` landed
(staff open a reported chat's files; an unsend applies to the file too). `msg-unsent-file-hold`
(2026-12-22, owner decision) set how: an unsent file is held as the unsent words are. The legal
drafts name attachments (`msg-privacy-docs`); counsel's review is owed (`hg-counsel-review`,
`hg-msg-dpia`; `ISSUES.md`).

One photo or PDF per message, with an optional caption, in a **direct** chat. A group has no
attachments in this release: its summary lists no `attachment_types`, an attach is a 403, and a
file cannot get into one through the API, but whoever may read a group may open a file that is
there (the policy is the read policy, never `chat.counterpart`).

### Table (migration `0004_message_attachment`, one new table, nothing altered)

- **MessageAttachment**: `message` (one-to-one, cascade: a file is a fixed property of one
  message), `upload_id` (content's `UserUpload` id as a plain, unique integer: not a foreign
  key, because messaging never touches content's tables), `name`, `content_type`, `size`
  (copied from `UploadInfo` at send time, so history costs no call into content).
  `Message.body` may be empty when the message has a file.

### Who may attach, who may open

- **Attach** needs `Access.POST` in a `student_teacher` or `parent_teacher` chat
  (`policy.attachment_families`, a pure function: no queries). A student under 18 in a
  `student_teacher` chat sends PDFs only; the teacher and every adult send either. A read-only
  chat, a reading parent, a suspended member, a group and an outsider send nothing. The server
  uploads an under-18 student's file under the `message_document` kind, so content's own
  sniffed check refuses a photo.
- **Open** follows the read policy: both members for good, the linked parent of an under-18
  student, a current group member or the parent of a minor member, a suspended member too.
  Anyone else, an unknown message, a message in another chat, one with no file, an erased one and
  an unsent one all get the same 404 as an unknown chat. Staff open a file only through the
  report review, which opens an unsent message's file too.

### API

| Method and path | Result |
| --- | --- |
| `POST chats/<id>/attachments/` multipart `{file, body?}` | 201 with the message; 400 `validation_error` (no file, caption over 4,000), 400 `upload_type_not_allowed`, `upload_too_large`, `upload_unreadable`, `upload_quota_exceeded`; 403; 404; 429; 503 `storage_not_configured` |
| `GET chats/<id>/messages/<mid>/attachment/` | 302 to a fresh 300-second signed URL, `Cache-Control: no-store`; 404 as above; 503 when storage is not configured |
| `GET staff/reports/<id>/messages/<mid>/attachment/` | `IsStaff`; the same redirect while the chat has an open report, unsent files included until they are removed; one `messaging.staff_reported_attachment_viewed` audit row naming every member; 404 otherwise |

Check order on POST: the throttles (`chat-send` and content's `UploadThrottle`, scope `upload`,
60 an hour), the read check (404), the post check (403), the caption, then
`upload_user_file`. The upload, the message and the attachment row are written in one
transaction, and the notice for the other side is sent inside it, as for a text message.
The message payload gains `attachment: null | {name, content_type, size}`, never a URL (it
would expire inside the history cache); the chat summary gains `attachment_types`
(`["image","pdf"]`, `["pdf"]` or `[]`).

### Unsend, erasure, retention

- **Unsend** (`msg-moderation`, `msg-unsent-file-hold`) keeps the attachment row and marks the
  upload held (`content.hold_upload`), in the same transaction; it needs no file store. From
  then on no one in the chat sees the file or gets an address for it; an address issued before
  the unsend runs out with its five minutes. Staff open it only while the chat has an open
  report, filed before or after the unsend, and each open is audited. 30 days after the unsend,
  or once no report on the chat is open if that is later, `blank_unsent_messages` deletes the
  upload, its object and the attachment row together with the text.
- **Erasure** (`messaging.chats` hook, before `content.uploads` at order 900): the person's
  attachment rows are deleted, then content deletes their uploads and objects, held ones
  included. Export adds each message's attachment name, type and size, an unsent one as it does
  its text. Another person's file in the same thread stays.
- **Retention** (`msg-retention`): `purge_expired_chats` deletes each attachment's upload with
  its chat, in the chat's transaction (the object after commit).

### Personal data (ADR-0023)

- **What:** the file (a photo can show a child), its name, type, size, who sent it and when.
  Images are stored re-encoded, without their metadata.
- **Why:** lesson communication (a worksheet, a marked mushaf page, a homework scan).
- **How long:** with its message's words: until the author's erasure or the chat's retention
  purge, and after an unsend for 30 days (longer while a report on the chat is open). It counts
  against the sender's 1 GiB while the message stands; once unsent it uses the held allowance
  (`content.md`).
- **Who sees it:** whoever reads the chat; staff only through an open report, audited.

### Dashboard (`features/messaging`, lazy `messaging` chunk)

The composer has an **Attach** button, shown only when the chat's `attachment_types` is not
empty; it opens the shared `FileUpload` (progress, Cancel, Retry) with an `accept` that mirrors
what this person may send, and a finished upload becomes a message and closes the panel with
focus back on Attach. `MessageItem` draws a photo inline (`alt` "Image: name", lazy, never wider
than the bubble) or a PDF as a link row; both go to the API's redirect, so a thread left open
for an hour still loads. A photo that fails to load becomes the file row, named as an image. Refusals are worded by
`error_code`. The staff review shows each file as a link to the audited staff route and never
loads one by itself. The dashboard's `img-src` names the API's origin, and, when
`KALEEM_UPLOADS_ORIGIN` is set, the object store's origin, where the redirect ends
(`docs/architecture/content.md`, profile photo). Its value is set with the bucket's
credentials (the setup checklist, row 11).

### Tests

Backend: `test_policy.py` (`test_attachment_families`), `test_services.py`,
`test_api.py`, `test_access_matrix.py` (attach and open columns, groups included),
`test_attachments_in_moderation.py` (unsend, suspension, groups, notice, staff open),
`test_retention.py` (the removal of unsent files), `test_personal_data.py`,
`test_chat_retention.py`; content's `test_policy.py` and `test_services.py` for the new kind
and the held state. The unsent file is driven end to end in
`dashboard/e2e/msg-moderation.spec.ts` (not covered there: the 30-day removal, the audit row
and S3).
End to end, `dashboard/e2e/msg-attachments.spec.ts`: see the D3 table in `CLAUDE.md` for
what is and is not covered. Every regression test was mutation-checked.

## Real time (`msg-realtime`)

ADR-0050: a **notifier, not a carrier**, in its own container. Spec:
`2026-12-22-msg-realtime-design.md`. Operating it: `docs/runbook/inbox.md`.

```
send_message / send_attachment / unsend_message
   └─ on commit: PUBLISH kaleem.inbox.v1 {"chat_id", "user_ids"}   (broker Redis)
        └─ inbox: one subscriber → the sockets of those users
             └─ {"type":"chat","chat_id":n} → the browser fetches through the API
```

- **Who is told.** The chat's current members, the author included (their other tabs). A removed
  group member is not, and nor is **a parent who reads a child's chat**: they hold no seat and
  keep today's polling.
- **What it carries.** A chat id. No text, name or chat kind; a client sends nothing. The API
  remains the only place that decides who may read what, so the relay grants no access.
- **Publishing** (`kaleem/messaging/realtime.py`): after commit only; a Redis failure is one
  warning and never fails the send; 0.25 s timeouts. Not configured: no query, no publish.
- **Ticket.** `signaling.tokens`' codec with a key derived from `DJANGO_SIGNALING_SECRET` for
  this purpose only and a claim naming the inbox (`inbox/tokens.py`), so a room token cannot
  open an inbox and a ticket cannot open a room. 15 minutes; the socket is closed when it
  expires, so the API re-checks a session at least that often.
- **Relay** (`backend/inbox/`): `WS /ws/inbox`, offering `["kaleem.inbox.v1", <ticket>]`. It
  sends `ready` once registered, then at most one batch of `chat` frames a second. 5 sockets per
  person, 4,000 in all. If the Redis subscription ends for any reason, including silence, it
  closes every socket and refuses new ones until it is back: an open socket means a live
  subscription. It imports neither `kaleem` nor `django`, and `signaling` does not import it
  (import-linter).
- **Dashboard** (`features/messaging/realtime.ts`): `MessagingRealtime`, in the `_authed`
  layout only, so no chat socket exists on the call page. `ready` and `chat` invalidate the
  thread poll, the list and the unread queries (a hidden tab only marks them stale). It stops on
  a null ticket, a 401/403/404 or close code 4410, and otherwise retries with full-jitter
  backoff. **Poll intervals are unchanged** (10 s and 30 s).
- **Personal data (ADR-0023).** A chat id and its members' user ids, some of them children's, to
  know which open browsers to nudge. In memory while in transit: Redis pub/sub stores nothing,
  the relay forgets a socket when it closes, and ids and tickets are not logged. A member's own
  browser receives the chat id.

## Tests

- `inbox/tests/`, `test_realtime.py`, `features/messaging/realtime.test.tsx` and
  `dashboard/e2e/messaging-realtime.spec.ts` (live delivery across two browsers, and again after
  a dropped socket) cover "Real time". Not proven: the proxy's path routing and the deployed
  container (a staging check once configured), Safari and iOS, and capacity.
- `test_access_matrix.py`: every caller by every chat by list, read, post and mark-read, plus
  open, through the real endpoints on real rows around the 18th birthday.
- `dashboard/e2e/messaging.spec.ts` drives it through the UI across the real cookie and CSRF
  boundary: send, badge, reply and reload; a parent who can read and cannot post; a stranger
  refused; a student with no parent disabled for the teacher; the thread in Arabic at 320px
  in both themes; and a notice flow (`msg-notifications`): after two messages the student's bell
  holds one new "New message" item linking to the thread, with nothing from the chat in it, and the
  parent's bell holds none. Not covered: the polling interval itself (a unit test with fake timers),
  a second tab, Safari, and the email (no inbox in CI; `test_notices.py` owns it).
- `test_notices.py`: who is told, one notice per unread run, no content in the email, commit and
  rollback, refused sends, a recipient who switched a channel off, and a bound on the queries.
- `dashboard/e2e/messaging-groups.spec.ts` (5 flows, serial): a teacher creates a group and two
  students post, the author named after a reload; a parent of one member reads the whole group,
  the other family's child included, and cannot post; an outsider is refused by the page and
  by the API for reading and for posting; the thread in Arabic at 320px in both themes under
  axe; a removed student loses the group after a reload. Seeds: `seed_e2e` (the accounts) and
  `seed_e2e_message_groups` (the teaching links). Each flow was mutation-checked against the
  policy row it depends on.
- `test_policy.py`, `test_services.py`, `test_api.py`, `test_personal_data.py`,
  `platform/tests/test_pagination.py`, and a settings test for the throttle override.
- Every regression test was mutation-checked against the code it guards.

## Not here

Attachments in a group, several files in one message, previews or thumbnails, deleting a file
without deleting its message, push, notifications (to staff or to a reporter), self-serve
blocking, editing, and the privacy notice. For real time: typing indicators, presence, "Seen"
marks, a live notification bell, live membership changes, a ping for a reading parent, slower
polling and a second relay replica. For groups: classes,
group sessions and calls, per-class leaderboards, students creating or leaving a group, parents
posting, co-teachers, renaming a group, mentions, reactions, and staff-created groups.
