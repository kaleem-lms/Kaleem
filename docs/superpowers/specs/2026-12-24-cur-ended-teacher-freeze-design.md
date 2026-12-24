---
name: cur-ended-teacher-freeze
phase: v1 (wave 5, sec stream)
modules: [curriculum, content, messaging, scheduling, platform]
status: draft
created: 2026-12-24
closed: null
---

## Goal

When a teacher stops teaching a student, the student keeps the lessons and resources they were
given **as they were when the teaching ended**, and never sees a later edit. They also leave that
teacher's group chats, and can still read the messages up to then. A linked parent sees what the
child sees. Direct chats already turn read-only and do not change.

Owner decision, 2026-12-24. It amends `dec-cur-ownership` (option 1: students keep what they were
given) and ADR-0072 point 6 for one case: a seat that ends because the teaching ended. Recorded in
a new ADR (0083 at the time of writing; the conductor allots the number).

## When teaching ends

"Teaches" keeps its meaning (ADR-0049): an ACTIVE `TeacherAssignment` between the pair, **in any
subject**. Teaching ends when the pair's last active assignment ends.

| What happens | Teaching ends? |
| --- | --- |
| Staff change the teacher, or end the assignment (`matching._end_locked`) | yes, unless another subject still links the pair |
| The family or the teacher ends the weekly time (`booking.end_slot`) | no: the assignment stays active and a new time can be claimed |
| The student deletes their account | yes; their copies are erased with them |
| The teacher deletes their account | yes; see "Erasure" |
| Django admin | cannot end one (status is read-only). Deleting an assignment there is refused by this unit, as it already is for a room |

## User flow

1. Staff end the assignment or change the teacher. No new step or text for staff.
2. The student opens `/curriculum` and `/resources`: same lessons, same files, same links. They can
   still download, mark a lesson done or not done, and report a resource.
3. The former teacher edits, reorders, detaches, deletes. Nothing the student kept changes.
4. In `/messages`, the group stays in the student's list as read-only, with the messages up to the
   end. The notice says they left when their lessons with this teacher ended.

**The rule for each change after the end:**

| Change by the former teacher or staff | What the student sees |
| --- | --- |
| Course, unit or lesson title, text, order; delete of any of them | the copy |
| Resource title, description, category, link address | the copy |
| A file replaced (delete, then upload again: a stored file never changes) or a resource deleted | the copy, and the original file still downloads |
| Detach a resource from a lesson, attach another | the copy's resources |
| Withdraw ("unassign") | not possible: the teacher's calls already answer 404 for a student they do not teach |
| **Staff takedown** | the resource disappears from everyone, copies included; a restore brings it back to everyone |
| **The teacher starts teaching the student again** | copies stay frozen. The roster shows them as not assigned. Giving the same lesson or resource again replaces the copy with the live one, and a lesson's "done" date carries over |
| A new message, member or member change in the group | nothing. The teacher may add them back once teaching resumes; they then read the whole group, like any member |

## Design: a copy taken when the teaching ends

**The copy is taken in the transaction that ends the assignment.** Either the teaching ended and
the copy exists, or neither happened.

- `kaleem.platform.teaching` (the existing port) gains `register_link_ended(name, fn, *, order)`
  and `link_ended(teacher_id, student_id, *, ended_at)`. Scheduling calls it after ending an
  assignment, only when no active one is left. Handlers run in `order`, inside the caller's
  transaction (`link_ended` refuses to run outside one): curriculum 100, content 200,
  messaging 300. No module imports scheduling for this, and no import contract changes.
- **Why not the event bus:** it delivers after the commit and at least once. A teacher's edit or
  delete could land in between, and the version to keep would be gone.
- **Why not versions, or a copy at the first later edit:** every teacher write in two modules would
  have to remember the rule. One copy at one moment has one place to be right.
- **Locking.** Handlers lock the teacher's courses, then their resources, by id: the rows that
  assign, edit and delete lock today. An assign either lands first and is copied, or finds the link
  gone and answers 404. Curriculum runs before content so the order is always course, then resource.

