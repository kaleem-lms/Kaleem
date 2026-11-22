---
name: cur-lesson-completion
phase: v1 (wave 4, curriculum stream)
modules: [curriculum, dashboard (curriculum)]
status: approved
created: 2026-11-22
closed: null
---

## Goal

A student marks a lesson they hold as done, and can undo it. Their teacher sees each
current student's progress through a course. A parent sees their child's progress and
cannot change it. This builds on `LessonAssignment` from cur-lesson-assignment. Points for
completed lessons are not part of this unit: `eng-more-sources` adds the event and the
points rule (see Q2).

What exists (backend `origin/main` 86140c5, dashboard `origin/main` c7bce31, meta
`origin/master` 1c4d492):

- `LessonAssignment(lesson, student, created_at)`, unique on the pair (`curriculum/0005`).
  Withdrawing a lesson hard-deletes the row.
- `get_student_curriculum(student_id)` behind `GET students/<id>/lessons/`. The student
  and their linked parents can read it. The roster behind `GET courses/<id>/assignments/`
  lists the teacher's current students (`kaleem.platform.teaching`) and the
  `{lesson, student}` pairs.
- `StudentLessons` on `/curriculum` (student and parent, read-only) and the builder at
  `/curriculum/$courseId` (teacher), both in the lazily loaded curriculum chunk and
  `curriculum` catalogue.
- The `curriculum.lesson_assignments` export and erase hooks (ADR-0048).

**Decision basis.** dec-cur-parent-visibility: resolved, option 1 (read-only), so a parent
never marks anything. dec-cur-ownership option 1: a student keeps their lessons after a
teacher change. dec-eng-audience-points: students only. The owner's standing rule for the
ledger: points are never reversed. **Q1 to Q3 below were answered by the owner on
2026-11-22, as recommended.**

## User flow

**Student**, on `/curriculum`:

1. Each lesson in "Your lessons" has a **Done** toggle next to its title. Pressing it marks
   the lesson done. Pressing it again undoes that.
2. Each course shows "2 of 3 lessons done".
3. Marking a lesson that is already done keeps the first date. Undoing a lesson that is not
   done changes nothing. Both answer as successes.
4. After a teacher change the student can still mark and undo, because they still hold the
   lessons.

**Parent**, on `/curriculum` for a child: the same page shows "Done" on finished lessons
and the per-course count. It has no toggle.

**Teacher**, on `/curriculum/$courseId`: a new **Student progress** section sits below the
units. It lists each current student by name with "1 of 3 lessons done". Each row opens to
show the student's lessons in this course, each marked "Done on 22 Nov 2026" or "Not done
yet". A student who holds no lessons in this course shows "No lessons from this course
yet". With no students, the section reads "No students yet". A former student is not
listed, as in the assign dialog.

**What changes the record:**

- Editing a lesson's title or text leaves it done.
- Withdrawing a lesson, deleting it (or its unit or course), or erasing the student removes
  the record of it being done. If the lesson is assigned again later, it starts as not done
  (Q3).

**Errors:**

- Marking or undoing a lesson the caller does not hold, which includes a parent acting on a
  child's lesson and an id that does not exist: 404 "Lesson not found.", the same in every
  case.
- No CSRF token: 403, as for every other write.

## Data model delta

Migration `curriculum/0006_lessonassignment_completed_at` (the conductor renumbers at
freshness).

```mermaid
erDiagram
    Lesson ||--o{ LessonAssignment : "is assigned as"
    User ||--o{ LessonAssignment : holds
    LessonAssignment {
        datetime created_at
        datetime completed_at "new, nullable"
    }
```

- `LessonAssignment.completed_at`: `DateTimeField(null=True, blank=True)`. Null means
  not done. Undo sets it back to null. There is no history of marks and undos: the row
  holds only the current state. There is no new table and no logic on the model (rule 4).

**ADR-0023:**

- **What:** whether and when a student finished each lesson they hold, linked to their
  user id. For a child account this is children's data.
