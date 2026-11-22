---
spec: docs/superpowers/specs/2026-11-22-eng-leaderboards-design.md
status: draft
---

**Nothing here starts until the owner answers the spec's open questions.** If the answer to Q1 is
"none in v1", this plan is void and the spec closes as abandoned. If a later answer changes a
value (the cohort, the period, the minimum size, the age rule), change the constant and its test.
The structure does not change.

The unit uses two worktrees: `backend-eng-leaderboards` and `dashboard-eng-leaderboards`. Each is
on branch `feat/eng-leaderboards` off `origin/main` (runbook section 1). Meta is docs only: the
D3 row and the arch doc.

The TDD loops are:

- `_tools/backend-gate.sh "${WT}" kaleem/<app>/tests/<file>.py`
- `_tools/dashboard-gate.sh "${WT}" src/<path>.test.tsx`

Each step writes its tests first and sees them red, then writes the code. Mutation-check every
guard named below: revert the line, see red, restore it.

## Steps

### Backend

1. [ ] **Identity: `get_adult_user_ids`.**
   - Tests first, in `identity/tests/test_services.py`:
     - `test_adult_on_18th_birthday`
     - `test_not_adult_day_before`
     - `test_null_birthdate_never_adult`
     - `test_feb29_birthdate_non_leap_year` (checked on 28 Feb and on 1 Mar)
     - `test_one_query_for_many_ids` (`django_assert_num_queries(1)`)
   - Code: `identity/services.py`. Compute the 18th birthday date in Python, then run
     `filter(id__in=..., birthdate__lte=cutoff)`. It returns a set and never returns the
     birthdate.

2. [ ] **Model and migration.**
   - Tests first, in `engagement/tests/test_models.py`:
     - `test_one_open_membership_per_student` (an IntegrityError on a second pending or
       active row; an `ended` row plus a new row is fine)
     - `test_open_alias_unique`
     - `test_alias_number_range` (99 and 1000 refused)
     - `test_ended_requires_ended_at`
   - Code:
     - `LeaderboardMembership` as in the spec, with `Status` and `EndedReason` as
       TextChoices.
     - `ALIAS_NOUNS` in `engagement/leaderboard.py`: about 30 keys, lowercase ASCII.
     - `makemigrations engagement` gives `0003_leaderboardmembership`. Use the number the
       conductor allocates; rename if `eng-streaks` took it first.
   - Personal-data guard: `tests/test_personal_data_hooks_cover_every_model.py` goes red until
     step 6 registers the model. That is expected.

3. [ ] **Membership service** (`engagement/leaderboard.py`).
   - Tests first, in `engagement/tests/test_leaderboard_membership.py`:
     - `test_adult_joins_active`
     - `test_no_birthdate_child_with_parent_goes_pending`
     - `test_minor_without_parent_refused` (`LeaderboardNeedsParentError`)
     - `test_join_twice_conflict`
     - `test_leave_idempotent`
     - `test_cancel_pending`
     - `test_parent_approve`
     - `test_parent_approve_without_request_conflict`
     - `test_parent_decline`
     - `test_parent_remove_active`
     - `test_other_parent_not_found`
     - `test_alias_clash_retried` (patch the draw to collide twice)
     - `test_alias_exhausted_503` (six clashes)
     - `test_rejoin_gets_new_row_and_needs_consent_again`
   - Code:
     - `join`, `leave`, `membership_state`, `approve`, `decline_or_remove`.
     - Typed errors in `engagement/errors.py` (or alongside), each subclassing the platform
       exceptions with its `error_code`. No bare `except`: catch `IntegrityError` only, around
       the alias insert.

4. [ ] **Board service.**
   - Tests first, in `engagement/tests/test_leaderboard_board.py`:
     - `test_month_boundary_utc` (points at 23:59:59.999999 on the last day are out; points
       at 00:00 on the first day are in)
     - `test_ties_share_rank_ordered_by_alias`
     - `test_top_ten_plus_me`
     - `test_zero_point_member_listed`
     - `test_too_few_at_four_not_at_five`
     - `test_level_board_only_my_level`
     - `test_pending_and_ended_excluded`
     - `test_minor_dropped_when_consenting_parent_unlinked`
     - `test_minor_dropped_when_consented_by_null`
     - `test_query_count_constant` (`django_assert_num_queries` with 5 members and with 30
       members must match)
   - Code: `board(user_id, kind, *, now) -> Board`, a frozen dataclass.
     1. Read the open memberships.
     2. Filter them with `identity_services.get_parents_of_students(...)`, one batch call.
     3. Sum `PointsEntry` for the month in one grouped query.
     4. For the level board, one all-time grouped query plus the level table.
   - The constants live at the top of the module and are each named by a test:
     `MIN_BOARD_SIZE = 5`, `TOP_N = 10`.

