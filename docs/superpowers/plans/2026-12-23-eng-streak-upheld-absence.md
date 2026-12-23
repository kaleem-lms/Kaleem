---
spec: docs/superpowers/specs/2026-12-23-eng-streak-upheld-absence-design.md
status: approved
---

- Backend: `backend-eng-streak-upheld-absence`, branch `feat/eng-streak-upheld-absence`, off
  `origin/main`. Meta: this branch.
- TDD loop: `_tools/backend-gate.sh "${WT}" <test file>`. In each step, write the tests first and
  see them fail.
- Engagement's tests may not import scheduling. They publish through
  `events.registry.type_named("scheduling.teacher_absence_upheld").cls`, as
  `test_streak_points.py` already does.

## Steps

1. [x] **The rule** (`engagement/models.py`, `streaks.py`, migration `0007`).
   - Tests, `test_streaks.py`:
     - `test_a_ruled_miss_freezes_the_week`: held, ruled miss, held is a run of 2. The same rows
       with `student_absent` give 1.
     - `test_a_ruled_miss_beside_another_miss_still_breaks` (both kinds of miss).
     - `test_a_ruled_miss_beside_a_held_lesson_counts`.
     - `test_a_held_lesson_later_ruled_still_counts`, `this_week_counted` included.
     - Two new cases in `test_continuing_weeks`: a ruled miss joins two runs; a week with only
       `held_teacher_absent` is left out and the week after it is not.
   - Code:
     - `Kind.TEACHER_ABSENT` and `Kind.HELD_TEACHER_ABSENT`.
     - `_judge` skips `teacher_absent` rows, counts either held kind, and also yields whether the
       week has a `held` lesson. `continuing_weeks` requires that. `compute` ignores it.
     - Update the `StreakLesson` and `_judge` docstrings.
   - Migration: choices only. Check that `sqlmigrate engagement 0007` prints a no-op.

2. [x] **Recording a ruling** (`streaks.py`).
   - Tests, `test_streaks.py`:
     - `test_record_ruling_changes_the_fact`: both kinds; `starts_at` is untouched.
     - `test_record_ruling_without_a_fact_writes_the_ruled_one`: both kinds.
     - `test_record_ruling_twice_is_a_noop`.
     - `test_record_after_a_ruling_keeps_it`: a later `record` changes nothing.
   - Code:
     - `record_ruling(*, student_id, session_id, starts_at, kind) -> bool`, where `kind` is what
       the lesson was closed as. It uses `get_or_create` on `session_id`, then updates only a
       `held` or `student_absent` row. It returns whether anything changed.
     - `is_ruled(session_id) -> bool`, for step 4.

3. [x] **The handler** (`handlers.py`).
   - Tests, new `test_teacher_absence_ruling.py`, through the real bus. Use the 2025 weeks and the
     helper style of `test_streak_points.py`:
     - `test_a_ruling_after_the_week_ended_joins_the_runs`: weeks 0 held, 1 absent, 2 and 3 held.
       Paid before: week 3. After: weeks 2 and 3, never week 1. The streak is 3.
     - `test_the_new_line_is_dated_when_staff_ruled`.
     - `test_either_order_of_close_out_and_ruling_gives_the_same_streak`: `student_absent` and
       `held`.
     - `test_a_ruling_on_a_lesson_nobody_closed_writes_nothing`.
     - `test_a_ruling_in_the_current_week_changes_nothing_yet`: `starts_at` relative to the clock,
       as in `test_get_streak_defaults_now_to_the_clock`.
     - `test_the_same_ruling_delivered_twice_and_published_twice_pays_once`.
     - `test_a_week_whose_only_lesson_never_happened_is_not_paid_when_runs_join`: weeks 0 held, 1
       absent, 2 held; week 2 is ruled, then week 1. Week 2 is not paid; week 3, held later, is.
     - `test_a_ruling_awards_the_streak_badge_it_completes`: `streak_2`, held only after the
       ruling.
     - `test_a_ruling_takes_no_points_or_badges_back`.
     - `test_another_students_streak_is_untouched`.
     - `test_unknown_version_writes_nothing`,
       `test_missing_user_warns_and_writes_nothing`, `test_subscription_registered`.
   - `test_a_teacher_absent_ruling_takes_nothing_back` (`test_streak_points.py`) must pass
     unedited. Until now the ruling in it had no subscriber.
   - Code:
     - `ABSENCE_UPHELD` and `STREAK_ABSENCE_HANDLER = "engagement.streak_teacher_absence"`.
     - `on_teacher_absence_upheld`: version check; `_COMPLETED_FACTS.get(previous_outcome)`, and
       return if `None`; `_student_is_gone`; `lock_student`; `record_ruling`; then the shared tail
       if anything changed.
     - Move the pay-and-evaluate tail of `on_session_completed_streak` into one helper that both
       handlers call.
     - Update the module docstring (five handlers) and the comment on `_COMPLETED_FACTS`.