- **Why:** so the student can track their own work, and the teacher and parent can see it.
- **How long:** as long as the assignment row. It goes when the lesson is withdrawn or
  deleted, the teacher's courses are erased, or the student is erased. This is the
  assignment's own retention, with no new rule.
- **Who sees it:** the student; their linked parents, read-only; the owning teacher, only
  while they teach that student. Not in the Django admin (dec-admin-surface).

Registry (ADR-0048): the existing `curriculum.lesson_assignments` export adds
`completed_at` to each row (null when not done). Erase already deletes the student's rows.
No new hook pair is needed and the model list is unchanged.

**Expand/contract:** one nullable column, added and never backfilled. The old colour's
writes leave it null, and its reads ignore it. The previous dashboard bundle ignores the
extra response field and never calls the new route.

## API delta

All under `/api/v1/curriculum/` (ADR-0029), session auth and CSRF.

| Method | Path | Body | Result |
| --- | --- | --- | --- |
| PUT | `lessons/<id>/completion/` | none | 200 `{lesson, completed_at}` |
| DELETE | `lessons/<id>/completion/` | none | 204 |
| GET | `students/<user id>/lessons/` | | each lesson gains `completed_at` |
| GET/POST | `courses/<id>/assignments/` (+ `withdraw/`) | | each pair gains `completed_at` |

- The caller is the student: the route acts only on `request.user`'s own assignment row.
  It needs no profile check, because holding the row is the right to mark it.
- Dates are ISO 8601 UTC, or null.
- The new services, by id per the module's convention:
  - `complete_lesson(student_id, lesson_id) -> datetime` sets `completed_at` only where it
    is null, as one `UPDATE`, so two concurrent marks keep the first date. It raises
    `NotFoundError` when the row is absent.
  - `undo_lesson_completion(student_id, lesson_id) -> None` raises `NotFoundError` in the
    same way.
- Both are single-row updates, so they take no course lock. If a withdrawal wins a race,
  the update finds no row and the caller gets the 404.

**Engagement's read.** Engagement may import only identity (`pyproject.toml`'s "engagement
imports no business modules except identity"). It learns about curriculum the way it
learns about sessions: through the event bus (ADR-0063), in `eng-more-sources`. A
cross-module read service would need that contract widened and an ADR, which this unit
does not do. The HTTP reads above are the read API this unit ships.

## Frontend

- `StudentLessons`: each lesson row gets a toggle `Button` placed beside the
  `<details>`/`<summary>`, never inside it. Its visible label is always "Done". Its
  accessible name is "Done: <lesson title>" and its state is in `aria-pressed`, one stable
  name per control as C6 set. The row shows a check icon when the lesson is done. The
  target is at least 44 px. The toggle only renders when `mine`. A parent gets a static
  "Done" text instead. The course card shows "{{done}} of {{total}} lessons done".
- `CourseProgress` (new, `src/features/curriculum/components/`) goes in `CourseBuilder`
  under an `h2` "Student progress". It reads `useCourseAssignments(courseId)` (already
  cached by the assign dialog) and the course tree the builder already holds. It has
  loading, empty, error-with-retry and success states. Dates use the viewer's locale.
- Hooks in `queries.ts`: `useCompleteLesson(studentId)` and `useUndoLessonCompletion(studentId)`.
  Each calls `curriculumApi` and then invalidates `studentLessonsQueryKey(studentId)`.
  The toggle is disabled while a request is in flight. A 404 refetches, because the lesson
  was withdrawn under the student.
- Types: `RosterAssignment` and the student's lessons gain `completed_at: string | null`.
  A `StudentLesson` type stops the lessons view from reusing the builder's `Lesson`.
- Copy: new keys in the lazily loaded `curriculum` catalogue only (en and ar). Arabic goes
  to hg-arabic-review. Nothing is added to the entry chunk, so the expected change to
  initial JS is 0 bytes against the +3,000 byte allowance.
- Styles come from tokens only and use logical properties. The work must hold up in both
  themes, Arabic RTL and 320 px reflow, and meet WCAG 2.2 AA.

## Module boundaries

