---
spec: docs/superpowers/specs/2026-12-22-eng-more-sources-design.md
status: in-review
---

**Approved 2026-12-22** with the owner's answers: 2 points per curriculum lesson; the
leaderboard counts live lessons only (steps 5 and 7 stay); weekly streaks earn 5 points per
continuing week (step 3b); no other source.

- Backend: `backend-eng-more-sources`, branch `feat/eng-more-sources`, off `origin/main`.
- Dashboard: `dashboard-eng-more-sources`, same branch name, off `origin/main` **after
  `eng-dashboard-ui` has landed** (step 8 reads its page).
- TDD loop: `_tools/backend-gate.sh "${WT}" <test file>`. In each step, write the tests first
  and see them fail.
- Engagement's tests may not import curriculum. They publish through
  `events.registry.type_named("curriculum.lesson_completed").cls`, as `test_handlers.py`
  already does for scheduling.

## Steps

1. [x] **The event** (`kaleem/curriculum/events.py` new, `apps.py`, `services.py`).
   - Tests, new `curriculum/tests/test_events.py`:
     - `test_type_registered`: version 1, fields `lesson_id` and `student_id`,
       `user_fields == ("student_id",)`.
     - `test_marking_publishes_one_event`: the exact payload, and `occurred_at` equals the
       stored `completed_at`.
     - `test_a_second_mark_publishes_nothing`, `test_undo_publishes_nothing`,
       `test_marking_again_after_an_undo_publishes_again`.
     - `test_an_unheld_lesson_publishes_nothing`.
     - `test_a_rollback_leaves_no_mark_and_no_event`: make `publish` raise, then check that
       `completed_at` is still null.
   - Code: `LessonCompleted` and `register()`. In `complete_lesson`, put the `UPDATE` and the
     publish in one `transaction.atomic()`, and publish only when a row changed.

2. [x] **The ledger key** (`engagement/models.py`, `points.py`, migration `0006`).
   - Tests, `engagement/tests/test_models.py`:
     - Change `test_unique_reason_and_source` into
       `test_one_line_per_student_reason_and_source`.
     - Replace `test_one_lesson_earns_once_even_across_students`, whose rule this unit
       changes on purpose, with `test_two_students_may_each_earn_for_one_source`.
   - Tests, `test_points.py`: `test_two_students_each_earn_for_one_course_lesson`,
     `test_award_twice_same_course_lesson_is_noop`,
     `test_the_same_id_under_two_reasons_is_two_lines` (lesson ids and session ids overlap),
     `test_points_per_course_lesson_is_two`.
   - Code: `Reason.COURSE_LESSON_COMPLETED`, constraint
     `unique_points_student_reason_source` in place of `unique_points_reason_source`,
     `student_id` in `award_points`' lookup, `POINTS_PER_COURSE_LESSON = 2`, and the
     docstrings that state the old key.
   - The migration adds the new constraint before it removes the old one.

3. [x] **The handler** (`engagement/handlers.py`).
   - Tests, `test_handlers.py`: `test_course_lesson_awards_points` (the whole line),
     `test_course_lesson_redelivery_awards_once`,
     `test_second_event_same_course_lesson_awards_once`,
     `test_two_students_same_course_lesson_each_earn`,
     `test_course_lesson_unknown_version_awards_nothing`,
     `test_course_lesson_missing_user_is_skipped_and_logged`,
     `test_course_lesson_writes_no_streak_fact`, `test_course_lesson_subscription_registered`.
   - Code: `on_course_lesson_completed`, subscribed as
     `engagement.points_course_lesson_completed`. It reuses `_student_is_gone` and calls
     `badges.evaluate` after the ledger write. Update the module docstring.

3b. [x] **Streak points** (`engagement/streaks.py`, `points.py`, `handlers.py`; the reason
   joins migration `0006`).
   - Tests, `test_streaks.py`: `test_continuing_weeks` (the table of runs, freezes, breaks,
     the pending current week and a 10-week run of 9).
   - Tests, new `test_streak_points.py`, through the real bus:
     - `test_a_first_week_pays_nothing`, `test_each_continuing_week_pays_five_once`,
     - `test_a_second_lesson_in_a_paid_week_pays_nothing`,
     - `test_redelivery_and_either_order_give_the_same_points`,
     - `test_a_late_close_out_pays_every_unpaid_continuing_week` (joins two weeks),
     - `test_a_freeze_week_keeps_the_run_and_pays_nothing`,
     - `test_a_later_break_takes_nothing_back`,
     - `test_a_teacher_absent_ruling_takes_nothing_back`,
     - `test_the_week_is_the_students_own`,
     - `test_two_workers_at_once_still_pay_the_week` (`transaction=True`, two threads).
   - Code: one walk in `streaks.py` that both `compute` and `continuing_weeks` read;
     `streaks.lock_student` (a transaction-scoped advisory lock);
     `points.award_streak_weeks` with `POINTS_PER_STREAK_WEEK = 5`; the streak completed
     handler locks, records, awards, then evaluates badges, for a `held` fact only.

