---
name: eng-streaks
phase: v1 (wave 5, engagement stream)
modules: [engagement]
status: approved
created: 2026-11-22
closed: null
---

## Goal

Give each student a weekly streak: the number of consecutive weeks in which they had a
lesson. Weeks run Saturday to Friday in the student's own time zone. It is computed at read
time from facts the event bus delivers, so it is correct across DST changes and year
boundaries. (The old MVP's streak broke at year end.) This unit ships the backend only. It
becomes the one streak source that `eng-dashboard-ui` (the Home tile), `eng-badges` and the
analytics student dashboard read.

The streak is about students, and many students are children. What counts, what breaks or
freezes a streak, and who sees it are product decisions. The owner approved this spec on
2026-11-22 together with all eight recommended answers in **Questions for the owner**, which
answers `dec-eng-streak`. The spec below is written to those answers.

Read for this spec: backend `origin/main` 86140c5 (`eng-points-levels` merged) and meta
`origin/master` 1c4d492.

## User flow

No screen ships here. The Home tile belongs to `eng-dashboard-ui`.

1. **A lesson is closed out or cancelled.** Scheduling publishes
   `scheduling.session_completed` (`outcome`: `held` or `student_absent`) or
   `scheduling.session_cancelled` (`cancelled_by_teacher`, `in_time`). Both carry
   `session_id`, `student_id` and `starts_at` (`kaleem/scheduling/events.py`).
2. **Engagement records one fact per lesson that matters:**

   | Event | Fact | Effect on its week |
   | --- | --- | --- |
   | completed, `held` | `held` | counts |
   | completed, `student_absent` | `student_absent` | breaks, unless the week also has a `held` |
   | cancelled, not by the teacher, not `in_time` | `late_cancellation` | breaks, unless the week also has a `held` |
   | cancelled by the teacher (any notice) | nothing written | freezes |
   | cancelled `in_time` (by anyone) | nothing written | freezes |
   | a lesson nobody closes out | no event | freezes |

3. **Each fact belongs to a week by when the lesson was scheduled to start** (`starts_at`),
   not by when it was closed out. The close-out can come up to 7 days later
   (`dec-lesson-outcomes`). The week is the Saturday on or before the lesson's *local date* in
   the student's zone (`User.timezone`, read through
   `identity.services.get_recipient_locale`).
4. **Weeks are judged:**
   - A week with at least one `held` lesson **counts**.
   - A finished week with no `held` lesson and at least one miss **breaks** the streak.
   - A week with no facts **freezes**: it neither adds nor breaks. This covers holidays,
     teacher cancellations and timely cancellations.
   - The **current week** counts as soon as it has a `held` lesson. A miss in it does not
     break anything until the week ends, because a later lesson that week can still count.
5. **The current streak** is the number of counting weeks since the last breaking week. The
   **longest streak** is the longest such run ever.
6. **A student reads their streak** in `GET /api/v1/engagement/me/` under a new `streak`
   field. The permission rules are those already in place for points.

Edge cases:

- An unknown event version is ignored.
- A user row that no longer exists is logged as a warning and nothing is recorded, as in the
  points handler.
- A second event for the same lesson is a no-op.
- If the stored zone name is no longer in tzdata, the zone falls back to UTC with a warning.
- Changing one's zone re-buckets the history by the new zone, because nothing derived is
  stored.

## Data model delta

There is one additive migration, `engagement/0003`. The conductor allocates its number. The
old release never reads the new table, so it is safe in the blue-green window. There is no
backfill migration (Q8).

```
User 1──* StreakLesson
  student     FK User, CASCADE
  session_id  PositiveBigInteger, UNIQUE   (plain int: engagement may not import scheduling)
  starts_at   datetime (UTC, from the payload)
  kind        char, choices: held | student_absent | late_cancellation
  created_at
  INDEX (student)
```

- The table stores **raw facts, not verdicts**. A rule change is a code change, with no data
  migration.