Owner: `curriculum`. Nothing new is called: it uses the same `teaching` port and
`identity.services` calls as today. There are **no import-contract changes and no events**
in this unit. `eng-more-sources` adds `curriculum.lesson_completed` and its points rule
after the owner answers Q2.

Docs: `docs/architecture/curriculum.md` gains the column, the two services, the route and
the visibility rule.

## Out of scope

- Points, badges or any event for a completed lesson (`eng-more-sources`, Q2).
- A teacher or parent marking a lesson done (Q1).
- A history of marks and undos, due dates, notifications to the teacher.
- Progress for former students, staff views, analytics panels (`ana-*`).
- Course-level "complete" as its own state. It is derived from the lessons.

## Test plan

Backend (pytest, written first):

- Model and migration: `completed_at` is nullable and defaults to null. `0006` depends on
  `0005`.
- Services:
  - mark sets the date and a second mark keeps the first;
  - undo clears it and a second undo is a no-op;
  - both raise `NotFoundError` for a lesson not held, a classmate's lesson and an unknown
    id, writing nothing;
  - a student still marks after the teaching link ends;
  - withdrawing and reassigning starts not done;
  - `get_student_curriculum` and the roster carry `completed_at`, and the curriculum read
    keeps its constant query count.
- API:
  - CSRF is enforced on PUT and DELETE;
  - a parent gets 404 on their child's lesson, the same body as an unknown id;
  - the 404 is answered in Arabic;
  - the response keys are exact;
  - GET on the completion route is 405.
- Registry: `assert_hooks_honour_contract("curriculum.lesson_assignments", ...)` still
  holds, and the export carries `completed_at`.

Dashboard (vitest):

- the toggle's name and `aria-pressed` both ways, and the request each press sends;
- disabled while pending, and a 404 refetches;
- the parent view has no toggle and shows "Done";
- the course count;
- `CourseProgress`'s four states, its counts, and "No lessons from this course yet";
- an axe pass on both components.

e2e (`e2e/curriculum-completion.spec.ts`, serial, budget 40 s, accounts `teacher`,
`booked`, `guardian`). It runs after `curriculum-assignment.spec.ts` (CI uses one
worker), which leaves `booked` holding nothing:

1. The teacher assigns "Lesson A". As `booked`, Done on Lesson A, then a reload: it is
   pressed and the course reads "1 of 1 lessons done".
2. **The unit's required flow:** the teacher, after a reload of the course, sees E2E
   Booked Student at "1 of 1 lessons done" and "Done on …" for Lesson A.
3. As `guardian`: Lesson A shows "Done", and the page has no Done toggle.
4. As `booked`: undo, then a reload, and it is not pressed (negative control). The
   teacher then withdraws Lesson A, which restores the seed state.

The D3 table gains a `curriculum — completion` row at ship.

## Questions and the owner's answers (2026-11-22)

The owner approved this spec and all three questions as recommended.

1. **Who may mark a lesson done?** *Answered: the student only.* The teacher sees
   progress and a parent sees it read-only (dec-cur-parent-visibility). The alternative is
   to let the teacher mark it too, for example after reading it together on a call. That
   adds a second writer, plus a rule for which one wins.
2. **Does finishing a curriculum lesson earn points?** *Answered: yes, decided and built
   in `eng-more-sources`, not here: once per student per lesson, ever.* Because points are
   never reversed, undoing does not take them back. Marking again, or a withdraw and
   reassign, must not earn twice. Without that key a student could farm points with Done,
   undo, Done. The alternative is no points for curriculum lessons, only for delivered
   sessions.
3. **Withdrawing a done lesson forgets that it was done.** *Answered: accepted; no new table.*
   Withdrawal is a hard delete today, and a lesson assigned again starts fresh. The
   alternative is to keep completion in its own table that survives withdrawal. That means
   a new table, its own retention and its own erase hook.

Approval: the owner approved this spec on 2026-11-22 (children's data, new product behaviour;
dec-spec-approval). The Arabic copy goes to hg-arabic-review, which holds closure, not
merge.
