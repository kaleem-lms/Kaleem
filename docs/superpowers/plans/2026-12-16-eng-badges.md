---
spec: docs/superpowers/specs/2026-12-16-eng-badges-design.md
status: approved
---

This unit is backend only. It lives in `backend-eng-badges` on branch `feat/eng-badges`,
off backend `origin/main` (71a393e when this plan was written). Meta changes are docs only,
on `feat/eng-badges` in `meta-eng-badges`.

The TDD loop is `_tools/backend-gate.sh "${WT}" kaleem/engagement/tests/<file>.py`. For
each step, write its tests first and see them fail, then write the code. Tests run only
through the gate scripts.

Engagement's tests may not import identity's or scheduling's models (the contract). Build
users with `engagement/tests/conftest.py`, publish through
`events.registry.type_named(...).cls`, and write points and streak facts with
`points.award_points` and `streaks.record`.

## Steps

1. [x] **Catalogue file and loader.** Pure code, no database.
   - Tests first, in `engagement/tests/test_badge_catalog.py`:
     - `test_shipped_catalogue_ids_in_order`: the shipped file's ids equal the spec's rows
       1 to 12, in order.
     - `test_loader_refuses[...]`, parametrized over crafted JSON written to `tmp_path`:
       duplicate id, id `"Bad-Id"`, id longer than 64 characters, unknown criterion,
       target 0, target -1, target `"3"`, empty English name, Arabic description with no
       Arabic script, and `level` target 11.
     - `test_no_denied_words`: whole-word deny list over every name and description in
       both languages.
     - `test_level_targets_exist` (database): every `level` target is a `LevelDefinition`
       number.
   - Code:
     - `kaleem/engagement/badge_catalog.json` with rows 1 to 12, exactly as in the spec
       table.
     - `kaleem/engagement/badges.py` with a frozen `Badge` dataclass,
       `load_catalog(path) -> tuple[Badge, ...]` (raises `ImproperlyConfigured` with the
       offending id) and a module-level `CATALOG`.
     - The level-exists check runs in the test, not at import: the level table is data
       and is not readable at import time.
     - Confirm the Dockerfile copies the JSON into the image. The Dockerfile copies the
       whole tree, so a grep is enough.

2. [x] **Model and migration.**
   - Test first, in `engagement/tests/test_models.py`:
     `test_badge_award_unique_per_student` (IntegrityError when the service is bypassed).
   - Code:
     - `BadgeAward` as in the spec.
     - `makemigrations engagement` gives `0005_badgeaward`, which the conductor confirms.
   - Expected: the personal-data coverage guard
     (`tests/test_personal_data_hooks_cover_every_model.py`) fails until step 6.

3. [x] **Rules: `evaluate`.**
   - Tests first, in `engagement/tests/test_badges.py`:
     - `test_lessons_10_boundary` (9 lessons: no award; 10 lessons: award).
     - `test_streak_boundary` and `test_level_boundary`.
     - `test_misses_earn_nothing`.
     - `test_broken_streak_keeps_award`.
     - `test_evaluate_twice_one_row`.
     - `test_existing_row_does_not_raise` (row inserted directly).
     - `test_other_students_rows_ignored`.
     - `test_empty_level_table_awards_no_level_badge`.
   - Code: `evaluate(student_id, *, now) -> list[str]` makes one `Count` over
     `PointsEntry(reason=lesson_delivered)` and calls `points.state_for` and
     `streaks.state_for`. It compares the result with `CATALOG` and writes with
     `BadgeAward.objects.bulk_create(..., ignore_conflicts=True)`. It returns the ids that
     were newly reached and not already held, read back after the insert.
   - A `_criteria(student_id, now) -> dict[str, int]` helper is shared with step 5.

4. [x] **Handler wiring.**
   - Tests first, in `engagement/tests/test_handlers.py`:
     - `test_held_awards_first_lesson_points_handler_alone` and
       `test_held_awards_first_lesson_streak_handler_alone`, each through
       `events.deliver(id, handler=...)`.
     - `test_absent_evaluates_nothing`.
     - `test_gone_student_awards_nothing`.
   - Then `backend/tests/test_engagement_badges_wiring.py`, modelled on
     `test_engagement_points_wiring.py`, with real `booking.complete_session`:
     - `test_tenth_delivered_lesson_awards_lessons_10` (9 close-outs: absent; 10: present).
     - `test_absence_as_tenth_does_not_award`.
   - Code: call `badges.evaluate(student_id, now=timezone.now())` at the end of
     `on_session_completed` and of `on_session_completed_streak` when the kind is `held`.
     Do not touch the cancellation handler.
   - **Mutation:** remove the call in each handler in turn. The matching single-handler
     test goes red. Remove both and the wiring test goes red.

