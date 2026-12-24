---
number: 0086
title: When teaching ends, the student keeps a copy taken at that moment
status: accepted
date: 2026-12-24
decided: the rule by the owner on 2026-12-24; the design in the unit's spec, approved by the conductor
approval: owner answer of 2026-12-24 (product rule); spec approval by the conductor
amends: ADR-0072 point 6 (a seat that ends because the teaching ended), and the programme decision dec-cur-ownership (option 1, students keep what they were given)
extends: ADR-0049 (the teaching-link port)
related: ADR-0063 (domain event bus), ADR-0023 (personal data), ADR-0074 (plain ids across modules)
---

## Context

`dec-cur-ownership` lets a student keep what a former teacher gave them. ADR-0072 point 6 makes
a removed group member lose the group, history included. The owner decided on 2026-12-24 what
happens when a teacher stops teaching a student: the student keeps the lessons and files they
were given **as they were on that day** and never sees a later edit; they leave that teacher's
group chats and can still read the messages up to then.

"Teaches" keeps its ADR-0049 meaning: an active assignment between the pair, in any subject.
Teaching ends when the pair's last active assignment ends.

## Decision

1. **A copy is taken in the transaction that ends the assignment.** Either the teaching ended and
   the copy exists, or neither happened. A live `LessonAssignment` or `ResourceAssignment` row is
   deleted and a kept row is written (`curriculum.KeptLesson`, `KeptLessonResource`,
   `content.KeptResource`), so rosters, edit paths and cascades need no new condition.
2. **The teaching port announces the end.** `kaleem.platform.teaching` gains
   `register_link_ended(name, fn, *, order)` and `link_ended(teacher_id, student_id, ended_at=)`.
   Scheduling calls it when the pair's last active assignment ends, including on either account's
   erasure. Handlers run in order inside the caller's transaction: curriculum, content,
   messaging. No module imports scheduling for this and no import contract changes.
3. **Why not the domain event bus:** it delivers after the commit and at least once, and the
   teacher could edit or delete in between.
4. **Why not versions, or a copy at the first later edit:** every teacher write in two modules
   would have to remember the rule. One copy at one moment has one place to be right.
5. **A deleted file outlives the delete while a copy exists**, on the teacher's held allowance,
   and is destroyed with the last copy (and no open report). A staff takedown still hides it from
   everyone, copies included, and staff can remove a deleted resource while a copy exists.
6. **A group seat that ends this way still reads**, up to the last message sent by then
   (`ChatMembership.reads_up_to_message_id`), for the member and, while they are under 18, a
   linked parent. They do not post. A seat the teacher removes still reads nothing (ADR-0072
   point 6 is otherwise unchanged). Direct chats are unchanged: they were already read-only.
7. **A teacher's erasure still erases every copy of their material.** The freeze protects a
   student from later edits; it does not override the right to erasure
   (decisions of 2026-10-25 and 2026-12-14).
8. **Teaching that ended before this shipped** is frozen by `manage.py freeze_ended_teaching`,
   run once after the release. Lessons and files are copied as they stand then; group seats end
   at the recorded end date.

Being taught again changes nothing kept. Giving the same lesson or resource again replaces the
copy with the live one, and a lesson's done date carries over.

## Alternatives considered

- **A handler on the event bus.** Rejected (point 3).
- **Versioned lessons and resources.** Rejected: a large change to every write path for a need
  that arises at one moment.
- **A flag on the live assignment row that freezes reads.** Rejected: the originals can be edited
  or deleted, so the words still have to be copied somewhere.
- **Keep the copies after the teacher is erased.** Rejected (point 7).

## Consequences

- A failing handler stops the assignment from ending. Intended: staff see an error and nothing
  changed.
- Three new tables and one nullable column, additive, in one release. An old-colour request after
  a new-colour end does not see kept rows until it is drained; an old-colour end is caught by the
  command. Rolling back after a link has ended hides the kept rows from the old code until roll
  forward; the rows stay.
- Django admin can no longer delete a `TeacherAssignment`: deleting one would end the teaching
  with nothing told. So a user who has a teacher assignment, active or ended, can no longer be
  deleted from Django admin either; accounts end through the erasure path.