5. [ ] **API.** These go in `engagement/api/{views,serializers,urls}.py`, mounted under the
   existing `engagement/` include.
   - Tests first, in `engagement/tests/test_leaderboard_api.py`:
     - one test per row of the spec's API table, asserting `error_code`
     - `test_teacher_only_403`
     - `test_anonymous_unauthenticated`
     - `test_csrf_enforced_on_post_and_delete` (`APIClient(enforce_csrf_checks=True)`)
     - `test_unknown_board_400`
     - `test_no_names_or_emails_in_any_body`, parametrised over every endpoint. It searches
       `json.dumps(resp.data)` for every seeded `full_name` and email. Mutation check: add
       `full_name` to the entry serializer, and the test must go red.
   - Code:
     - Messages use `pgettext_lazy("error action", ...)`.
     - Add the Arabic entries to `engagement/locale/ar/LC_MESSAGES/django.po`. Only `.po`
       files are committed (as in the existing file).
     - `tests/test_api_versioning_is_enforced.py` stays green with no allowlist change.

6. [ ] **Personal data.**
   - Tests first, in `engagement/tests/test_personal_data.py`:
     - `assert_hooks_honour_contract("engagement.leaderboard", ...)`
     - `test_export_student_rows_no_ids`
     - `test_export_parent_consents`
     - `test_erase_child_deletes_own_rows_only`
     - `test_erase_parent_nulls_consented_by_and_child_drops_off_board`
   - Code: `export_leaderboard` and `erase_leaderboard` in `engagement/personal_data.py`,
     registered alongside `engagement.points`.

7. [ ] **e2e fixtures.**
   - Add the accounts in `identity/management/commands/seed_e2e.py` (a shared file; append
     only):
     - `e2e.lb.adult@` (adult birthdate, never a member at seed time);
     - five `e2e.lb.memberN@` (adult, active, distinctive `full_name`s);
     - `e2e.lb.parent@` and `e2e.lb.child@` (linked, child with no birthdate).
   - Write `engagement/management/commands/seed_e2e_engagement.py`. It refuses to run when
     DEBUG=False. It converges: delete these accounts' memberships and points, then rebuild
     5 active members with fixed aliases and this month's points, through the services and
     `points.award_points`.
   - Add one line to `config/e2e_seeds.txt`.
   - Test: `engagement/tests/test_seed_e2e_engagement.py` (runs twice, same state).

8. [ ] **Full backend gate**: `_tools/backend-gate.sh "${WT}"`, which runs migrate,
   `makemigrations --check`, pytest with coverage, ruff, ruff format and lint-imports. mypy
   runs in CI; run it locally if the gate image has it. Do not touch `fail_under`.

### Dashboard

9. [ ] **Schemas, queries and catalogue.**
   - `src/features/engagement/schemas.ts` (zod) and `queries.ts` (TanStack Query; the
     mutations invalidate membership and board).
   - `locales/{en,ar}/leaderboard.json`, holding the copy and the alias nouns under
     `alias.<key>`.
   - One line in `FEATURE_CATALOGUES`.
   - Tests:
     - `schemas.test.ts` (rejects an entry with an unexpected `full_name` key: use
       `.strict()`)
     - the existing parity, key-usage and terminology tests, which must pass with the new
       namespace
     - `i18n-namespaces.test.ts`, which must stay green (no static import)

10. [ ] **Leaderboard page.**
    - Add `src/routes/_authed/leaderboard.tsx`, whose loader awaits
      `loadNamespace("leaderboard")`, and `-pages/LeaderboardPage.tsx`.
    - Tests first, in `leaderboard.test.tsx`:
      - one test for each state: loading, error per `error_code`, not member, blocked,
        pending, member with both tabs, too few, and the leave confirmation
      - an RTL render
      - jsdom axe
      - the "You" label present as text
    - The alias is rendered as `t("alias.<noun>")` and `Intl.NumberFormat(lng)` on the
      number.