**A live assignment row becomes a copy**: the `LessonAssignment` or `ResourceAssignment` row is
deleted and a kept row is written. So the rosters, the edit paths and the cascades need no new
condition, and the two sets never overlap.

### Data model delta

Additive only.

```
curriculum.KeptLesson            one lesson a student keeps
  student FK, teacher FK         by string, CASCADE
  lesson_id, course_id, unit_id  plain integers: the originals may be deleted
  subject FK PROTECT, course_title, unit_title, unit_position, position
  title, body, assigned_at, completed_at (null), kept_at
  unique (student, lesson_id)
      |
      +-< curriculum.KeptLessonResource   lesson FK CASCADE, resource_id, copy_id, position

content.KeptResource             one resource as it was
  resource FK PROTECT            kind and file come from here; neither ever changes
  student FK CASCADE
  title, description, category FK PROTECT (null), url
  assigned_at (null: held only through a lesson), kept_at
  unique (student, resource) where assigned_at is not null

messaging.ChatMembership         + reads_up_to_message_id (null)
```

`copy_id` is `content.KeptResource`'s id as a plain integer, the pattern of ADR-0074.
`reads_up_to_message_id` is null for a seat that is open or that the teacher ended (no access, as
today), and holds the last readable message id when the teaching ended it.

### Content

- **Copy what is held, removed resources included**, so a later restore reaches the copy too.
- **A resource with copies outlives its delete.** `delete_resource` already keeps a reported
  resource hidden (`deleted_at`, `hold_upload`). It now does the same while a copy exists. The row
  and file are destroyed when it is deleted, has no open report **and** has no copy. One helper
  holds that rule, used by delete, `staff_resolve`, and wherever a copy is dropped.
- **Takedown.** Every read, download and report of a copy leaves out a resource with a standing
  takedown, through one queryset (`reports.visible_copies`). Staff can remove, and restore, a
  resource its teacher has deleted while copies exist (today: 409). The teacher gets no notice in
  that one case: it is no longer in their library. The takedown is still in their data export.
- **Reports.** A holder of a copy can report it. The report stores the copy's title and address.
- New calls for curriculum, all owner- or copy-scoped and trusting their caller as today:
  `keep_resources`, `get_kept_resources`, `kept_resource_download_url`, `report_kept_resource`,
  `release_kept_resources`.

### Curriculum

`get_student_curriculum` returns live and kept lessons in the same shape, with the lesson's own id,
ordered by course, unit position and lesson position. If a student holds both kinds from one course
(taught again, part of it given again), the course and unit headings are the live ones. Completion,
download and report look for a live row, then a kept one.

### Messaging

At the end, for each of the teacher's groups where the student has an open seat: lock the chat,
set `left_at` to the end time and `reads_up_to_message_id` to the last message sent by then.

- **Former member:** `READ`, messages up to that id only, on every path (history, polling,
  attachment, report). The chat's title, the people who were in it when they left, and the time of
  the last message **they can read**. No read pointer (`unread_count` is null).
  They may still unsend their own message inside the usual 10 minutes.
- **Parent of a former member under 18:** the same, bounded the same way. If another child of
  theirs is still in the group, they read it whole, as today.
- **A member the teacher removed** still reads nothing (ADR-0072 point 6), also if the teaching
  ends later.
- `policy.group_access` stays the only place that decides, with two new facts. New-message notices
  and live updates already go to open seats only.

### Teaching that ended before this ships

A command, `freeze_ended_teaching`, calls the same port for every pair with an ended assignment and
no active one. Lessons and resources are copied as they stand when it runs: what they were on the
day was not recorded. Group seats end at the recorded end date, so messages are bounded exactly.
Idempotent; prints counts only. The conductor runs it once after the deploy, which also covers a
teaching link ended by the previous colour during the switch.

## API delta

