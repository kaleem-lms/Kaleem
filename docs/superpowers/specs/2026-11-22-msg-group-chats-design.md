---
name: msg-group-chats
phase: v1 (msg stream)
modules: [messaging]
status: approved (owner, 2026-11-22; Q0 to Q3 answered as proposed, see Owner answers)
created: 2026-11-22
closed: null
---

## Status first

**Approved by the owner on 2026-11-22.** Q0 to Q3 were answered as proposed (see "Owner answers"
at the end). `dec-group-sessions-scope` stays as answered for group **sessions** (deferred, with
ADR-0034's route: an SFU spike, a class entity and group booking); the owner reversed it for
group **chats alone**, and ADR-0072 amends ADR-0046 section 3 to say so.

The design keeps group chats separate from group sessions. A group is **owned by one teacher
and holds students that teacher already teaches one-on-one**. It needs no class entity, no
SFU and no group booking.

## Goal

A teacher who teaches several students one-on-one (a Quran circle, a tafsir cohort) can write
to all of them in one thread, and the students can answer each other there. This reuses the
direct-chat machinery that landed with `msg-core-backend` and `msg-dashboard-ui` (ADR-0050
polling, ADR-0055 messaging reads scheduling): the same `Chat`, `ChatMembership` and `Message`
tables, endpoints and thread screen. The only additions are a third chat kind, a title, a
membership end date, and three endpoints for the teacher to manage the group.

Decisions applied: `dec-msg-visibility` and `dec-safeguarding-under-18` (option 1 each),
`dec-msg-retention` (assignment plus 12 months), `lb-dec-erasure-semantics` (anonymize in
place), `dec-spec-approval` (owner: children's data and new product behaviour). Narrowed
by the owner for group chats alone: `dec-group-sessions-scope` (Q0, ADR-0072).

## User flow

The rules marked **(Q1)**, **(Q2)** or **(Q3)** are the proposed answer to that owner question.

1. **Create (Q1).** Only a teacher creates a group. They give a title (1 to 80 characters)
   and pick 1 to 20 students they **actively** teach, in any subject. A student shown as
   `guardian_required` today (under 18, no linked parent) cannot be picked, and the reason is
   shown. The teacher is the group's only teacher.
2. **Who may be in it with a child (Q3).** Under-18 and adult students are never in the same
   group. Add enforces it: a student is refused unless every current student member is in the
   same age group today (so a group already mixed by a birthday takes no new student, and the
   teacher can still remove one). `group_access` enforces it for a member who turns 18 while
   others are still under 18: that member keeps their seat and reads, but does not post while
   the group has any current under-18 student member. Members see each other's full names, as a
   teacher sees them today.
3. **Manage.** The teacher adds a student under the same rules and removes any student. A
   removed student loses the group entirely, history included. Their past messages stay in the
   thread under their name. Adding them again restores their seat. A student cannot leave on
   their own in this unit.
4. **Post and read.** A current student member posts while their link to the teacher is
   active, and reads only after it ends. An under-18 member with no linked parent reads only,
   and so does an adult member while the group has a current under-18 student member (Q3).
   The teacher posts while at least one current member is actively taught, and reads only
   after that. Bodies follow the direct-chat rules (plain text, 1 to 4,000 characters,
   throttled).
5. **Parents (Q2).** A linked parent of a current under-18 member reads the **whole** group,
   every member's messages included, and never posts. This is the direct-chat rule carried
   over. It means a parent reads other families' children. The thread tells every member when
   any parent can read it. From the child's 18th birthday that parent reads nothing.
6. **Unread and polling** work exactly as in direct chats: one read pointer per member, the
   other members' messages above it are unread, a parent has no pointer.

Errors (all carry `error_code`): 403 when the caller is not a teacher or not the group's
teacher; 404 for an unknown group **and** one the caller cannot read (no existence leak); 400
(`validation_error`, on `title` or `member_ids`) for an empty or long title, a student not
actively taught, a `guardian_required` student, a mixed age group, or more than 20 students.

## Data model delta

`messaging` migration `0002_group_chats`, additive only:

- `Chat.kind` gains `group`. This is a choices change and needs no column change.
- `Chat.counterpart` becomes nullable.
- `Chat.title`: `CharField(max_length=80, db_default="")`. The **database** default matters
  during blue-green: the old colour inserts direct chats without the column.
- A check constraint `chat_counterpart_iff_direct`: `group` has no counterpart, and every other
  kind has one. The existing `unique_direct_chat` stays: Postgres treats NULLs as distinct, so
  a teacher may own many groups.
- `ChatMembership.left_at`: nullable datetime. A removed member keeps their row with
  `left_at` set, so membership over time stays visible to moderation and retention. Re-adding
  clears it.

```
Chat (kind=group, teacher, counterpart=NULL, title) 1──* ChatMembership (user, left_at, last_read_message_id)
  └──* Message (author, body)        teacher has a membership row too
```

**Personal data (ADR-0023).** *What:* the group title, who is or was in it and when, and the
message bodies already covered. *Why:* teaching communication. *How long:* `dec-msg-retention`,
with the clock starting when the group has no actively taught member (`msg-retention` purges
it). *Who sees:* current members, linked parents of under-18 members (Q2), staff only through
`msg-moderation`'s audited reads. **Export** adds the title, and `left_at` per chat, to the
person's chats. **Erase** also sets `left_at` on the person's group seats. No new table, so
the registry entry `messaging.chats` covers it.

## API delta

All under `/api/v1/messaging/`.

- `POST groups/` `{title, member_ids}` returns 201 with a chat summary. Teacher only.
- `POST groups/<chat_id>/members/` `{user_id}` returns 201, or 200 if the user is already a
  current member. Group teacher only.
- `DELETE groups/<chat_id>/members/<user_id>/` returns 204. Group teacher only. The teacher's
  own seat cannot be removed (400).
- `GET chats/` and the existing message and read endpoints serve groups unchanged. The chat
  summary gains two fields: `title` (empty for direct chats) and `members` (a list of
  `{id, name}` for groups, `null` for direct chats). For a group, `counterpart` and `student`
  are `null`. `parent_visible` is true when any current member is under 18 and has a linked
  parent.
- The chat summary also gains `can_manage` (true only for a group's own teacher, false for
  every direct chat and every other viewer) and `age_group` (`minor` if any current student
  is under 18, else `adult`; `null` for a direct chat or a group with no student). Both are
  built, not in the first draft of this spec. `age_group` is read from the group's current
  seats, not from the viewer's contacts, so the members dialog can disable a candidate of the
  other age group even after a member's teaching link ended. The server stays the authority.
- `GET chats/contacts/` gains `age_group` (`minor` or `adult`) on a teacher's student
  contacts, `null` elsewhere, so the dialog can keep one age group (Q3) instead of failing on
  submit. A teacher is already told which students need a guardian, so this adds little.

## Frontend

The `messaging` feature and its lazy catalogue. No new route: `/messages` and
`/messages/$chatId` serve groups.

- **List.** A group row shows its title and member count. `chatTitle` returns the title for a
  group.
- **Thread.** Each message from someone else names its author, taken from `members`. A
  removed author shows as "Former member". A members disclosure in the header lists who is in
  the group. `ParentVisibleNotice` is reused, worded for a group.
- **Teacher only.** A "New group" action beside "New chat" opens a dialog with a title field
  and a checkbox list of the teacher's student contacts (a `fieldset` with a `legend`).
  Students who cannot be picked are disabled with the reason: no guardian, or the other age
  group once one student is ticked. A members dialog, opened from the group header, adds
  and removes students. Remove asks for confirmation.
- States: loading, empty (no eligible students), server errors chosen by `error_code` and
  shown in the field, success (the dialog closes on the new thread).
- WCAG 2.2 AA, RTL, 320px reflow, both themes, `en` and `ar` keys. Both dialogs load with the
  lazy messaging chunk. Initial JS stays within the unit's +3,000-byte allowance.
- Done means built, deployed to staging, and clicked through in the browser.

## Module boundaries

`messaging` owns everything. It calls `scheduling.services.active_assignments` and
`identity.services` (`get_users`, `get_parents_of_students`, `get_parent_user_ids`), the edges
ADR-0055 already permits. No new import contract and no new events.

Coordination with the units in flight:

- **`msg-moderation`** reports and unsends by message id and reads a reported **thread** by
  chat id. A group is one more `Chat`, so it works unchanged. Its spec must say that a staff
  read of a reported group shows every member's messages. Nothing here duplicates moderation.
- **`msg-notifications`** fans out to memberships whose `left_at` is null.
- **`msg-retention`** starts a group's clock from its last actively taught member.

## Rollout (expand, then use)

Release 1 ships the migration and the read path. The backend serves groups everywhere they
appear, and the dashboard renders a summary with a null `counterpart`. Nothing can create a
group yet, so neither colour ever sees one. Release 2, merged after release 1 is live on
staging, adds the three endpoints, the dialogs and the e2e flows. Its old colour is release 1,
which already reads groups.

## Out of scope

Classes, group sessions, group calls, per-class leaderboards; students creating groups or
leaving them; parents posting; co-teachers; renaming a group; attachments, mentions,
reactions; staff-created groups.

## Test plan

- `test_policy.py`: one table row per group role (teacher, current student, student whose link
  ended, minor without a parent, former member, parent of a minor member, parent of an adult
  member, outsider) by read and post.
- `test_access_matrix.py`: the same callers through the real endpoints on real rows, around an
  18th birthday.
- Services and API: every create, add and remove refusal above, with its `error_code`; a
  removed member gets 404; re-adding restores the seat; unread in a group counts others'
  messages; a parent's list shows the group as read-only.
- Model: the check constraint both ways; `title`'s database default (an insert that omits the
  column).
- Personal data: export carries the title and `left_at`; erase sets `left_at`.
- Dashboard unit tests for each component state above. Every regression test is
  mutation-checked.
- **e2e** (new `e2e/messaging-groups.spec.ts`): a teacher creates a group of two students, one
  student posts, and the other sees it, author named, after a reload; a student outside the
  group opening its URL is told it isn't available; a removed student loses it after a reload.
  Budget: 60 s. Seeds: a teacher who actively teaches two students in one age group, plus one
  outsider (new fixture accounts, allocated by the conductor).

## Owner answers (2026-11-22)

- **Q0. Scope.** Yes: `dec-group-sessions-scope` is reversed for **group chats alone**, in the
  shape above (one teacher owns a group of 1 to 20 students that teacher actively teaches; no
  class entity, no SFU, no group booking). Group sessions stay deferred. ADR-0072 amends
  ADR-0046 section 3 and is written before any code.
- **Q1. Who creates groups?** Teachers only, from students they actively teach.
- **Q2. Do parents see group chats?** Yes: a linked parent of an under-18 member reads the
  whole group, other families' children included, and never posts. The e2e suite includes the
  parent flow.
- **Q3. Who can be in a group with a child?** Under-18 and adult students are never in the
  same group. `group_access` and the add path both enforce it.

## Rollout of the work

Two stacked branches per repo: `feat/msg-group-chats` is release 1 (migration and read path) and
`feat/msg-group-chats-manage` is release 2 (create and manage), branched from release 1. The
conductor lands release 1, waits for it to be live on staging, then lands release 2.