11. [ ] **Nav.**
    - Add the `Trophy` item with `requires: "student"` to `src/features/shell/nav.ts` (a
      shared file; a conflict is resolved by merge, never by dropping the other unit's
      item).
    - Test: `nav.test.ts` shows it to a student and hides it from teacher-only and
      parent-only users.
    - **Grep the e2e suite for nav item counts** (as with the call bar) and update any that
      hardcode one.

12. [ ] **Family consent.**
    - `src/features/engagement/components/ChildLeaderboardConsent.tsx`, rendered per child
      in `Family.tsx`. The `/family` loader also loads `leaderboard`.
    - Tests first: none, pending (approve, decline), active (remove behind a `Dialog`), and
      the 404 path.

13. [ ] **e2e.**
    - Write `e2e/accounts/engagement.ts` and `e2e/leaderboard.spec.ts` with the spec's 2
      flows.
    - Flow 1 asserts the alias row and `expect(page.locator("body")).not.toContainText(name)`
      for every seeded member name. Mutation check: render `full_name` in a dev-only build
      of the row, and the flow must go red.
    - Flow 2 drives the child's request, then the parent's approval in a second context,
      then the child's reload.
    - Add `/leaderboard` to the existing sweeps where they list authed routes: `reflow`,
      `touch-targets` and the rendered-contrast routes, if those specs enumerate routes.

14. [ ] **Full dashboard gate**: `_tools/dashboard-gate.sh "${WT}"` (Node 22). It runs tsc,
    lint, coverage, build, the bundle budget and the built-CSS check. The initial JS must
    grow by 3,000 bytes or less against `origin/main`; quote both numbers in the hand-back.

### Meta

15. [ ] **Docs.**
    - Add the D3 table row "`engagement` — leaderboards ✅ 2 flows" to `CLAUDE.md`, saying
      what the flows do not prove (no real-browser check of a minor's own sign-in path
      beyond the seeded child).
    - Add a leaderboard section to `docs/architecture/engagement.md`.
    - Add the ISSUES line for parent notification of requests, owed to the `ntf` stream.

16. [ ] **Hand-back.**
    - `git merge --no-edit origin/main` in each worktree (never rebase), then re-run both
      full gates.
    - Run `gitleaks-range.sh` and the floor-touch grep (runbook section 3).
    - The hand-back block lists `migration engagement/0003`, the new seed, and the shared
      files touched.

## Risks

- **The owner says no or changes the design.** Most of the code is the board's rules, so a
  changed answer is usually a constant. Q1 "no" voids the plan.
- **Migration number collision with `eng-streaks`.** The conductor allocates it. If it
  collides anyway, renumber before hand-back; never merge two leaf migrations.
- **Name leak through a side channel.** The board must not carry names, avatars (`initials`)
  or user ids. Guards: the API body test, the strict zod schema, and the e2e DOM assertion.
  All three are mutation-checked.
- **Small-cohort re-identification.** The minimum size is 5. Inside a small family or
  teacher circle an alias may still be guessable from a known lesson count. The month-only
  period limits this, and the spec states it rather than claiming anonymity.
- **Bundle.** Only the nav icon and the item reach the entry chunk. If `Trophy` pushes past
  the allowance, use an icon already imported by the shell before asking for headroom.
- **Shared files** (`nav.ts`, `seed_e2e.py`, `Family.tsx`, `family.tsx`, `e2e_seeds.txt`).
  Append only, and merge rather than rebase. A conflict on another unit's lines is an
  escalation.
- **Merge gate.** This unit merges after `msg-privacy-docs` (DPIA addendum, counsel) and
  `ana-foundation`. It can be built and reviewed before they land.

## Verification

- Each step's named tests go red first, then green. The guards named above are each
  mutation-checked, and each result is quoted in the hand-back.
- Both full gates pass on the merged-with-main head.
- CI e2e shows `leaderboard.spec.ts` in the run log.
- The manual click-through on staging (D9) covers:
  - adult join and leave;
  - a child's request, then the parent's approval and removal;
  - Arabic and RTL in both themes;
  - a 360px width.
- The Arabic copy and alias nouns are batched for `hg-arabic-review` before the spec closes.
