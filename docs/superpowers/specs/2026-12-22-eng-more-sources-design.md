---
name: eng-more-sources
phase: v1 (wave 7, engagement stream)
modules: [engagement, curriculum]
status: approved
created: 2026-12-22
closed: null
---

## Goal

A student who marks a curriculum lesson done earns points for it, once per lesson, for good.
A student who keeps a weekly streak going earns points for each week that continues it. Today
only a delivered (live) lesson earns points. The unit also ships the two badges that were
approved with the badge catalogue and held back for it: "First Course Lesson" and "Ten Course
Lessons".

**Already decided:**

- Students only (`dec-eng-audience-points`).
- A curriculum lesson earns once per student per lesson and is never reversed
  (`cur-lesson-completion` Q2, 2026-11-22).
- The wording and rules of badge rows 13 and 14 (`eng-badges`, 2026-12-16).

**Approved by the owner on 2026-12-22**, with three answers (see the end): 2 points per
curriculum lesson; the leaderboard counts live lessons only; and weekly streaks also earn
points, 5 for each week that continues a streak.

Code read: backend `origin/main` 39f916d, dashboard `origin/main` 706100f, meta
`origin/master` 68c18ce, and the unmerged `feat/eng-dashboard-ui`.

## User flow

1. A student presses **Done** on a lesson they hold. Nothing on that screen changes.
2. Curriculum publishes `curriculum.lesson_completed` in the same transaction as the mark.
   After the commit, the worker runs engagement's handler, which writes one ledger line worth
   2 points (Q1) and evaluates the student's badges.
3. The points, the level and the badges show wherever `eng-dashboard-ui` already shows them:
   the student's Home and `/achievements`, and the linked parent's view.

| Case | Result |
| --- | --- |
| Done again while already done | no event, no points |
| Undo | no event; the points and badges stay |
| Undo, then Done again | a second event; the ledger already has the line, so no points |
| Withdrawn, assigned again, Done again | the same: no points |
| Two students finish the same lesson | each earns once |
| One student's two lesson events handled at the same moment by two workers | one student lock, so a badge reached between them is awarded |
| The mark fails (404) or rolls back | no event |
| The student's user row is gone | a warning is logged, nothing is written, no raise |
| An event version the handler does not know | nothing |

A lesson the teacher deletes and creates again is a new lesson and can earn again.

## Streak points

A week that **continues** a streak earns 5 points: a counting week from the second week of a
run onward, so a 10-week run earns 9 x 5 = 45. Weeks, runs, freezes and breaks are exactly
those of the weekly streak (`engagement/streaks.py`), which this unit reuses and does not copy.

The award happens when a delivered lesson is recorded, in the same transaction as the streak
fact. It is computed from all of the student's facts, so it pays every continuing week that
has not been paid yet, not only the week of the lesson in hand.

| Case | Result |
| --- | --- |
| First counting week of a run | nothing |
| Second and later counting weeks of a run | 5 points each |
| A second delivered lesson in a paid week | nothing |
| A week with no facts between two counting weeks | the run is kept; that week earns nothing |
| A late close-out (up to 7 days) makes a week count, or joins two weeks into a run | every continuing week not yet paid is paid |
| A break learned of later, or a `teacher_absent` ruling | points already paid stay |
| The same event delivered twice, or two lessons' events in either order | the same points |
| A student's own lesson events handled at the same moment by two workers | the same points (see below) |

**Once per week, kept by the database.** The ledger line's `source_id` is the week's Saturday
as a date number, so `(student, reason, source_id)` allows one line per student per week.

**Handled one at a time per student.** The streak handler takes a transaction-scoped lock on
the student before it records a delivered lesson, so two workers cannot each decide without
seeing the other's lesson and both pay nothing.

**Three limits, accepted.**

- *Never taken back* wins over order in one case. A week is paid on the facts known then. If a
  miss that breaks the run arrives after a later week was paid, that week keeps its points; had
  the miss arrived first, the week would not have been paid.
- Weeks from before this shipped are paid on the student's next delivered lesson, because the
  facts are there. Production is not live.
- A week is the week in the student's own zone, as for the streak. A change of zone can move a
  lesson near midnight on Friday into the next week, which may then be paid on its own.

## Data model delta

One migration, `engagement/0006` (the conductor confirms the number). No new table or column.

- `PointsEntry.Reason` gains `course_lesson_completed` (`source_id` is then the curriculum
  lesson's id) and `streak_week_continued` (`source_id` is then the week's Saturday, as a
  date number).
- The unique key changes from `(reason, source_id)` to `(student, reason, source_id)`. The
  old key assumed that a source belongs to one student. That holds for a live lesson, but
  many students hold the same curriculum lesson, and only the first would have earned. A
  live lesson still earns once, because it has exactly one student.
- `award_points` looks a line up by the same three fields.

**Personal data (ADR-0023).** The ledger gains two more kinds of fact about a student.

