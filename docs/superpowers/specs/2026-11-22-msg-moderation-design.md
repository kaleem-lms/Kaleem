---
name: msg-moderation
phase: v1 (wave 4, msg stream)
modules: [messaging, platform (StaffRead, read only), dashboard messaging + staff]
status: approved (owner, 2026-11-22)
created: 2026-11-22
closed: null
---

## Goal

Chat between adult teachers and families, children included, is live on the backend
(`msg-core-backend`, ADR-0055) and in the dashboard (`msg-dashboard-ui`). Nobody can report a
message, staff cannot see a chat at all (`policy.access`: "Staff have no special access
here"), and a sent message cannot be taken back. This unit adds:

1. **Reports** from anyone who can read a chat, about one message or the whole chat, into a
   staff queue.
2. **Staff review** of a reported chat, and only of a reported chat, while its report is
   open. Every staff read writes a `platform.StaffRead` row (ADR-0069) in the request's
   transaction.
3. **Messaging suspension**: staff stop a person from sending in any chat, for a time or
   until lifted.
4. **Unsend**: an author takes back their own message within a short window.

Decisions applied: `dec-msg-moderation` (recommended: reactive, plus the under-18 rules),
`dec-safeguarding-under-18` option 1, `dec-msg-retention`, `dec-admin-surface` (ADR-0057),
`lb-dec-erasure-semantics`. The owner's 2026-11-22 note puts staff reading, report flows,
blocking and retention of moderated messages up for approval here: they are **Owner
questions** Q1 to Q7 below. The flows are written as the recommended answers.

## User flow

**Member side** (`/messages/$chatId`):

1. **Report a message.** Each message from someone else has a **Report** action. The
   member picks a reason (Q7) and may add a note (up to 1,000 characters), then confirms.
   The thread then shows "Reported. Our team will review it." on that message. Reporting
   the same message again shows the same state and files nothing new.
2. **Report the chat.** The thread header has **Report this chat**, with the same dialog,
   for a pattern rather than one message.
3. **Who may report.** Both members and a linked parent reading an under-18 child's chat
   (Q2). A child can report. Reporting works in a read-only chat too.
4. **Who is told.** The reporter sees the state above, and "Closed" once staff resolve it,
   with no detail. The reported person is never told. No email or notification is sent
   in this unit.
5. **Unsend.** An author's own message shows **Unsend** for 10 minutes after sending
   (Q6). After confirming, both members (and a reading parent) see "Message unsent" in its
   place. The other side's open thread picks it up on its next poll. An unsent message no
   longer counts as unread.
6. **Suspended.** A suspended person sees a notice on `/messages`: "You can't send
   messages right now." with the end date when there is one. They still read their history.
   Every chat they are a member of is read-only for **both** members (Q4). The other
   member sees the existing generic read-only notice and is not told why.

**Staff side** (`/staff/reports`, staff only, ADR-0057):

7. **Queue.** Open reports, oldest first: reason, when, chat kind, reporter and reported
   person by name, and whether the reported chat has an under-18 student. "Closed" shows
   resolved ones from the last 90 days.
8. **Review** (`/staff/reports/$reportId`). The report, the chat's other open reports, both
   members with any active suspension, and the thread with **full bodies, unsent messages
   included and marked**, paged from the newest. The reported message is highlighted and a
   snapshot of its text at report time is shown beside it. The page is read-only.
9. **Resolve.** **Dismiss** or **Action taken**, with an optional staff note. Once no open
   report remains on the chat, staff can no longer open it (404).
10. **Suspend.** From the review page, on either member: a reason, and an end date or none.
    **Lift** ends it at once. Staff cannot suspend staff.

Errors: 404 for a chat or message the caller may not read, exactly as an unknown id; 403
unsend by a non-author or after the window, staff-only endpoint called by a non-staff user,
suspending staff; 400 bad reason or note too long; 429 `chat-report` throttle. Staff GETs
answer 500 if their audit row cannot be written (ADR-0069, deliberate).

## Data model delta

`messaging` migration `0003_moderation`, additive only. It depends on `0002_group_chats` (`msg-group-chats`,
ADR-0072), which landed first; the number was `0002` until the two units were reconciled.

```text
Message (+)                MessageReport                  MessagingSuspension
  unsent_at  null            id                             id
                             chat         FK Chat           user        FK User
                             message      FK Message null   reason      choice
                               (null: the whole chat)       note        text ≤1,000 ("")
                             reporter     FK User           report      FK MessageReport null
                             reported     FK User           created_by  FK User (staff)
                             reason       choice            created_at
                             note         text ≤1,000 ("")  ends_at     null (none = until lifted)
                             snapshot     text ≤4,000 ("")  lifted_at   null
                             status  open|dismissed|actioned  lifted_by FK User null
                             staff_note   text ≤1,000 ("")  INDEX (user, lifted_at)
                             created_at
                             resolved_at  null
                             resolved_by  FK User null
                             UNIQUE (reporter, message) WHERE status=open
                             UNIQUE (reporter, chat) WHERE status=open AND message IS NULL
                             INDEX (status, created_at), INDEX (chat, status)
```

A suspension is a row over time, never a flag (don't-do 7). "Active" means `lifted_at` is
null and `ends_at` is null or in the future, evaluated per request. User FKs are `CASCADE`
as in `0001`, except `resolved_by` and `lifted_by` (`SET_NULL`). Accounts are anonymized
in place (`erase_account`), so rows survive an erasure. Not registered in Django admin.

**Personal data (ADR-0023).**
- *What:* who reported whom, about which message, the reason and note, a copy of the
  reported message's text, staff outcomes and notes, suspensions, and the time a message
  was unsent. Unsent bodies stay in the row, hidden from members.
- *Why:* safeguarding children and adults in teacher/family chat.
- *How long (Q5):* an unsent body is blanked 30 days after unsend. A report with its
  snapshot and notes is kept for 12 months after it is resolved, then deleted. A
  suspension is kept 12 months after it ends or is lifted. A chat with an open report, or
  one resolved in the last 12 months, is held from `msg-retention`'s purge. Staff reads
  stay ADR-0069's (12 months).
- *Who sees it:* the reporter sees their own report's status. Staff see the queue and,
  while a report is open, the chat. The reported person sees nothing. A suspended person
  sees that they are suspended and until when.
- *Export* (new hook `messaging.reports`): reports the person filed (reason, note, time,
  open or closed, never the outcome) and their own suspensions (reason, dates). Reports *about* the person are not
  exported while open (Q5, counsel). *Erase:* refused while a report naming the person as
  reported is open, the way billing's hook refuses during a live subscription (Q5).
  Otherwise their reports' notes and snapshots are blanked. The existing `messaging.chats`
  erase also blanks unsent bodies.

## API delta

All under `/api/v1/messaging/`. Session auth and CSRF. Authorisation always runs before
validation, as in the core unit. Errors carry `error_code`.

| Method and path | Who | Result |
| --- | --- | --- |
| `POST chats/<id>/reports/` `{message_id?, reason, note?}` | anyone who may read the chat, not staff | 201 `{id, status}`; 200 with the existing open report on a repeat; throttle `chat-report` |
| `GET chats/<id>/reports/mine/` | same | `[{id, message_id\|null, status}]`, so the thread can show state |
| `POST chats/<id>/messages/<mid>/unsend/` | the author, within 10 minutes | 200 message |
| `GET suspension/` | any | `{suspended, ends_at\|null}` for the caller |
| `GET staff/reports/?status=open\|closed&page=` | `IsStaff` | page of `{id, chat_id, kind, reason, created_at, status, reporter, reported, minor_in_chat}`; audit row naming everyone listed |
| `GET staff/reports/<id>/` | `IsStaff` | report, the chat's open reports, members with active suspension; 404 once the chat has no open report; audit row |
| `GET staff/reports/<id>/messages/?cursor=` | `IsStaff` | newest-first cursor page with full bodies and `unsent_at`; audit row per page naming every member of the chat |
| `POST staff/reports/<id>/resolve/` `{outcome, staff_note?}` | `IsStaff` | 200; 409 `conflict` if already resolved |
| `POST staff/suspensions/` `{user_id, reason, note?, ends_at?, report_id}` | `IsStaff` | 201; `user_id` must be a member of the report's chat; 403 for staff targets |
| `POST staff/suspensions/<id>/lift/` | `IsStaff` | 200 |

Changed, additively:
- `Message` payload gains `unsent: bool`. The body is `""` to members when unsent.
- The polling form (`?after=`) gains `unsent_ids`: ids in this chat unsent in the last hour,
  so an open thread updates.
- `unread_count` stops counting unsent messages.
- `policy.ChatFacts` gains `member_suspended`. A member's `POST` becomes `READ` while either
  member is suspended. A reading parent is unchanged.

Staff audit actions (ADR-0069 rule 7): `messaging.staff_report_queue_viewed`,
`messaging.staff_reported_chat_viewed`, `messaging.staff_reported_messages_viewed`.
Resolve, suspend and lift are writes, not reads, and are recorded on their own rows.

Throttle `chat-report`: 10/hour per user in `base.py`, raised in `local.py` and `test.py`
like `chat-send`.

Tasks: `messaging.blank_unsent_messages` (30 days) and `messaging.purge_moderation_records`
(12 months), both idempotent and batched. They ship here and their beat entries follow in
the next release (ADR-0069's blue-green rule). `services.retention_hold_chat_ids()` is the
hold `msg-retention` will honour.

**Expand/contract.** New nullable column, new tables, new routes and additive payload fields.
The previous bundle ignores `unsent` and `unsent_ids` and never calls the new routes. The
previous backend never writes `unsent_at`. Safe across the blue-green window.

## Frontend

- **Member** (`src/features/messaging/`): `ReportDialog` (reason radios, note `Textarea`,
  count), report and unsend actions on `MessageItem` (a menu button, 44 px target, accessible
  name with the author and time), a **Report this chat** action in the `ChatThread` header,
  a reported/closed chip, the "Message unsent" state, `SuspendedNotice` in `MessagesLayout`.
  Unsend is offered only while `created_at` is under 10 minutes old; the server decides.
  Errors map by `error_code` (`throttled`, `permission_denied`, `not_found`,
  `validation_error`).
- **Staff** (`src/features/admin/messaging/`): routes `src/routes/_authed/staff/reports.tsx`
  (queue, Open/Closed tabs) and `staff/reports/{-$reportId}.tsx` (review), under the existing
  `requireStaff` layout. A **Reports** link on `StaffHomePage`. States: loading, empty
  ("No open reports"), error with retry, not available (404), resolved.
- **Copy.** Member strings in the `messaging` catalogue. Staff strings in a new lazy
  `staffMessaging` catalogue registered in `i18n-namespaces.ts`. Arabic is a draft until
  `hg-arabic-review`.
- **Bundle.** Everything is in lazy route chunks. The initial chunk may grow by at most
  3,000 bytes (unit allowance); the build's budget check stays green.
- Tokens-only styles, logical properties (RTL), reflow at 320 px, WCAG 2.2 AA. The dialogs
  use the `Dialog` primitive with focus return.

## Module boundaries

`messaging` owns everything. It calls `identity.services` (`get_users`, existing) and
`platform` (`staff_reads.record`, `permissions.IsStaff`, `exceptions`, `pagination`,
`personal_data`). There are no new import-linter edges: `platform` is already allowed.
`platform/permissions.py` is not changed: `IsStaff` serves as is. Staff endpoints live in
`messaging/api`, as identity's staff views do. There are no events; notifications to
staff or reporters belong to a later unit.

## Group chats

`msg-group-chats` (ADR-0072) added a third chat kind with no `counterpart` and any number of
seats (`ChatMembership`, `left_at` null while a member is in). This unit was written for two
people. The rules above hold for a group as follows; where a rule says "both members" it
means the people named here.

- **Who is in a group.** The teacher plus every seat with `left_at` null. A parent who reads
  a minor's group holds no seat.
- **Suspension.** A suspended member still reads the group but does not post, as in a direct
  chat. A suspended **teacher** makes the group read-only for every member, as a suspended
  teacher does in every direct chat. A suspended **student** is read-only for themselves
  only: one person's suspension does not silence the other members, and none of them is told
  why. A reading parent is unchanged. `group_access` gains the input `member_suspended`
  (the viewer, or the group's teacher).
- **Under 18, per member.** A group is all-minor or all-adult (ADR-0072 Q3), and
  `group_access` already makes an adult in a group that still has a minor member read-only.
  Moderation adds nothing to that rule. The staff queue's under-18 flag is true when any
  current student member is under 18.
- **Who may report.** Any current member of a group, and a linked parent of a current
  under-18 member (who reads the whole group), under the direct-chat rules: not staff, not
  one's own message, a read-only chat or a suspended reporter may still report, and a person
  who cannot read the group (a former member, an outsider, a parent of an adult) gets the
  same 404 as for an unknown group. A report names exactly one person. A group message's
  report names its author. A report of the **whole group** names the group's teacher, so a
  student or parent may file one; the **teacher** must name a message (400 on `message_id`),
  because a group has several people the teacher could mean. The report dialog explains this.
- **Staff review.** A reported group opens to staff on the same terms as a reported direct
  chat: only while a report on it is open, every read audit-logged once. The review shows the
  group's title and every seat it has ever had, the teacher first, with an ended seat marked
  (`former`): those people's messages are in the thread, so staff see who they are, and the
  audit row names all of them. Staff may suspend any of those people, not only current
  members, because a person removed after misbehaving still has other chats.
- **Unsend and unread** work as in a direct chat.
- **Retention and erasure** are keyed by chat and by person, so a group needs no change: an
  open report holds the group from the purge, and erasing a person refused while a report
  names them as reported.

## Out of scope

- Telling staff about a new report by email or notification (they use the queue), and
  telling the reporter or the reported person by any channel.
- Self-serve blocking (Q3). Contact filters and automated scanning (`dec-msg-moderation`
  option 2). Account-level suspension and sign-in bans (identity's).
- Reporting to authorities. That is an offline staff procedure for the owner's runbook.
- A screen for the StaffRead log (ADR-0069 rule 6). Attachments (`msg-attachments`). The
  retention purge itself (`msg-retention`, which consumes the hold).
- Editing messages.

## Test plan

Backend (pytest, first):
- Policy table rows for `member_suspended` (members READ, parent unchanged, an expired or
  lifted suspension ignored, `ends_at` boundary).
- Report: every reader role may report (member, reading parent, child), staff may not,
  non-readers get 404 identical to unknown, message from another chat is 404, repeat is 200
  with the same id, snapshot equals the body at report time and survives a later unsend or
  erasure, note at 1,001 is 400, 429 at the real rate, CSRF enforced.
- Unsend: author only, 10-minute boundary, twice is 403, members see `""` and `unsent`,
  `unsent_ids` in polling, unread count drops it.
- Staff: non-staff 403 on every staff route; review 404 for a chat without an open report
  and after the last report resolves; each GET writes its StaffRead row with the right
  subjects; a failed `record` fails the request with no body (ADR-0069 rule 7); full bodies
  include unsent; resolve twice is 409.
- Suspension: only members of the report's chat; staff target 403; every chat of the user
  turns read-only for both; lift restores; `GET suspension/`.
- Groups (see "Group chats"): the policy rows with `member_suspended`; a suspended student
  and a suspended teacher in a real group; who may report one and whom the report names;
  the staff queue flag, the review's members and its audit rows for a group; unsend and
  unread in a group.
- Personal data: `assert_hooks_honour_contract("messaging", ...)` for `messaging.reports`;
  erase refused while reported in an open report; export contents.
- Tasks: blanking at 30 days, purge at 12 months, idempotent; hold ids.

Dashboard (vitest): report dialog (reasons, note count, submit, repeat state, each
`error_code`), unsend shown only inside the window and only on own messages, "Message
unsent", `unsent_ids` merge, suspended notice, staff queue tabs and states, review page
(highlight, snapshot, unsent marking, resolve, suspend and lift), locale parity.

e2e (`dashboard/e2e/msg-moderation.spec.ts`, budget 30 s on CI), on the seeded
parent/teacher chat between `e2e.guardian` and `e2e.teacher`, with a per-run suffix:
1. **A report persists after reload:** the teacher sends a message; the guardian opens the
   chat, reports it, reloads, and still sees "Reported".
2. **Staff review:** `e2e.staff` sees it in the queue, opens the review with the highlighted
   message, resolves it; reloads, and it is under Closed. The guardian then sees "Closed".
3. **Unsend:** the guardian sends and unsends; after a reload the teacher sees
   "Message unsent".
4. **RTL:** the review page in Arabic, axe clean in both themes, no sideways scroll at
   320 px. `/staff/reports` joins the sweeps via `e2e/routes/admin.ts`.

Not in e2e, by design: suspension. It would make the shared seeded chats read-only for
every other spec. It is covered by backend and vitest tests.

## Owner questions

Each one has a recommended answer, and the flows above are written to it. **Answered
2026-11-22: the owner approved the spec and Q1 to Q7 as recommended** (this settles
`dec-msg-moderation`). One condition on Q5: counsel's review of the legal basis is owed
but legal work is deferred, so the merge does not wait for `msg-privacy-docs`. The owed
review is recorded in `ISSUES.md` and on the setup-and-deployment checklist.

- **Q1. What may staff read?** Recommended: the whole reported chat, only while it has an
  open report, every read audit-logged. Alternatives: only the reported message with the 20
  messages around it; or the whole chat with no time limit.
- **Q2. Who may report?** Recommended: both members and a parent reading a child's chat; a
  child may report. Alternative: members only.
- **Q3. Blocking.** Recommended: no self-serve block in v1. The relationship is a teaching
  assignment; the routes are a report, staff suspension, and a teacher change. Alternative:
  a member may block the other, and the chat turns read-only for both.
- **Q4. What does suspension stop?** Recommended: sending in every chat the person is in,
  read-only for both sides, history still readable, the other side not told why.
  Alternatives: only the reporter's chat; or the suspended person also loses read access.
- **Q5. Retention and erasure of moderated content (counsel).** Recommended: report snapshot
  and notes kept 12 months after resolution; reported chats held from the purge for as long;
  erasure of a person refused while an open report names them as reported; reports about a
  person left out of their export while open. Counsel confirms the legal basis in
  `msg-privacy-docs`.
- **Q6. Unsend.** Recommended: 10 minutes; the body is hidden from members at once and kept
  30 days for staff if the chat is reported. Alternatives: permanent blanking at once; or no
  unsend in a chat with an under-18 student.
- **Q7. Report reasons** (English, Arabic to `hg-arabic-review`). Recommended: "Not
  appropriate for a child", "Harassment or bullying", "Asking to talk outside Kaleem or for
  contact details", "Spam or advertising", "Something else".

## Build notes (2026-11-22)

Decisions made while building, none of which changes the owner's answers:

- **Unsent bodies held while a report is open.** `blank_unsent_messages` skips a chat that has
  an open report, so staff reviewing it still see what was unsent. The 30 days then run on
  once the report is resolved. Without this the 30-day clock could clear a body in the middle
  of a review.
- **The erasure refusal does not say why.** It answers `erasure_on_hold` with "We cannot
  delete this account right now. Please contact support to continue." because the reported
  person is never told they were reported.
- **A suspension's retention clock starts at the earlier of its lift and its end date.**
- **Erase blanks the note and snapshot of the reports the person filed**, and leaves the
  reports about them (their messages are blanked by `messaging.chats`; the report row and its
  snapshot live on the 12-month clock). Counsel's review of Q5 covers this too.
- **Routes.** One route file, `staff/reports/{-$reportId}.tsx`, serves the queue and the
  review (as the families pages do); there is no separate `staff/reports.tsx` layout.
  The staff home loads the `staffMessaging` catalogue as well, because its Reports link reads
  its label from there.
- **Reports are not refetched.** Every staff read is audited, so the staff queries do not
  refetch on focus or reconnect, and resolving a report reads nothing more. Each flag is
  tested on its own, against data made stale, since fresh data is never refetched anyway.
- **The export shows what the app shows.** A filed report is exported as `open` or `closed`,
  the same coarse status the reporter sees, so the data export does not reveal whether staff
  acted against the other person.
- **The queue's under-18 flag costs one identity query per page**, not one per parent:
  `identity.services.get_children_birthdates` answers for every parent on the page at once.
- **Report reasons** are stored as codes; the English and Arabic labels live in the
  dashboard catalogues (Arabic is a draft until `hg-arabic-review`).
