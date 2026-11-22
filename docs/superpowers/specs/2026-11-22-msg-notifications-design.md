---
name: msg-notifications
phase: v1 (wave 5, messaging stream)
modules: [messaging]
status: approved
created: 2026-11-22
closed: null
---

## Goal

When someone writes in a chat, the other member is told. Today nothing tells them: the
only signal is the unread badge on the Messages link, and only while they are signed in.

This unit makes messaging the first caller of `notifications.notify()` (ntf-core,
ADR-0059). Each new message produces at most **one notice per chat per unread run**. That
notice is an in-app item in the bell (`ntf-inapp-feed`) plus an email
(`ntf-email-foundation`). Neither one carries any content from the chat.

It adds no model, no migration, no endpoint and no dashboard code. The edge
`messaging -> notifications.services` and its mirror contract are already on backend
`origin/main` (ADR-0059).

**Approved by the owner on 2026-11-22, with every recommendation below**
(`dec-spec-approval`: new product behaviour, and some recipients are children). The
answers: one in-app notice and one email per chat for each run of unread messages, sent
immediately, no digest and no quiet hours, each person able to switch them off; a parent
is NOT told about messages in their child's chat with the teacher (they can still read
that chat) but is told about their own chats; children get the in-app notice and an email
with no message content, like anyone else.

1. **How often.** Notices are coalesced per chat. The first message after the recipient's
   read pointer produces a notice and an email. Later messages in the same chat produce
   nothing until the recipient reads the chat. The next message after that starts a new
   run. Notices go out straight away: no digest, no delay and no quiet hours in v1. The
   kind can be switched off (`D-ntf-mandatory-kinds`: not security, payment or
   cancellation), per channel, once `ntf-preferences` ships the settings card.
2. **Parents.** A parent who can read their under-18 child's `student_teacher` chat
   (`dec-msg-visibility`) is **not** notified of messages in it. A parent is still
   notified as a member of their own `parent_teacher` chats. The alternative is to notify
   the parent too, switchable, which doubles the volume of every child's chat.
3. **Children as recipients.** An under-18 student who is a member of a chat receives the
   in-app notice and the content-free email, like any member.

## User flow

1. A teacher sends a message in a chat with a student (or a parent, or the other way
   round). `send_message` succeeds exactly as today.
2. In the same transaction, messaging calls `notify("messaging.new_message", ...)` for
   the **other member** only. It never notifies the author, a parent reader or staff.
3. The recipient's bell shows "New message" within one poll. The item links to
   `/messages/<chat_id>`. Opening it lands on the thread.
4. Unless the recipient switched email off, an email arrives in the recipient's own
   language. The subject is "New message". The body has the generic line
   ("Open kaleem to see the details.") and a button to `/messages/<chat_id>`.
5. More messages in that chat produce no new notice and no new email until the recipient
   reads the chat (the dashboard moves the read pointer). The next message after that
   produces one new notice.

Edge and error cases:

- **The send rolls back.** No notice and no email (`notify` runs inside the transaction,
  and email goes out on commit).
- **Two messages race** for the same unread run. The `(recipient, kind, dedupe_key)`
  unique constraint keeps it to one notice. ntf-core's concurrency test proves that.
- **The recipient switched a channel off.** That channel is `suppressed`, so it is logged
  and not sent.
- **Email is not configured** (staging until the mail credentials step). The email
  delivery is `failed` with `channel_unconfigured`, an ERROR is logged, and the in-app
  notice still appears. This is ntf-core's rule, not new.
