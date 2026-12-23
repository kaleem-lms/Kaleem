---
name: eng-streak-upheld-absence
phase: D (v1 wave 5, engagement stream)
modules: [engagement]
status: approved
created: 2026-12-23
closed: null
---

## Goal

When staff uphold a family's report that the teacher did not come, a lesson the teacher had
closed as "student absent" was really the teacher's absence. Its week must **freeze** the
student's streak instead of breaking it. `scheduling` already publishes the ruling
(`scheduling.teacher_absence_upheld`), but engagement does not subscribe to it, so the week
still breaks. This unit adds the subscription. It also closes Phase D exit criterion 3
(ADR-0081, `docs/adr/0081-phase-d-retrospective.md`, in the queue at the time of writing).

**Decisions this carries out (nothing new is decided):**

1. A lesson closed as "student absent" and later ruled the teacher's absence freezes its week. A
   lesson closed as delivered and later ruled the same way keeps counting for the streak
   (`eng-streaks` Q7, owner, 2026-11-22).
2. Points already paid are never taken back, whatever is ruled later. A lesson that never
   happened earns the student no new points (`eng-more-sources`, owner, 2026-12-22).

**Approval:** the conductor (`dec-spec-approval`), because the owner has already made both
decisions.

Code read: backend `origin/main` 0e68e70, meta `origin/master` c853bac.

## User flow

No screen changes. The streak, points and badges already on Home and `/achievements` become
correct.

1. The teacher closes a lesson as "student absent". Once that week is over, it breaks the streak
   (today's rule).
2. The family reports the missed lesson, and staff uphold the report. Scheduling publishes the
   ruling in the same transaction.
3. Engagement marks the lesson's streak fact as ruled. The week is judged again on its other
   lessons.
4. If two runs join, every continuing week that is not yet paid is paid. Badges are then
   evaluated.

What the ruling does, by how the lesson had been closed (`previous_outcome`):

| Closed as | The lesson in the streak | Points |
| --- | --- | --- |
| `student_absent` | no longer a miss | none for this lesson; other weeks are paid if runs join |
| `held` | still counts (decision 1) | those already paid stay; this lesson earns nothing new (decision 2) |
| `""` (nobody closed it) | nothing was recorded and nothing is written, so the week already freezes | none |

Cases:

| Case | Result |
| --- | --- |
| The week has another delivered lesson | the week counts, as before |
| The week has another miss that was not ruled | the week still breaks |
| The ruling comes after the week ended, and after later weeks were paid | the runs join; the later weeks not yet paid are paid |
| The ruling comes during the week | nothing visible changes; the week freezes when it ends |
| The ruling is handled **before** the close-out event | the same streak as the other order. A `held` lesson then earns no 10 points, because nothing had been paid |
| The same ruling delivered twice, or a second ruling event for the lesson | no-op |
| A week whose only delivered lesson was ruled a teacher absence, when runs join later | counts toward the run but is not paid (decision 2); the weeks after it are |
| Unknown event version | ignored |
| The student's user row is gone | a warning is logged; nothing is written; no raise |

The bus promises no order between events, so both orders are real: a failed close-out delivery
can be retried after a ruling.

## Data model delta

No new table or column. `StreakLesson.Kind` gains two values:

| Kind | Meaning | Week rule | Can earn a week's points |
| --- | --- | --- | --- |
| `teacher_absent` | closed as student absent, then ruled | ignored | no |
| `held_teacher_absent` | closed as held, then ruled | counts, as `held` does | no |

- The ruling changes `student_absent` to `teacher_absent`, and `held` to `held_teacher_absent`.
  If the lesson has no fact yet, it writes the ruled kind directly. `session_id` is unique, so
  the late close-out event then finds the row and changes nothing.
- The row is updated, not deleted. Deleting it would lose the ruling, and a late close-out event
  would write the miss again.
- A rebooked lesson is a new `Session` row with its own id, so the old row never blocks it.
- One migration, `engagement/0007` (the conductor confirms the number). It changes `choices`
  only, so it runs no SQL.

**Personal data (ADR-0023).**

- *What:* one more fact about a lesson: staff ruled that the teacher was absent. It holds no
  reporter, staff member, reason or teacher.
- *Why:* so the student does not lose a streak over the teacher's absence.
- *How long:* the account's lifetime, as for the other streak facts.
- *Who sees it:* the student, in their export, as the row's `kind`. The student and a linked
  parent see the resulting streak. Teachers do not.
- *Export and erase:* the existing `engagement.streaks` hooks cover it unchanged.

## API delta

None. The values in `me/`, `students/<id>/` and the badge lists may change. Their shape does not.

## Frontend

None. `eng-dashboard-ui` already shows the streak, points and badges.

## Module boundaries

Engagement owns the change. **Scheduling does not change:** the version 1 payload already has
everything needed (`session_id`, `student_id`, `starts_at`, `previous_outcome`). Engagement reads
it as a plain mapping and imports nothing new. There is no import-contract change, ADR, task or
beat slot.

- **New subscription:** `engagement.streak_teacher_absence` on
  `scheduling.teacher_absence_upheld`. It takes the per-student lock, records the ruling, pays the
  continuing weeks not yet paid, then evaluates badges, all in the bus's transaction. The new
  lines are dated when staff ruled.
- **The rule stays in one place,** `streaks._judge`. A ruled miss is skipped. A
  `held_teacher_absent` lesson counts. `continuing_weeks` returns only weeks with a `held` lesson.
- **The delivered-lesson points handler** pays nothing for a lesson already ruled. It never
  removes a line, so it respects the note in `scheduling/events.py`.
- **Badges** need no new code. `longest_streak_weeks` and `level` read the same facts and ledger,
  and no award is ever removed.

## Deploy

- **Blue-green.** Until the switch, the old release reads both new kinds as misses. For
  `teacher_absent` that is today's behaviour. A `held_teacher_absent` week can read as broken for
  those minutes. A code rollback has the same effect until the fix is deployed again. No row is
  lost.
- **After the deploy** the conductor runs
  `replay_events --handler engagement.streak_teacher_absence` once, for rulings made before this
  shipped. The event is newer than the 90-day log, so none are missed.

## Out of scope

- Taking back points or badges.
- Points for the missed lesson. The family's remedy (rebook or credit) is scheduling's.
- Any change to scheduling, the report flow, levels or the leaderboard.
- Closing Phase D. ADR-0081 asks for a short follow-up once both of its gaps are closed.

## Test plan

Backend tests only, each written first. The plan names them. They must prove:

- every row of both tables above;
- both orders of the close-out and the ruling, for `student_absent` and for `held`;
- the join: the unpaid weeks are paid once, the frozen week is not, and nothing paid is removed;
- a badge reached only because the runs joined is awarded by the ruling;
- a ruling and a close-out handled at the same moment by two workers still pay the week;
- the real path: `mark_student_absent`, `report_teacher_absence` and `uphold_teacher_absence`,
  through the bus, to `get_streak`;
- the export shows the new kind, and erase removes the row.

**e2e: none, by design** (the programme entry). No screen or endpoint changes, and a break or a
freeze shows only after a week has ended, which a browser flow cannot wait for.
`teacher-absence.spec.ts` is unchanged. The D3 row for the streak will say this.

## Open questions

None.
