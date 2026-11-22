---
spec: docs/superpowers/specs/2026-11-22-eng-streaks-design.md
status: draft
---

This unit is backend only, in `backend-eng-streaks` on branch `feat/eng-streaks`, off backend
`origin/main` 86140c5. Meta changes are docs only. **Do not start until the owner answers the
spec's questions** (`dec-eng-streak`). If an answer differs from the recommendation, change the
rule table in `streaks.py` and its tests. The structure does not change.

The TDD loop is `_tools/backend-gate.sh "${WT}" kaleem/engagement/tests/<file>.py`. Write each
step's tests first and see them fail, then write the code.

## Steps

1. [ ] **Week maths.** This is pure code, with no database.
   - Tests first, in `engagement/tests/test_streaks.py`:
     - `test_week_start_sweep_2020_to_2035`: every date is a Saturday, at most 6 days back, and
       steps 7 days with the date. The sweep includes 2020 and 2026, the 53-ISO-week years.
     - `test_week_of_lesson_matches_local_date`, parametrized over the spec's eight zones and
       every hour of each 2026 DST transition day and New Year's Eve.
     - `test_unknown_zone_falls_back_to_utc` (with `caplog`).
   - Code, in `engagement/streaks.py`:
     - `week_start(d: date) -> date`.
     - `week_of(starts_at: datetime, zone: ZoneInfo) -> date`, built from
       `astimezone(zone).date()`. Never use `timedelta` on local datetimes and never use ISO
       week numbers.
     - `_zone(name) -> ZoneInfo`, which catches only `ZoneInfoNotFoundError`.
   - The module is typed for mypy.

2. [ ] **Streak rule.** Still pure: it takes `(starts_at, kind)` pairs, a zone and `now`.
   - Tests first, in the same file:
     - `test_no_lessons_is_zero`;
     - `test_one_counting_week`;
     - `test_miss_week_breaks`;
     - `test_freeze_between_counts_keeps_run`;
     - `test_miss_and_held_same_week_counts`;
     - `test_current_week_miss_pending_then_breaks` (the same rows at two values of `now`);
     - `test_this_week_counted`;
     - `test_longest_survives_break`;
     - `test_weekly_same_local_time_across_year`, parametrized over Friday 23:30 and Saturday
       00:30 local in Europe/London, America/New_York and Australia/Sydney, from 2026-01 to
       2027-03. The current streak must equal the number of weeks.
   - Code: the `StreakState` frozen dataclass, and
     `compute(rows, zone, now) -> StreakState`. It groups rows by `week_of`, gives each week a
     verdict (count, break, or pending for the current week), and returns the trailing run and
     the longest run.

3. [ ] **Model and migration.**
   - Tests first, in `engagement/tests/test_models.py`: `test_streak_lesson_session_unique`
     (IntegrityError when the service is bypassed).
   - Code:
     - `StreakLesson`, with `Kind` (`held`, `student_absent`, `late_cancellation`), as in the
       spec.
     - `makemigrations engagement` gives `0003_streaklesson`. The conductor confirms the
       number.
   - The every-model-is-covered guard (`tests/test_personal_data_hooks_cover_every_model.py`)
     now fails until step 6. That is expected.

4. [ ] **Service and record path.**
   - Tests first, in `engagement/tests/test_streaks.py`, with the database:
     - `test_record_twice_is_noop`;
     - `test_get_streak_reads_only_own_rows`;
     - `test_get_streak_uses_account_zone`: a lesson at Friday 23:30 local in Asia/Riyadh,
       which is Friday 20:30 UTC, counts in that Friday's week; the same row after
       `set_timezone("Pacific/Kiritimati")` moves to the next week.
   - Code:
     - `streaks.record(*, student_id, session_id, starts_at, kind) -> bool`, using
       `get_or_create`.
     - `streaks.state_for(user_id, now)`, which reads the zone through
       `identity_services.get_recipient_locale`.
     - `services.get_streak(user_id, *, now=None)`. Export `StreakState` in `__all__`.

5. [ ] **Handlers.**
   - Tests first, in `engagement/tests/test_handlers.py`. Publish through
     `events.registry.type_named(...).cls` for both event types:
     - `test_streak_held_records_held`;
     - `test_streak_student_absent_records_miss`;
     - `test_streak_late_family_cancel_records_miss`;
     - `test_streak_teacher_cancel_records_nothing` (both `in_time` values);
     - `test_streak_in_time_cancel_records_nothing`;
     - `test_streak_unknown_version_records_nothing`;
     - `test_streak_missing_user_warns_and_records_nothing`;
     - `test_streak_double_delivery_once`;
     - `test_streak_subscriptions_registered` (the exact type and handler names).
   - Also run the existing points tests unchanged. The points handler must not change.
   - Code, in `handlers.py`:
     - `on_session_completed_streak` and `on_session_cancelled_streak`.
     - Parse `starts_at` with `fromisoformat`.
     - Share the missing-user check with the points handler, as a small private helper in the
       same file.
     - `register()` gains two `events.subscribe` calls.