- No week, count or streak is stored, so nothing can drift. This differs from the points
  ledger: `PointsEntry.occurred_at` is the close-out time, which is the wrong time for
  choosing a week, so that table cannot be reused.
- Rows are written only through `get_or_create(session_id=...)`.

**Personal data (ADR-0023).**

- *What:* for each of the student's lessons that was held, missed or cancelled late: the
  lesson id, when it was scheduled, and which of the three it was. The streak numbers are
  derived from these rows.
- *Why:* to show the student their streak, and later to award streak badges.
- *How long:* the account's lifetime. The rows are erased on deletion
  (`dec-retention-new-domains`).
- *Who sees it:* the student, through `me/` and their export (Q6). A parent's view is
  `eng-dashboard-ui`'s to add. Teachers do not see it.

The registry entry is `engagement.streaks`, covering `engagement.StreakLesson`:

- **Export:** the current and longest streak, and each row as `{kind, starts_at}`. No ids.
- **Erase:** deletes the person's rows. Idempotent.

The event log's own hooks already erase events that name the person, so a replay cannot
rebuild the rows.

## API delta

`GET /api/v1/engagement/me/` gains a `streak` field. The change is additive, and no dashboard
code reads this endpoint yet.

```json
{ "points": 30, "level": {...}, "next_level": {...},
  "streak": { "current_weeks": 4, "longest_weeks": 6, "this_week_counted": true } }
```

There are no new error codes and no new user-facing strings. The 403 `permission_denied` for
a user with no student profile is unchanged.

A new public service in `kaleem.engagement.services`:

- `get_streak(user_id, *, now=None) -> StreakState`, where `StreakState` is a frozen
  dataclass of `current_weeks`, `longest_weeks` and `this_week_counted`.
- `now` defaults to `timezone.now()`. Every test passes it explicitly ("frozen time", with no
  new dependency).

## Frontend

None. `eng-dashboard-ui` builds the tile, and the field above is its source.

## Module boundaries

Engagement owns the streak. It imports `kaleem.platform.events`,
`kaleem.platform.personal_data` and `kaleem.identity.services` (`get_users` and
`get_recipient_locale`), all already allowed. So there is **no import-contract change and no
ADR**.

- Two new subscriptions are registered in `handlers.register()`:
  - `engagement.streak_lesson_completed` on `scheduling.session_completed`;
  - `engagement.streak_lesson_cancelled` on `scheduling.session_cancelled`.

  They are separate from the points handler, so each one has its own `HandledEvent` pair.
- The payloads are read as mappings. `starts_at` arrives as an ISO UTC string and is parsed
  with `datetime.fromisoformat`. Nothing imports scheduling.
- There is no new Celery task and no beat slot. An old-colour worker skips the unknown
  handlers, and the sweep runs them later.
- `sched-teacher-no-show` (not yet specced) will need to tell engagement when a lesson is
  upheld as `teacher_absent`, so that its week freezes instead of breaking. That is that
  unit's handler change, and it is noted in `ISSUES.md`.

## Out of scope

- Points or badges for streaks (`eng-more-sources`, `eng-badges`).
- Any UI or parent endpoint (`eng-dashboard-ui`).
- Leaderboards.
- Notifications ("keep your streak").
- Reversing a streak for a lesson later adjudicated (Q7).
- The roadmap's "30-day streak" exit criterion. A weekly streak redefines it, and the ADR for
  that is `phase-d-exit-review`'s.

## Test plan

All tests are backend tests with frozen time. Every function takes `now` and the zone
explicitly.

- **Week maths** (`engagement/tests/test_streaks.py`). These are exhaustive sweeps rather than
  a property library, so no new dependency is needed. For every date from 2020-01-01 to
  2035-12-31:
  - `week_start(d)` is a Saturday;
  - `0 <= d - week_start(d) <= 6`;
  - `week_start(d + 7 days) == week_start(d) + 7 days`.

  The sweep includes the 53-ISO-week years 2020 and 2026, which is the old year-end bug's
  trap.