4. [x] **The badges** (`engagement/badges.py`, `badge_catalog.json`).
   - Tests, `test_badge_catalog.py`: `SHIPPED_IDS` gains `course_lesson_1` and
     `course_lessons_10`, last and in that order. The deny-list test then covers them.
   - Tests, `test_badges.py`: `test_course_lessons_boundary` (0 and 1, 9 and 10),
     `test_course_lessons_do_not_move_lesson_badges`, and
     `test_delivered_lessons_do_not_move_course_badges`.
   - Code: criterion `course_lessons_completed`, and rows 13 and 14 copied exactly from the
     `eng-badges` spec. Count both reasons in one grouped query, so that a badge read costs no
     extra query.
   - Update any existing test that expects 12 entries.

5. [x] **The leaderboard** (`engagement/leaderboard.py`; Q2).
   - Tests, `test_leaderboard_board.py`:
     - `test_course_and_streak_points_are_not_on_the_board`: totals and ranks are unchanged.
     - `test_the_level_board_places_by_all_points`: a member moved up a level by course points
       is on the higher board.
   - Code: filter the month's sum to `LESSON_DELIVERED`. The level cohort keeps summing
     everything, so that it agrees with `state_for`.

6. [x] **Wiring and personal data.**
   - New `tests/test_engagement_course_lesson_wiring.py`, using the world fixture pattern of
     `test_curriculum_assignment_wiring.py` and `django_capture_on_commit_callbacks`:
     - marking gives 2 points and the `course_lesson_1` badge;
     - undo and Done again stays at 2;
     - withdraw, reassign and Done again stays at 2;
     - a classmate marking the same lesson earns their own 2.
   - `engagement/tests/test_personal_data.py`: the export lists the new reason, and erase
     removes the line and leaves a classmate's.

7. [x] **Leaderboard wording** (dashboard; Q2). In `src/locales/{en,ar}/leaderboard.json`,
   `description` and `explainerSee` say that the points come from sessions ("sessions" is the
   dashboard's word for live lessons). Update any test that reads the old text.

8. [x] **e2e** (dashboard, `e2e/curriculum-completion.spec.ts`, flow 1). As `booked`:
   - read `points` from `engagement/me/` with `page.request` before pressing Done;
   - after the existing assertions, poll until it equals the earlier value plus 2 (20 s limit,
     since the award comes through the real worker);
   - open `/achievements`, reload, and expect "First Course Lesson" to show "Earned on".
   - Comparing with the earlier value keeps a local re-run honest: a reseed makes new lessons
     but keeps the student's old points and badges.
   - Update the header comment and the time budget (10 s more).

9. [x] **Docs** (meta).
   - `docs/architecture/engagement.md`: the key, the second source, the criterion, 14 badges,
     the leaderboard rule, and `award_points` staying internal.
   - `docs/architecture/curriculum.md`: it now publishes an event. Remove the two lines that
     say it does not.
   - `CLAUDE.md` D3: the `curriculum` lesson completion row gains the points and badge check
     and what it does not cover. The row text goes to the conductor with the hand-back.

## Mutation checks

Revert each one, see the named test go red, then restore it.

| Reverted | Must go red |
| --- | --- |
| the publish call in `complete_lesson` | wiring, and e2e flow 1 |
| publish outside the "row changed" branch | `test_a_second_mark_publishes_nothing` |
| `student` dropped from the key and the lookup | `test_two_students_same_course_lesson_each_earn` |
| the `subscribe` call | wiring |
| the `evaluate` call in the new handler | wiring (badge) |
| the reason filter on the board | `test_course_and_streak_points_are_not_on_the_board` |
| the run length test in `continuing_weeks` | `test_a_first_week_pays_nothing` |
| the "not yet paid" filter and the week's ledger key | `test_each_continuing_week_pays_five_once` |
| paying only the lesson's own week | the late close-out test |
| the award made to take back weeks no longer continuing | the later break test |
| the advisory lock | `test_two_workers_at_once_still_pay_the_week` |

## Risks

- **Weakening the ledger key.** It is the guard against double credit. The new key still
  covers live lessons because each has one student. The redelivery and second-event tests for
  live lessons must pass unchanged.
- **The gap between the new colour starting and the migration.** A second student on one lesson
  fails and is retried by the bus. No action is needed. After the deploy, the conductor checks
  the worker log for `points_course_lesson_completed` failures that did not clear.
- **The migration cannot be reversed** once two students have earned one lesson. Roll back the
  code only.
- **The race test** lives in `tests/test_engagement_streak_concurrency.py`, not in
  engagement's tests: its table flush deletes the rows migrations seed, so it runs with the
  other flushing tests at the end.
- **Another unit takes `engagement/0006` first.** Renumber at freshness; no merge migration.
- **`booked` is a shared e2e account** and now gains points and a badge. No spec on
  `feat/eng-dashboard-ui` asserts a points total or level for it. Search again at freshness.

## Verification

- `_tools/backend-gate.sh "${WT}"` in full, including `makemigrations --check` and
  `lint-imports` with no contract change.
- `_tools/dashboard-gate.sh "${WT}"` in full. Catalogue parity covers the wording change.
- The e2e flow locally if a slot is free. CI is the authority.
- Coverage floors are not edited (`dec-floor-ownership`).
- Staging, by the conductor after the deploy: as a pool student, mark a lesson done and see
  the points rise by 2 and the badge appear. Undo, and see both stay.