6. [ ] **Personal data.**
   - Tests first, in `engagement/tests/test_personal_data.py`:
     - `assert_hooks_honour_contract("engagement.streaks", ...)`;
     - the export shape: `{current_weeks, longest_weeks, entries: [{kind, starts_at}]}`, with
       no ids;
     - erase leaves another student's rows.
   - Code: `export_streaks`, `erase_streaks`, and their registration with
     `MODELS = ["engagement.StreakLesson"]`. The coverage guard is green again.

7. [ ] **API.**
   - Tests first, in `engagement/tests/test_api.py`:
     - `test_me_includes_zero_streak`;
     - `test_me_includes_streak`: a `held` row seeded through `streaks.record` at
       `timezone.now() - 1h` gives `current_weeks == 1` and `this_week_counted == true`. The
       rule's edge cases stay in the pure tests, which pass `now` explicitly;
     - the existing 403, anonymous and own-only tests stay green.
   - Code:
     - `StreakSerializer`, nested in `MyPointsSerializer` as `streak`.
     - The view passes `services.get_streak(request.user.id)`. Since `MyPointsSerializer`
       serializes a `PointsState`, the view builds a small mapping of both states rather than
       adding a field to `PointsState`.

8. [ ] **Wiring.** In `tests/test_engagement_streak_wiring.py`, modelled on
   `tests/test_engagement_points_wiring.py`:
   - a real `complete_session(held)` gives `current_weeks == 1`;
   - a real late `cancel` by the student, in a later finished week, gives a break.
   - Mutation-check by deleting each new `subscribe` call: each test must fail, then pass with
     the call restored.

9. [ ] **Docs (meta worktree).**
   - `docs/architecture/engagement.md`: add a streaks section.
   - `CLAUDE.md`, D3 table: extend the "`engagement` — points" row to cover streaks (no e2e,
     by design).
   - `ISSUES.md`: one line saying `sched-teacher-no-show` must freeze the week of an upheld
     `teacher_absent`.

## Gates

- The full backend gate, `"${R}/_tools/backend-gate.sh" "${WT}"`, runs `migrate`,
  `makemigrations --check`, `pytest --cov=kaleem --cov=signaling` against the existing floor,
  ruff, the ruff format check and `lint-imports`.
- mypy runs as backend CI runs it.
- `gitleaks-range.sh "${WT}" origin/main..HEAD` must print CLEAN.
- Before handing back, merge `origin/main` in (a merge, never a rebase) and re-run the full
  gate.
- Never edit a coverage floor (`dec-floor-ownership`).

**e2e:** none. No user-facing surface ships. Frozen-time backend tests are the unit's
proof, as its programme entry says.

**Migrations:** `engagement/0003` only. It is additive.

**After deploy:** the conductor runs
`replay_events --handler engagement.streak_lesson_completed`, then
`replay_events --handler engagement.streak_lesson_cancelled`, on staging.

## Risks

- **The owner changes the rule.** The rows store raw facts, so only `compute()` and its tests
  change. If the change needs a new fact (for example, recording teacher cancellations), that
  is a new `Kind` value plus a replay, which is limited by the 90-day log.
- **Event order is not guaranteed.** The facts are per lesson and independent, and the
  verdict is computed at read time, so order never matters.
- **Read cost.** The service reads every row for the student, about 150 a year at three
  lessons a week, over the existing `student` index. That is acceptable until a profile shows
  otherwise. Caching would be a separate unit.
- **Sweep runtime.** The date sweep is about 5,800 dates, and the zone sweep is 8 zones times
  about 100 hours. Both are pure Python and under a second. The streak-property cases make
  about 60 rows each, in memory.
- **`sched-teacher-no-show` arrives with a new event shape.** Engagement ignores unknown
  versions, so nothing breaks. The freeze for upheld reports is that unit's work (`ISSUES.md`).

## Verification

- Each step's named tests fail first and then pass.
- The step 8 mutation checks fail with each `subscribe` call removed.
- The full gate passes on the merged tree.
- `GET /api/v1/engagement/me/` is checked once by hand in the gate container's shell, with a
  seeded student.