- **Zones and DST.** For each of these zones, and for every hour across each 2026 DST
  transition day and New Year's Eve, a lesson's week equals `week_start` of its local date:
  - UTC
  - Europe/London
  - America/New_York
  - Australia/Sydney (southern-hemisphere DST)
  - Africa/Cairo
  - Asia/Riyadh
  - Pacific/Kiritimati (+14)
  - Pacific/Pago_Pago (−11)
- **The streak property.** A student with one `held` lesson every week at the same local time
  has a current streak equal to the number of weeks. Lessons are on Friday 23:30 and on
  Saturday 00:30 local, over 2026-01 to 2027-03, so the run crosses both DST changes and New
  Year. A UTC-arithmetic implementation fails this.
- **Rules:**
  - a counting week;
  - a breaking week;
  - a freeze between two counting weeks keeps the run;
  - a miss and a held lesson in the same week counts;
  - a current week with only a miss does not break yet, and breaks once it is over;
  - `longest_weeks` survives a break;
  - other students' rows are never read.
- **Handlers** (published through `events.registry.type_named(...).cls`, as
  `test_handlers.py` does):
  - each row of the flow table writes its fact or writes nothing;
  - a second delivery and a second event are no-ops;
  - an unknown version, or a missing user, writes nothing, does not raise, and logs a warning;
  - both subscriptions are registered under the exact names.
- **API:** `me/` carries `streak` in the zero state and in a populated state. The 403 and the
  own-data-only behaviour are unchanged.
- **Personal data:** `assert_hooks_honour_contract("engagement.streaks", ...)` passes. The
  export holds the person's rows and nobody else's. Erase removes them. The
  every-model-is-covered test passes with the new model.
- **Wiring** (`tests/test_engagement_streak_wiring.py`): a real `complete_session` and a real
  late family cancellation pass through the captured on-commit delivery to `get_streak`. This
  is mutation-checked by removing each `subscribe` call.

**e2e: none (D3), by design.** No user-facing surface ships. The D3 table's "`engagement` —
points" row is extended to say so, and the Home tile's flow belongs to `eng-dashboard-ui`.

## Questions for the owner

These answer `dec-eng-streak`. **Answered 2026-11-22: the owner approved the spec and every
recommended answer (1 to 8) as written.** The spec is written to them.

1. **What counts?** A week with at least one delivered (`held`) lesson. Weeks run Saturday to
   Friday in the student's own time zone, for every student wherever they live.
   *Recommended: yes* (`dec-eng-streak` option 1).
2. **What breaks a streak?** A finished week with no delivered lesson and at least one miss by
   the family. A miss is a student absence or a cancellation by the family with less than 24
   hours' notice. *Recommended: yes.*
3. **What freezes it?**
   - a week with no lessons;
   - a week whose lessons were all cancelled by the teacher, or cancelled in time, or never
     closed out.

   There is no limit on how many weeks in a row can freeze, so a child on a long holiday keeps
   their streak. *Recommended: freeze, no limit.*
4. **The current week:** it counts as soon as a lesson is delivered, and a miss breaks the
   streak only once the week has ended. *Recommended: yes.*
5. **Do we keep the longest streak as well as the current one?** It is useful for badges.
   *Recommended: yes.*
6. **Who sees a student's streak?** The student sees their own. A linked parent sees their
   child's (later, in `eng-dashboard-ui`). Teachers do not, and there is no comparison with
   other students. *Recommended: yes* (the same as points).
7. **Teacher no-shows found later.** If staff rule that a lesson marked "student absent" was
   really the teacher's absence, the week should freeze instead of break. That ships with
   `sched-teacher-no-show`. A delivered lesson later ruled `teacher_absent` keeps counting.
   *Recommended: yes* (consistent with points Q6).
8. **Lessons before this ships.** There is no backfill migration. After the first staging
   deploy the conductor runs `replay_events` once for both streak handlers, which covers the
   90-day event log. Production is not live. *Recommended: yes.*