4. [x] **No new points for a lesson that never happened** (`handlers.on_session_completed`).
   - Tests, `test_teacher_absence_ruling.py`:
     - `test_a_held_lesson_ruled_first_earns_nothing`: the ruling, then the `held` close-out; no
       `lesson_delivered` line and no `first_lesson` badge.
     - `test_a_held_lesson_paid_first_keeps_its_points`.
   - Code: return when `streaks.is_ruled(session_id)`. No lock is needed. If the two handlers
     race, either result is one of the two orders above.

5. [x] **Concurrency, wiring and personal data.**
   - `tests/test_engagement_streak_concurrency.py`:
     `test_a_ruling_and_a_close_out_at_once_still_pay_the_week`. Week 0 is held and week 1 absent;
     then deliver week 1's ruling and week 2's close-out on two threads. Let `_deliver_at_once`
     take a handler per event.
   - `tests/test_engagement_streak_wiring.py`:
     `test_an_upheld_report_freezes_the_week_and_pays_the_joined_one`. Use the real
     `complete_session`, `mark_student_absent`, `report_teacher_absence` and
     `uphold_teacher_absence` (remedy `credit_next_cycle`) with a staff user. Check `get_streak`
     and `get_user_state` before and after the ruling.
   - `engagement/tests/test_personal_data.py`: add a ruled row to the seed, and check that the
     export shows its `kind`.

6. [x] **Docs** (meta).
   - `docs/architecture/engagement.md`: the ruling in the streak table, the third streak
     subscription, the two kinds, the points rule and the replay command. Remove the "Not here
     yet" sentence about no-shows.
   - `ISSUES.md`: remove this unit's entry (the `sched-teacher-no-show` line, or its replacement
     from `phase-d-exit-review`).
   - `CLAUDE.md` D3: hand the conductor the text for the `engagement` streak row (e2e none by
     design, what the backend tests cover, and that no freeze has been seen on staging).

## Mutation checks

Revert each one, see the named test go red, then restore it.

| Reverted | Must go red |
| --- | --- |
| the `subscribe` call | the wiring test |
| `_judge` skipping `teacher_absent` | `test_a_ruled_miss_freezes_the_week` |
| `held_teacher_absent` counting | `test_a_held_lesson_later_ruled_still_counts` |
| the "has a `held` lesson" test in `continuing_weeks` | `test_a_week_whose_only_lesson_never_happened_is_not_paid_when_runs_join` |
| writing the fact when none exists | `test_either_order_of_close_out_and_ruling_gives_the_same_streak` |
| the pay call in the new handler | `test_a_ruling_after_the_week_ended_joins_the_runs` |
| the evaluate call in the new handler | `test_a_ruling_awards_the_streak_badge_it_completes` |
| the lock in the new handler | the concurrency test |
| the `is_ruled` check | `test_a_held_lesson_ruled_first_earns_nothing` |

## Risks

- **`phase-d-exit-review` is queued ahead** and edits the same `ISSUES.md` entry and the same
  paragraph of `engagement.md`. Merge `origin/master` before step 6 and edit its wording.
- **Another unit takes `engagement/0007` first.** Renumber at freshness; no merge migration. No
  unmerged local backend branch touches `engagement/` today.
- **The shared tail** is a small edit to the live close-out handler. The existing tests in
  `test_streak_points.py` and `test_handlers.py` must pass unedited.
- **The race test** flushes tables, so it stays in the top-level `tests/` file with
  `reseed_after_transactional_flush`.
- **Rollback:** code only. The old code reads the new kinds as misses until the fix is deployed
  again. No data is lost.

## Verification

- `_tools/backend-gate.sh "${WT}"` in full, including `makemigrations --check` and `lint-imports`
  with no contract change. Then `_tools/gitleaks-range.sh`.
- Coverage floors are not edited (`dec-floor-ownership`).
- e2e: none new. CI runs `teacher-absence.spec.ts` unchanged.
- Staging, by the conductor after the deploy: run the replay from the spec once, then check that
  the worker log has no `streak_teacher_absence` failure. If a pool lesson closed as student
  absent has been upheld, read that student's streak before and after.
