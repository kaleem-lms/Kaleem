# messaging — architecture

Direct chats between a teacher and a student, or a teacher and a parent. Text only. The
dashboard polls (ADR-0050); nothing here holds a socket.

**Describes backend `feat/msg-core-backend`** (unit `msg-core-backend`, written 2026-10-18).
A change to the module updates the section it touches in the same PR.

Spec: `2026-10-18-msg-core-backend-design.md` · ADRs: 0023 (personal data), 0048 (export and
erase hooks), 0050 (chat transport), 0055 (the messaging to scheduling edge). Product
decisions applied: `dec-msg-visibility`, `dec-safeguarding-under-18` (option 1 each),
`dec-msg-retention`, `lb-dec-erasure-semantics`.

## The four fixed fields

### Owns

Three tables in `kaleem/messaging/models.py`, migration `0001_initial`. No other module reads or
writes them. None is registered in the Django admin: staff reads arrive audited, in
`msg-moderation`.

- **Chat**: `kind` (`student_teacher` or `parent_teacher`), `teacher`, `counterpart` (the
  student or the parent), `created_at`, `last_message_at`. Unique on `(kind, teacher,
  counterpart)`: the pair is the identity, so opening is get-or-create. Never deleted when an
  assignment ends; it becomes read-only, which is a rule, not a column.
- **ChatMembership**: `chat`, `user`, `last_read_message_id` (an id, not a foreign key; `0` is
  "nothing read"; it only moves forward). Two rows are written with each chat. Unique on
  `(chat, user)`. A parent who reads a child's chat has no row and no pointer.
- **Message**: `chat`, `author`, `body` (database check: at most 4,000 characters),
  `created_at`, `erased_at`. Never edited. Index `(chat, -id)` serves both history and polling.

### Public API

`kaleem.messaging.services`. It returns frozen DTOs (`Contact`, `ChatSummary`, `MessageInfo`,
`Person`), never models, except `open_direct_chat` and `readable_messages`, which the module's
own views use. Other modules do not call it yet; `msg-moderation` will.

| Function | Does |
| --- | --- |
| `list_contacts(user)` | who `user` may open a chat with, with the chat id or `None`, and `blocked="guardian_required"` for an under-18 student with no linked parent |
| `open_direct_chat(user, other_user_id, kind=None)` | get-or-create; `(chat, created)`. `kind` only when one person is a contact two ways |
| `list_chats(user, chat_id=None)` | the user's chats plus their under-18 children's, newest first, with `access`, `parent_visible` and `unread_count` |
| `get_access(user, chat_id)` | `Access.READ` or `Access.POST`; anything else is `NotFoundError` |
| `readable_messages(user, chat_id)` | an authorised queryset for cursor paging |
| `messages_after(user, chat_id, after_id)` | polling: newer messages, ascending, at most 100, plus `has_more` |
| `send_message(user, chat_id, body)` | needs `Access.POST`; tells the other member (see Notices) |
| `mark_read(user, chat_id, up_to_message_id)` | members only; forward only; another chat's id is ignored |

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

- **Who is told:** the other member of the chat, and only them. Never the author, never a parent
  who can read their child's chat, never staff. A parent is told about their own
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
- Anyone else, staff included, reads nothing.

## API surface

Mounted at `/api/v1/messaging/`. Session auth and CSRF as everywhere; an anonymous caller gets
the project-wide 403.

| Method and path | Result |
| --- | --- |
| `GET chats/` | `{id, kind, access: post\|read, counterpart:{id,name}, student:{id,name}\|null, parent_visible, unread_count\|null, last_message_at}`, page-number paginated |
| `GET chats/contacts/` | `[{user_id, name, kind, chat_id\|null, blocked: null\|"guardian_required"}]` |
| `POST chats/` `{user_id, kind?}` | 201 new or 200 existing; 403 not a contact or blocked; 400 ambiguous without `kind` |
| `GET chats/<id>/messages/` | cursor page, newest first; with `?after=<id>`, ascending with `has_more` (at most 100) |
| `POST chats/<id>/messages/` `{body}` | 201; 403 read-only or a parent; 400 empty or over 4,000 characters after trimming; 429 |
| `POST chats/<id>/read/` `{up_to_message_id}` | 204; 403 for a reading parent |

404 is both "unknown chat" and "a chat you may not read", with bodies that differ only in the
id; a bad `after`, body or message id on such a chat is still 404, never 400. Sending is
throttled by scope `chat-send`: 30 per minute per user in `base.py`; `local.py` (e2e) and
`test.py` raise it.

## Personal data (ADR-0023)

- **What:** message bodies, who wrote them and when, chat membership, read positions.
- **Why:** lesson-related communication between a teacher and a family.
- **How long:** until `msg-retention` purges at assignment end plus 12 months
  (`dec-msg-retention`). This unit stores no field for that: the end date is scheduling's.
- **Who sees it:** the two members; a linked parent of an under-18 student, read-only;
  nobody else through this API.

Registered from `MessagingConfig.ready()` as `messaging.chats` (ADR-0048). Export returns the
person's own chats (id, kind, created) and the messages they wrote. Erase blanks the body of
the person's messages and sets `erased_at` (once; a second erase keeps the first time),
resets their read pointers, and leaves the thread for the other member.

## Frontend (`dashboard/src/features/messaging`, `msg-dashboard-ui`)

The dashboard consumes the API above and adds no endpoint. Transport is **polling**
(ADR-0050); nothing is pushed.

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
- **A parent reading a child's chat** has `access: read` and `unread_count: null`: no
  composer, no pointer, titled "{teacher} · {child}".
- **Send errors** are chosen by `error_code` (`throttled`, `permission_denied`, `not_found`,
  `validation_error`), never by message text; the draft is kept on failure.
- **Stored nowhere.** Bodies, names and read state live only in the React Query cache for the
  life of the tab; no draft or message reaches `localStorage`.
- **Bundle.** Only `features/messaging/unread.ts` (and `api.ts`) is in the entry chunk, for
  the badge, imported by path from the shell.

## Tests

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
- `test_policy.py`, `test_services.py`, `test_api.py`, `test_personal_data.py`,
  `platform/tests/test_pagination.py`, and a settings test for the throttle override.
- Every regression test was mutation-checked against the code it guards.

## Not here

Attachments, push, reports, staff reads, unsend, the purge, group chats,
editing, and the privacy notice.