- **The recipient is inactive or erased.** The email adapter records `recipient_inactive`.
  Erasure removes the notices (ntf-core's erase hook).
- **A read-only chat** (the assignment ended, or a minor with no linked parent). Nothing
  can be sent, so nothing is notified.
- **Opening the chat directly**, not through the bell, does not mark the bell item read.
  The feed has no "read by link" service, and adding one is ntf scope. Accepted for v1,
  and recorded in `ISSUES.md`.

## Data model delta

None. No migration. The rows are ntf-core's `Notification` and `Delivery`.

| Field | Value |
| --- | --- |
| `kind` | `messaging.new_message`, registered from `MessagingConfig.ready()` |
| `title` | `pgettext_lazy("notification", "New message")`, with an Arabic entry in messaging's catalog |
| `channels` | `DEFAULT_CHANNELS` (`in_app`, `email`), so no push |
| `mandatory` | `False` |
| `params` | none |
| `link` | `/messages/<chat_id>` |
| `dedupe_key` | `chat:<chat_id>:after:<recipient's last_read_message_id>` |

The dedupe key does the coalescing. It is fixed while the recipient's pointer stays put,
so `notify()` skips every later message in that run. It changes once they read, so the
next message opens a new run. A notice purged after 90 days frees its key, so a message
after that notifies again, which is the right result.

**Personal data (ADR-0023):**

- **What:** that a person had a new message in chat N, and when. The record holds a link
  with the chat id, the delivery outcome, and whether it was read. It holds no message
  text, no sender name, no chat kind and no params. Some recipients are students under 18.
- **Why:** so a person knows someone wrote to them without having to keep the dashboard
  open.
- **How long:** 90 days, read or not (`dec-retention-new-domains`, ntf-core's purge). The
  messages themselves follow `dec-msg-retention` and are not touched here.
- **Who sees it:** the recipient only, through the feed. The email goes to the
  recipient's own address, resolved at send time. There is no staff surface.

**Expand/contract.** Nothing changes shape. During the blue-green window, a
previous-colour worker that takes one of these email deliveries does not know the kind.
It records `failed`/`unknown_kind` and logs it, so the email is lost but nothing is
silent. The previous colour's feed hides the row until it is retired. Accepted: it
affects only the first deploy of the kind, and only for minutes.

## API delta

No HTTP change. `POST /api/v1/chats/<id>/messages/` keeps its request, response and
throttle. Internally:

- New `kaleem/messaging/notices.py`, which keeps the edit to `services.py`, a shared
  file, to one line. It holds the kind constant, `register_kinds()` (called from
  `ready()`) and `notify_new_message(chat, message)`. That function reads the recipient's
  pointer (one query) and calls `notifications.services.notify`.
- `services.send_message` calls `notices.notify_new_message(...)` inside its existing
  `transaction.atomic()` block.

## Frontend

No dashboard code. The bell (`ntf-inapp-feed`) renders the kind's title and link
generically, and the thread route `/messages/$chatId` already exists
(`msg-dashboard-ui`). This unit adds one e2e flow, in `dashboard/e2e/messaging.spec.ts`,
that needs the dashboard half of `ntf-inapp-feed`. Done means that flow is green in CI and
the notice is seen in a browser on staging.

## Module boundaries

`messaging` owns this. It calls `kaleem.notifications.services` (`register_kind` and
`notify`), an edge ADR-0059 already opened and that `tests/test_notifications_producer_edges.py`
already pins. It imports no notifications model. Its tests read notification rows through
the feed services (`list_feed`, `unread_count`) and the email outbox, not through the
models, so no `ignore_imports` is added. There is no new event and no new ADR (the
programme entry: "Covered by the ntf-core ADR").

If this unit is the first producer to merge, it also adds the two beat entries that
ntf-core and ntf-email-foundation deferred to that unit: `notifications-purge-expired` and
`notifications-sweep-pending-email`. They go in `config/settings/base.py`, in a slot the
conductor assigns.

## Out of scope

- Digests, delayed email, quiet hours, and "only if not online". Each needs a new
  ntf-core mechanism (a delayed or conditional dispatch).
- Push. The kind lists no push channel. The push adapter is a later unit.
- Marking the bell item read when the chat is opened directly (`ISSUES.md`).
- Moderation notices, reports and unsend (`msg-moderation`), and group chats
  (`msg-group-chats`).
- The preferences card (`ntf-preferences`).

## Test plan

Backend, in `kaleem/messaging/tests/test_notices.py`:

- The kind is registered with its title, `in_app` and `email`, not mandatory, and no
  params.
- A teacher's message notifies the student and not the teacher. A student's message
  notifies the teacher. In a `parent_teacher` chat, the parent and teacher notify each
  other.
- The under-18 child's linked parent gets no notice for the child's chat, while the child
  does.
- Two messages before a read give one notice and one email. After `mark_read`, the next
  message gives a second notice.
- The link is `/messages/<chat_id>`. The email subject, text and HTML hold neither the
  message body nor the author's name, checked against `mail.outbox` with a body and name
  that are distinctive strings.
- The email goes out only on commit (`django_capture_on_commit_callbacks`). A send that
  rolls back leaves no notice.
- Refused sends notify nobody: an empty body, a read-only chat, or an unknown chat.
- A recipient who switched email off (`set_preference`) gets no email, and the in-app
  item is still written.
- `send_message`'s query count stays bounded (`django_assert_max_num_queries`).
- The Arabic catalog has the title (`tests/test_translation_catalogs.py`).

e2e, added to `dashboard/e2e/messaging.spec.ts`'s serial describe, with a time budget of
about 10 s:

- After the teacher's message (and a second one), the booked student's bell has exactly
  one "New message" item linking to `/messages/<chatId>`. Clicking it opens the thread.
- The guardian's bell has no item linking to that chat.

Assertions match by title and href, not by the bell's total, so a later producer's
notices on the same accounts cannot break the flow.

## Open questions

None. The three items under **Goal** were approved by the owner on 2026-11-22. The
Arabic title goes to `hg-arabic-review`.
