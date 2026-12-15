---
name: cur-assignment-notifications
phase: v1 (wave 5, curriculum stream)
modules: [curriculum, content, notifications (producer only), dashboard (e2e only)]
status: approved
created: 2026-12-15
closed: null
---

## Goal

When a teacher gives lessons or a resource to students, each student who received
something new is told once, in the bell and by email, and each of their linked parents gets
one email. One notice per recipient per assign call ("one per bulk"), never one per lesson.
No notice names a person, a lesson, a resource or a subject. This unit adds four notice
kinds and calls `notify()` from the two existing assign services. It adds no endpoint, no
model and no screen.

What exists (backend `origin/main` 48687e5, dashboard `origin/main`):

- `curriculum.services.assign_lessons(teacher_id, course_id, *, lesson_ids, student_ids)`
  (`cur-lesson-assignment`): locks the course row, checks every target, then
  `LessonAssignment.objects.bulk_create(..., ignore_conflicts=True)`. Up to 100 lessons x
  50 students per call.
- `content.services.assign_resource(teacher_id, resource_id, *, student_ids)`
  (`cur-resource-assignment`): locks the resource row, checks the students, then
  `ResourceAssignment.objects.bulk_create(..., ignore_conflicts=True)`. Up to 50 students.
- `notifications.services.register_kind` and `notify()` (`ntf-core`, ADR-0059), the bell
  (`ntf-inapp-feed`), the email adapter and its generic body "Open kaleem to see the
  details." (`ntf-email-foundation`), per-kind switches on `/account` (`ntf-preferences`).
  The bell and the switches read each kind's title from the server, so a new kind needs no
  dashboard change.
- `identity.services.get_parent_user_ids(student_id)`.
- Both `curriculum` and `content` are already notifications producers in import-linter
  (ADR-0059): no contract changes.
- Students and parents read lessons at `/curriculum` and resources at `/resources`; a
  parent picks the child on the page.

**Decision basis.**

- `dec-cur-notify-recipients`: **option 1, answered by the owner on 2026-12-15** ("Student
  in-app and email, parents email, one per bulk"): the student gets a bell item and an
  email, each linked parent gets an email only and no bell item, and withdrawing sends
  nothing.
- `D-ntf-pii-in-emails`: no names (owner, 2026-11-22, with `ntf-booking-notifications`).
  Here that also means no lesson, course, resource or subject title: params are `int` and
  `datetime` only, and these kinds take none.
- `D-ntf-mandatory-kinds`: only security, payment and cancellation are locked, so all four
  kinds can be switched off.
- `D-ntf-parent-recipients` (every linked parent, settled with `ntf-booking-notifications`)
  is followed; option 1 narrows the parent's channel to email.
- `dec-spec-approval`: owner approval, because this is new user-facing behaviour and many
  recipients are children.

## User flow

**Teacher** assigns, as today, from the course builder's Assign dialog or a resource's
Assign dialog. Nothing on the teacher's screen changes, and the teacher is never notified.

**Student** who got at least one lesson or resource they did not already hold in that call:

1. One bell item: "New lessons were shared with you" (link `/curriculum`) or "A resource
   was shared with you" (link `/resources`).
2. One email with the same subject, the generic body and an "Open kaleem" button to the
   same link.

**Parent** of each such student: one email, "New lessons were shared with your child"
(`/curriculum`) or "A resource was shared with your child" (`/resources`). No bell item
(option 1). A parent of two children who both receive something in the same call gets one
email, not two.

**Nothing is sent when:**

- every pair in the call already existed (re-saving the dialog unchanged, or a retry);
- the call is refused (unknown course or resource, untaught student, bad list): it writes
  nothing and rolls back, so `notify()` writes nothing;
- lessons or resources are withdrawn, or a lesson's contents or attached resources change.

Withdrawing and later assigning again makes new rows, so it notifies again. A person who
switched a kind off on `/account` gets nothing on that channel (`ntf-preferences`). An
account that is not active (a child not yet activated) gets the bell item; its email
delivery ends `recipient_inactive`, as for every kind.

## Data model delta

None. Kinds live in the Python registry; notices are `notifications.Notification` rows
written by `notify()`. No migration.

| Kind | Recipient | Channels | Title | Link |
| --- | --- | --- | --- | --- |
| `curriculum.lessons_assigned` | student | in-app, email | New lessons were shared with you | `/curriculum` |
| `curriculum.child_lessons_assigned` | each linked parent | email | New lessons were shared with your child | `/curriculum` |
| `content.resource_assigned` | student | in-app, email | A resource was shared with you | `/resources` |
| `content.child_resource_assigned` | each linked parent | email | A resource was shared with your child | `/resources` |

All four: not mandatory, no params, the generic email body (no per-kind template, so no
body copy to translate). Titles use `pgettext_lazy("notification", ...)`.

**Dedupe key**, the same for every recipient of one call: `lesson-assignment:<id>` or
`resource-assignment:<id>`, where `<id>` is the lowest id among the assignment rows that
call created. That id belongs to exactly one call, so a call is one notice per recipient
and kind, and no later call can collide with it.

**Which rows are new.** `bulk_create(ignore_conflicts=True)` returns no ids on
PostgreSQL. Under the lock the service already holds, it reads the ids of the target
pairs that exist before the insert, inserts, then reads the target rows whose id is not in
that set. Their `student_id`s are the students to tell. The lock serializes every assign
of the same course or resource, so no other call can create one of these pairs in between.

**Recipients.** Students: the distinct students with a new row. Parents: the union of
`get_parent_user_ids` over those students. The assigning teacher is removed from both
lists (a teacher who is also a parent of the student is not told about their own action).

**ADR-0023:**

- **What:** for each recipient, that a lesson or resource notice was sent, when, its link
  (`/curriculum` or `/resources`), read state and the email outcome. No title, no name, no
  address. For a child student or a parent of one, this is children's data.
- **Why:** to tell the student and their family there is new material to open.
- **How long:** 90 days from creation, read or not (`notifications` retention).
- **Who sees it:** the recipient only. A parent's email does not say which child; the page
  it opens has the child picker (the cost `D-ntf-pii-in-emails` accepted).

Export and erase are the existing `notifications.records` hooks; nothing new.

**Expand/contract.** No schema, no task, no beat entry. The previous colour registers none
of these kinds and never sends them. During the blue-green window a new-kind email that
the previous colour's worker picks up ends `unknown_kind` (the adapter's existing terminal
code); the in-app row is kept and shows once the new colour serves the feed. Accepted, as
for every earlier producer.