No new route. Lesson and resource payloads are unchanged.

- `GET messaging/chats/`: `former` (boolean) is added. True when the
  caller reads this group only through a seat that ended with the teaching, their own or a child's.
- `GET content/staff/resource-reports/<id>/`: `resource.kept` (boolean) is added: a former student
  holds a copy, so a deleted resource can still be removed.

## Frontend

- `/curriculum`, `/resources` (student, parent): no change.
- `/messages/$chatId`: `ReadOnlyNotice` gains two texts for `former`, one for the student and one
  for the parent. An API without the field reads as `false`.
- Teacher's delete dialogs (resource, lesson, unit, course): "Students it is assigned to lose it
  too" becomes "Students you teach now lose it too. A student you no longer teach keeps their copy."
- Staff report review: Remove is offered for a deleted resource when `kept` is true.
- English and Arabic together; Arabic is a draft for `hg-arabic-review`.
- Done = built, deployed to staging, checked in the browser.

## Personal data (ADR-0023)

- **What:** the teacher's text and files as a student held them, the student's done date, and how
  far a former group member may read. For a child account this is children's data. No new kind of
  data: what the student already held stops changing.
- **Why:** the student keeps what they studied from.
- **How long:** until the student's or the teacher's account is erased, or the teacher gives the
  same item again. Messages keep their own clock (`dec-msg-retention`).
- **Who sees it:** the student and their linked parents. The former teacher is not shown who
  holds a copy. Not in the Django admin. Staff only through a report, as now.
- **Storage:** a deleted file kept for a former student counts on the teacher's held allowance,
  not their quota.

**Export.** Student: kept lessons and resources in the shapes their hooks use today (titles and
dates; no text, address or key). Teacher: the kept copies of their material (titles, text, address,
file name, date), never who holds them.

**Erasure.** Student: their copies go, then any resource only they were keeping. **Teacher: their
material is erased, and every copy with it.** That is the rule approved on 2026-10-25 and
2026-12-14, and it stays: the freeze protects a student from later edits, it does not override the
teacher's right to erasure. The groups of an erased teacher end for their students like any other.

## Module boundaries

Scheduling announces the end through the platform port. Curriculum, content and messaging each
handle it in their own `services`, registered from `ready()`. Curriculum calls `content.services`
(ADR-0049). No new event, edge or contract change.

## Out of scope

- A "from your former teacher" label on kept lessons and resources, and any new notice.
- Letting a student or parent delete a copy.
- Direct chats, session reports, ratings.
- Lesson text takedown (there is none for live lessons either).

## Test plan

Backend, each regression test mutation-checked:

- **Ends:** every row of "When teaching ends", including the pair with two subjects.
- **Freeze:** every row of the change table, for the student and the parent.
- **Takedown:** before and after the end, on a live and a deleted resource, and the restore.
- **File life:** kept while a copy exists, destroyed with the last one, in each order with an open
  report.
- **Again:** taught again, given again, ended again: the second copy is the newer version and an
  older copy of another lesson is untouched.
- **Group:** policy table, bounded history on every path, parent cases, removed-by-teacher, re-add.
- **Race:** two connections, an assign against an end: copied or refused, never left live.
- **Data rights:** the registry contract for each new model, both erasures.
- **Command:** idempotent; the message bound is the recorded end date.
- **Access:** `backend/tests/test_object_access_matrix.py`, as listed in the plan.

**e2e (D3), 2 flows, about 30 s**, `dashboard/e2e/teaching-end.spec.ts`:

1. Staff end the teaching; the teacher rewrites the lesson and deletes its file; the student, after
   a reload, reads the old text and downloads the same bytes, and the group is read-only with its
   earlier message and the new notice.
2. The linked parent sees the same lesson and group.

Not covered by e2e: takedown of a copy, taught again, the race, erasure, the command (backend
tests); a real bucket (CI stores on local disk); any browser but Chromium.

## Open questions

None. The owner answered the product question on 2026-12-24.