- *What:* that they marked a given lesson done, or kept a streak going in a given week, when,
  and the points. The event holds the student id and the lesson id only: no title, teacher or
  subject.
- *Why:* to credit the student and show their progress.
- *How long:* the ledger line for the account's lifetime (`dec-retention-new-domains`), the
  event 90 days.
- *Who sees it:* the student and their linked parents, as totals and badges. Neither kind
  counts on the leaderboard.
- *Export and erase:* the existing `engagement.points` and `platform.events` hooks cover both.
  No new hook.

## API delta

No new or changed endpoint. Two values change in existing responses: `points` can include
course lessons and streak weeks, and the badge list has 14 entries. The dashboard renders whatever list the
server sends.

## Frontend

- No new screen or component.
- The leaderboard's description and its "what members see" sentence (en and ar) say that
  the board counts points from sessions.
  Otherwise a student would see a board total smaller than the points they earned this month,
  with no explanation. The Arabic is a draft for `hg-arabic-review`.
- One e2e addition, below.

## Module boundaries

- **Curriculum** declares the event in a new `kaleem/curriculum/events.py` (the pattern of
  `scheduling/events.py`) and registers it from `CurriculumConfig.ready()`. Payload, version
  1: `lesson_id`, `student_id`, with `user_fields=("student_id",)`. `occurred_at` is the
  stored `completed_at`. `complete_lesson` publishes only when its `UPDATE` changed a row,
  inside one `atomic()` block.
- **Engagement** subscribes `engagement.points_course_lesson_completed` and reads the payload
  as a plain mapping. It never imports curriculum.
- `award_points` stays internal to engagement, because the bus makes a public version
  unnecessary.
- Badge criterion `course_lessons_completed` counts ledger lines with the new reason. The
  existing lesson badges filter on `lesson_delivered`, so they do not move.

There is no import-contract change, no ADR, no Celery task and no beat slot.

## Expand/contract and deploy

- The new colour starts before the migration runs. In that gap the old key still applies, so
  a second student finishing the same lesson fails in the handler, which rolls back, and the
  bus retries it (then the sweep, for 24 hours).
- The old colour ignores an event type it has no handler for, and the sweep delivers it
  later. A lesson marked through the old colour during the deploy publishes no event.
- Rolling back the code is safe on the new key. Reversing the migration is not, once two
  students have earned the same lesson.
- **No backfill.** A lesson marked done before this ships earns when the student undoes it
  and marks it again. Production is not live, so this affects staging accounts only.

## Out of scope

- Points for anything in assessment.
- Streak points taken back, for any reason.
- Any event with no subscriber.
- A teacher or parent marking a lesson done.
- Changes to levels, streak rules or the twelve badges already shipped.
- A per-line points history on screen, or a notification on earning.

## Test plan

The plan lists the tests by name. They must prove:

- **Producer:** marking publishes one event with exactly the payload above. A second mark, an
  undo, a 404 and a rollback publish none.
- **Ledger:** the new key holds in the database with the service bypassed, two students each
  earn for one lesson, and a live lesson still earns once.
- **Streak points:** every row of the streak table above, plus two real connections handling
  one student's two lessons at once.
- **Handler:** every row of the table above, plus redelivery.
- **Badges:** both boundaries (0 and 1, 9 and 10). Course lessons never move a
  `lessons_delivered` badge, and delivered lessons never move a course one.
- **Leaderboard:** course and streak points do not change a board total or a rank.
- **Wiring** (top-level `tests/`): the real `complete_lesson`, through the bus, to
  `get_user_state` and `get_badges`, including undo and redo, and withdraw and reassign.
- **Personal data:** the export lists the new line, and erase removes it.

**e2e.** The programme entry asks for backend handler tests only. The points are visible to a
student, so D3 asks for a flow as well. Flow 1 of `dashboard/e2e/curriculum-completion.spec.ts`
reads the student's points before the mark, waits for them to rise by exactly the lesson's
value, and then finds "First Course Lesson" earned on `/achievements` after a reload. No new
account or seed. Time budget: 10 s more. This adds the dashboard repo to the unit.

## Owner's answers (2026-12-22)

1. **A curriculum lesson is worth 2 points.** A live lesson is 10. The student marks a
   curriculum lesson done themselves and nobody checks it, so it is worth less.
2. **Curriculum points do not count on the leaderboard.** The board keeps counting live
   lessons only. It compares students with one another, many of them children, and a
   self-marked point would let someone climb it by pressing Done. These points still count
   toward the student's own total and level, and so toward which "My level" board they are on.
3. **Weekly streaks also earn points** (changed from the recommendation): 5 for each week that
   continues a streak, once per student per week, never taken back, and not on the
   leaderboard. Nothing else earns points in v1: there is no assessment event.

**Approval:** the owner (`dec-spec-approval`), 2026-12-22, because this is new product
behaviour and stores data about children.