## API delta

None. The assign endpoints keep their request and response shapes; the notices are a side
effect inside their transaction.

## Frontend

No dashboard source change: the bell and the preference switches render server titles.
The four kinds appear on `/account` under Notifications (the two parent kinds with an Email
switch only), as every registered kind does today.

The dashboard repo gets the e2e flow only (below).

## Module boundaries

- `curriculum`: new `kaleem/curriculum/notices.py` (kind keys, `register_kinds()`, one
  `notify_lessons_assigned(teacher_id, new_rows)` helper), registered from
  `CurriculumConfig.ready()`. `assign_lessons` calls the helper inside its transaction.
- `content`: new `kaleem/content/notices.py`, the same shape for resources, registered from
  `ContentConfig.ready()`, called from `assign_resource`.
- Both call `notifications.services` and `identity.services` only. **No import-linter
  change**, no event, no ADR (`needs_adr`: covered by ADR-0059).
- Shared files: `kaleem/curriculum/services.py` and `kaleem/content/services.py`; only the
  body of `assign_lessons` and `assign_resource` changes.
- e2e fixture: three accounts in `seed_e2e` (identity) and a new
  `seed_e2e_assignment_notices` in `scheduling` (the teaching link is scheduling's, as for
  `seed_e2e_booking_notices`), plus one manifest line.

Docs: `docs/architecture/notifications.md` (Producers: the four kinds), `curriculum.md`
and `content.md` (one line each on the notice).

## Out of scope

- Notices on withdraw, on lesson edits, on resources attached to a held lesson
  (`cur-lesson-resources`), and any count or title in the notice.
- A parent bell item (option 1; a later owner change is one channel set per kind).
- Push (no kind here lists it).
- Per-kind email bodies. The generic body is enough for a notice that carries nothing.
- `hg-arabic-review` (the four Arabic titles are drafts) and `hg-mail-client-render`: both
  deferred to the final pass and owed, neither blocks the build.

## Test plan

Backend, written first:

- Lessons (`kaleem/curriculum/tests/test_assignment_notices.py`): one call of 3 lessons x 2
  students writes exactly one `curriculum.lessons_assigned` per student and one parent
  email notice per linked parent; a parent of both students gets one; a repeat of the
  same call writes nothing; a call that adds one new lesson to a student who held the rest
  notifies only that student; withdraw then reassign notifies again; a refused call
  (untaught student, lesson outside the course) writes no notice; the teacher is not
  notified, including when they are the student's parent; the parent's notice is in
  no feed and the student's is in theirs; a rollback after the assign (an exception raised in the same
  atomic block) leaves no notice and dispatches no email (`django_capture_on_commit_callbacks`).
- Resources (`kaleem/content/tests/test_resource_assignment_notices.py`): the same cases
  for `assign_resource`.
- Kinds: all four registered with the channels, titles, `mandatory=False` and no params in
  the table; the rendered email (subject, link, both languages) carries no student,
  parent or teacher name and no lesson or resource title.
- The `seed_e2e_assignment_notices` command: converges, teaching link present, parent
  linked, course with one lesson and none assigned.

Each regression test is mutation-checked: removing the `notify` call, or notifying every
target instead of the new rows, must turn it red.

**e2e** (`dashboard/e2e/assignment-notices.spec.ts`, one serial flow, ~20 s, budget 60 s):
the dedicated teacher assigns the seeded lesson and a link resource to the dedicated
student through the API with real CSRF; the student signs in, and after a reload the bell
holds one more "New lessons were shared with you" item linking to `/curriculum` and one
more "A resource was shared with you" linking to `/resources` than before the assign
(counted, so an earlier run's rows on a reused database cannot satisfy it), and following
the lessons item opens "Your lessons"; the parent's mailpit inbox holds "New lessons were
shared with your child" with a `/curriculum` link and none of the three names; the parent's
bell has no item with either parent title. **Not covered by e2e:** the resource parent
email (same path, backend tests), Arabic in an inbox, a real mail client, Safari/iOS.

## Open questions

None. The owner approved this spec on 2026-12-15 and confirmed `dec-cur-notify-recipients`
option 1 (parents get email only, no bell item). `hg-arabic-review` and
`hg-mail-client-render` are owed in the final pass.
