---
number: 0072
title: Group chats are unparked, owned by one teacher, with no class entity
status: accepted
date: 2026-11-22
decided: by the owner on 2026-11-22 (spec approval for msg-group-chats, answers Q0 to Q3)
approval: approved by the owner on 2026-11-22
amends: ADR-0046 section 3 (group chats only; group sessions stay deferred)
amended_by: ADR-0083 (point 6: a seat that ends because the teaching ended)
related: ADR-0034 (group sessions deferred), ADR-0050 (chat transport), ADR-0055 (messaging reads scheduling), ADR-0023 (personal data)
---

## Context

ADR-0046 section 3 recorded `dec-group-sessions-scope` as "stay deferred" and parked group
chats with it, on the reasoning that a group chat belongs to a class and there is no class
entity. ADR-0034's route for group sessions (an SFU spike, a class entity, group booking) is
long, and none of it exists as a unit.

The product need behind group chats is smaller than that route. A teacher who teaches several
students one-on-one (a Quran circle, a tafsir cohort) wants one thread to write to all of them.
That needs no shared class, no group video and no group booking: only a thread whose members
are students the teacher already teaches.

## Decision

1. **Group chats are unparked, for chats alone.** `dec-group-sessions-scope` is reversed for
   group chats and for nothing else. Group sessions, group calls, a class entity, group booking
   and per-class leaderboards stay deferred under ADR-0034 and ADR-0046 section 3.
2. **A group is owned by one teacher.** It holds 1 to 20 students that teacher actively teaches
   (any subject). It is the same `Chat`, `ChatMembership` and `Message` tables as a direct chat,
   with a third `kind`, a `title` and a membership end date (`left_at`). No class entity is
   introduced and none is implied: the group is not a course, a roster or a lesson.
3. **Only teachers create groups** (Q1). Staff do not, and students cannot create or leave one.
4. **A linked parent of an under-18 member reads the whole group** (Q2), other families'
   children included, and never posts. This is `dec-safeguarding-under-18` option 1 carried
   over from direct chats. Every member is told in the thread when any parent can read it. From
   a child's 18th birthday that parent reads nothing.
5. **Under-18 and adult students are never in the same group** (Q3). Adding a student is
   refused unless every current student member is in the same age group today. Access also
   enforces it: a member who turns 18 while others are still under 18 keeps their seat and
   reads, and does not post while the group has a current under-18 student member.
6. **Removal ends access.** A removed member keeps their `ChatMembership` row with `left_at`
   set, so membership over time stays visible to moderation and retention, and loses the
   group entirely, history included. Their past messages stay in the thread under their name.

Rollout is expand then use: the migration and read path ship first, and the create and manage
endpoints ship one release later, so no group can exist before every colour reads one.

## Alternatives considered

- **Keep group chats parked until classes exist** (ADR-0046's position). Rejected by the owner:
  the class entity, SFU spike and group booking are unrelated to what a teacher needs to write
  to their own students.
- **A separate `GroupChat` table.** Rejected: the same membership, unread, polling, retention,
  erase and moderation machinery would be duplicated. A `kind` and three columns reuse all of it.
- **Let students and staff create groups.** Not chosen (Q1): the teacher is the only person the
  assignment data lets us verify as teaching every member.
- **Parents see only their own child's messages** (a filtered thread). Not chosen (Q2): more
  work, and it breaks the direct-chat rule that a parent reads what their child's thread says.
- **Allow mixed age groups.** Not chosen (Q3): safeguarding.

## Consequences

- ADR-0046 section 3 is narrowed: its group-chats bullet no longer holds. Its group-sessions and
  per-class-leaderboard parts are unchanged.
- A parent reads other families' children in a group. Every member is told. This is a
  deliberate, owner-accepted exposure, and the thread notice is the control.
- A group is one more `Chat`, so `msg-moderation` (reports by message id, staff reads by chat
  id) and `msg-notifications` (fan-out to memberships whose `left_at` is null) work on it
  without a new path, and `msg-retention` starts a group's clock from its last actively taught
  member.
- No new import contract and no new event: `messaging` already calls `scheduling.services` and
  `identity.services` (ADR-0055).
- If classes ever arrive, a group chat may be attached to one by a later ADR. This one does not
  prejudge it.