5. [x] **Service and endpoint.**
   - Tests first, in `engagement/tests/test_badges_api.py`:
     - `test_student_gets_full_catalogue_in_order`.
     - `test_earned_at_and_capped_progress`.
     - `test_arabic_names_with_accept_language_ar`.
     - `test_no_student_profile_403`.
     - `test_anonymous_403` (DRF's unauthenticated 403 under session auth).
     - `test_removed_id_hidden` (an award with an unknown id is not listed).
     - `test_body_holds_no_other_user_data`.
   - Code:
     - `BadgeState` and `badges.states_for(user_id, now)`.
     - `services.get_badges(user_id, *, now=None)`, added to `__all__`.
     - `BadgeSerializer` and `BadgesSerializer`.
     - `MyBadgesView` at `path("badges/", ..., name="badges")`.
     - The 403 msgid with its Arabic draft in `engagement/locale/ar/LC_MESSAGES/django.po`.
   - **Mutation:** hard-code `"en"` and the Arabic test goes red.

6. [x] **Personal data.**
   - Tests first, in `engagement/tests/test_personal_data_badges.py`:
     - `test_export_shape` (with a removed id present, and no row ids).
     - `test_erase_idempotent`.
   - Code: `export_badges` and `erase_badges` in `personal_data.py`, registered as
     `engagement.badges` over `["engagement.BadgeAward"]`. The coverage guard goes green
     again.

7. [x] **Backfill command.**
   - Tests first, in `engagement/tests/test_award_badges_command.py`:
     - `test_awards_from_existing_rows`.
     - `test_second_run_awards_nothing` (asserts the printed counts).
     - `test_students_without_rows_untouched`.
   - Code: `management/commands/award_badges.py`. It evaluates the distinct student ids
     found in `PointsEntry` and `StreakLesson`, each student in its own transaction, and
     prints `evaluated N students, awarded M badges`.

8. [x] **Docs** (meta worktree):
   - `docs/architecture/engagement.md` gets a Badges section: the catalogue file and its
     rules (ids are never renamed; a removed id is hidden but kept), the data model, the
     endpoint, the personal data, and the backfill.
   - The `CLAUDE.md` D3 table gets the row `engagement — badges | ❌ by design`, naming
     the wiring test and pointing to `eng-dashboard-ui` for the flow.

9. [x] **Full gate and hand-back.**
   - Run `_tools/backend-gate.sh "${WT}"`: migrate, makemigrations check, pytest with
     coverage at the floor, ruff, format and lint-imports. Never edit the floor.
   - Merge `origin/main` (never rebase) right before hand-back.
   - Re-run the full gate.
   - Commit with explicit paths.

## Risks

- **Handler coupling.** A bug in `evaluate` rolls back the points line or the streak fact
  of the same event. The bus retries, but those writes are delayed. Mitigation: evaluation
  only reads and inserts with conflicts ignored, and steps 3 and 4 cover the error paths.
  Fallback, if review objects: move evaluation to a third subscription and make the
  backfill command a nightly beat job that catches events evaluated out of order. That
  version needs an amended spec.
- **Order of handlers.** Each handler evaluates after its own commit, so whichever runs
  second sees both writes. Step 4 tests each handler alone, which covers both orders.
- **Catalogue edits after approval** must not rename ids. Step 8 documents the rule. The
  shipped-ids test makes an unintended rename fail.
- **Deploy window.** Events handled by the old colour make no awards. The post-deploy
  `award_badges` run makes them up (spec, Expand/contract).
- **Migration number clash** with another engagement unit. Engagement has one unit active
  at a time, and the conductor renumbers during the freshness check.

## Verification

- Each step: its focused gate run goes red before the code and green after. Re-run the
  mutation checks named in steps 4 and 5, plus `>=` to `>` (step 3 boundary goes red) and
  the unique constraint removed (step 2 and the twice test go red).
- The whole unit: the full backend gate is green, and `lint-imports` shows no contract
  change.
- Staging (conductor, after deploy): run `award_badges` once and see a non-zero count for
  the pool students who already have delivered lessons. A second run reports 0 awards.
- e2e: none in this unit (spec, Test plan). The flow belongs to `eng-dashboard-ui`.
- Time budget: no e2e time is added. The gate time grows by the new tests only, about 60
  tests.

## Deviations from the plan as built

- `load_catalog(path, *, level_numbers=None)` takes the seeded level numbers as an
  argument. The shipped file is checked against the real table by
  `test_level_targets_exist`; the crafted `level` 11 refusal passes the numbers in.
- The wording fix at approval: the streak descriptions state the actual rule, and the
  `level_10` description says "the highest level" because "top" is on the deny list.
- `leaderboard`'s serializer guard (`test_a_field_named_for_a_person_is_refused_by_the_serializers`)
  bans the field names `id` and `name`; it now skips the two badge serializers, which carry a
  catalogue badge's id and name, never a person's.
- The streak handler's evaluation is tested with an earlier held week (so a 2-week run
  forms) because the streak handler alone writes no ledger line.
- The CLAUDE.md D3 row is returned to the conductor rather than edited here.
