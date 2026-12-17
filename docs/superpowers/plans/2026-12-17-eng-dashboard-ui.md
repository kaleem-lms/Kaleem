---
spec: docs/superpowers/specs/2026-12-17-eng-dashboard-ui-design.md
status: approved
---

Three repos, one branch name `feat/eng-dashboard-ui` in each:

- backend: `kaleem-worktrees/backend-eng-dashboard-ui`, off `origin/main` (39f916d when
  written);
- dashboard: `kaleem-worktrees/dashboard-eng-dashboard-ui`, off `origin/main` (706100f);
- meta (docs only): `kaleem-worktrees/meta-eng-dashboard-ui`.

TDD loops: `_tools/backend-gate.sh "${WT}" <test path>` and
`_tools/dashboard-gate.sh "${WT}" <test path>`. Write each step's tests first and see
them fail, then the code. No migration. No dependency change. Floors are not touched
(`dec-floor-ownership`).

Engagement's tests may not import identity's or scheduling's models: build people with
`engagement/tests/conftest.py` (`make_student`, `make_parent`, `make_teacher`, `link`).

## Steps

### Backend

1. [ ] **Parent read pair.**
   - Tests first, `kaleem/engagement/tests/test_student_progress_api.py`:
     - `test_linked_parent_gets_child_progress_and_badges`: both bodies equal the child's
       own `me/` and `badges/` responses (child with ledger lines, a streak fact and an
       award, written with `points.award_points`, `streaks.record`, `badges.evaluate`);
     - `test_parent_who_is_a_student_gets_the_childs_numbers`;
     - `test_student_reads_own_id`;
     - `test_refused_alike[...]`, parametrized: unlinked parent, teacher, staff, another
       student, a parent's own id (no student profile), an unused id; every case 404
       with an identical body;
     - `test_anonymous_refused`;
     - `test_badges_in_arabic` (`HTTP_ACCEPT_LANGUAGE="ar"`);
     - `test_declared_fields_only` (exact key sets, no name, email or id).
   - Code: `StudentProgressView` and `StudentBadgesView` in `engagement/api/views.py`,
     one shared `_readable_student(request, student_id)` guard (self or
     `identity_services.is_parent_of`, then `get_student_profile`, else
     `NotFoundError(pgettext_lazy("error resource", "Student"))`); reuse
     `MyEngagementSerializer` and `BadgesSerializer`; two paths in `api/urls.py`
     (`students/<int:student_id>/`, `students/<int:student_id>/badges/`).
   - msgid: if `makemessages` shows `"Student"` (`error resource`) new to engagement's
     catalogue, add it with an Arabic draft and compile as engagement's `.po` workflow
     already does.
   - Mutation checks: drop the `is_parent_of` clause (the refused cases go red); pass
     `request.user.id` to the services (`..._gets_the_childs_numbers` red).

2. [ ] **e2e accounts.** In `identity/management/commands/seed_e2e.py`, three verified
   accounts beside the `CLOSEOUT_*` block: `e2e.badge.teacher@kaleem.test` ("E2E Badge
   Teacher"), `e2e.badge.student@kaleem.test` ("E2E Badge Student") and
   `e2e.badge.parent@kaleem.test` ("E2E Badge Parent"), the parent linked to the student.
   Extend identity's existing seed test with the three rows and the link.

3. [ ] **Lesson seed** (`scheduling/management/commands/seed_e2e_badge_lesson.py`,
   modelled on `seed_e2e_close_out`, not refactoring it: D10).
   - Test first, `scheduling/tests/test_seed_e2e_badge_lesson.py`: after `seed_e2e`
     and this seed, the student has exactly one lesson that started 20 minutes ago,
     scheduled, whose `may_complete` is true for the teacher; the other generated lessons
     are in the future; a second run converges to the same state after the lesson was
     closed; DEBUG=False refuses.
   - Code: pool teacher on `quran`, the claim, then the first generated lesson moved to
     `now - 20 min`. Weekly window: first `git grep -n "WINDOW\|SLOT_TIME\|weekday" --
     'kaleem/*/management/commands/seed_e2e*.py'`, and pick a day and hour none uses
     (Monday, `weekday=2`, 21:00 to 23:00 UTC was free at 39f916d).
   - Manifest: append `seed_e2e_badge_lesson` to `config/e2e_seeds.txt`.

4. [ ] **Ledger seed** (`engagement/management/commands/seed_e2e_badges.py`).
   - Test first, `engagement/tests/test_seed_e2e_badges.py`: nine `lesson_delivered`
     lines on source ids in a reserved range (`9_100_000 + n`, apart from the leaderboard
     seed's `9_000_000`), awards exactly `first_lesson` and `lessons_5`, `get_badges`
     shows `lessons_10` at 9 of 10; a run after a tenth line and a `lessons_10` award
     converges back; DEBUG=False refuses.
   - Code: delete the student's `PointsEntry`, `StreakLesson` and `BadgeAward` rows, write
     the nine lines with `points.award_points`, then `badges.evaluate`. Append
     `seed_e2e_badges` to the manifest.

5. [ ] **Fixture wiring**, `backend/tests/test_engagement_badge_fixture_wiring.py` (the
   top-level tests may import scheduling and engagement): run `seed_e2e`, both new seeds,
   then `booking.complete_session(teacher, lesson.id)` (held) under the eager bus;
   `get_badges` shows `lessons_10` earned. Mutation check: start the ledger seed's
   source ids at the seeded lesson's id, and the award goes missing (red).

6. [ ] **Backend full gate**: `_tools/backend-gate.sh "${WT}"` (migrate,
   `makemigrations --check`, pytest with coverage, ruff, format, `lint-imports`).

### Dashboard

7. [ ] **Data layer** in `src/features/engagement/`.
   - Tests first: `schemas.test.ts` (both schemas parse the backend's example bodies;
     an extra field fails; `level` and `next_level` nullable), `api.test.ts` (no id hits
     `engagement/me/` and `engagement/badges/`, id 7 hits `engagement/students/7/` and
     `.../badges/`), `queries.test.tsx` (keys `["engagement","progress","me"]` and
     `["engagement","progress",7]`, same for badges).
   - Code: `progressSchema`, `badgeSchema`, `badgesSchema`; `getProgress`, `getBadges`;
     `useProgress`, `useBadges`.

8. [ ] **Catalogue.** `src/locales/{en,ar}/achievements.json`, one line in
   `FEATURE_CATALOGUES`. The parity gate (keys, Arabic plural forms, placeholders, Arabic
   script) is the test. Arabic is a draft.

9. [ ] **`ProgressSummary` and `ProgressCard`.**
   - Tests first, `components/ProgressCard.test.tsx`: skeleton with `aria-busy`; error
     shows "Try again", which refetches only this query; streak 0, 1 and 5 (plural
     forms, Arabic digits under `ar`); "This week counts"; "Longest" only when larger;
     `level: null` shows points only; `next_level: null` shows "Highest level" and no
     `progressbar`; the bar's label and values; the link to `/achievements`.
   - Code: the two components, `Meter role="progressbar"`, token utilities only.

10. [ ] **Learning panel block.** `StudentDashboardPanel.test.tsx` gains: the fourth
    `h3` is "Your progress", after Last report; an engagement error leaves the sessions
    rendered. Code: mount `ProgressCard` there.

11. [ ] **`BadgeList` and the page.**
    - Tests first: `components/BadgeList.test.tsx` (file order kept; earned has a
      `<time dateTime>` and "Earned on"; not earned has a `progressbar` named "9 of 10";
      icons `aria-hidden`); `routes/_authed/achievements.test.tsx` (own mode reads
      `me/`; parent mode with `?student=7` reads `students/7/` and titles the page with
      the child's name from a cached family overview, "Achievements" without it; a 404
      shows "These achievements aren't available" and no list; a non-student without
      `student` is redirected to `/`; `validateSearch` drops a bad id).
    - Code: `src/routes/_authed/achievements.tsx`, `-pages/AchievementsPage.tsx`,
      `components/BadgeList.tsx`; regenerate `routeTree.gen.ts` (the build does it).

12. [ ] **Nav and parent line.**
    - Tests first: `features/shell/nav.test.ts` (Achievements for a student, not for a
      teacher or a parent-only account); `features/analytics/family/ChildCard.test.tsx`
      (the progress line per child; the link is `/achievements?student=<id>` with the
      child's name in an `sr-only` span; a failed progress read shows a short error in
      the line and the rest of the card still renders).
    - Code: one `NAV_ITEMS` entry after Leaderboard (`Award` icon,
      `requires: "student"`); the line in `ChildCard` using `ProgressSummary` compact;
      the Home route loader adds `loadNamespace("achievements")` for students and
      parents.

13. [ ] **e2e.**
    - `e2e/accounts/engagement.ts`: `badgeTeacher`, `badgeStudent`, `badgeParent`, with
      the seed's emails and names and the usual drift comment.
    - `e2e/achievements.spec.ts`, `mode: "serial"`, the two flows in the spec. Flow 1
      finds the lesson from the API response (as `close-out.spec.ts` does); if a retry
      finds it already closed it skips the click and asserts the outcome. The wait for
      the award is `expect.poll` over `page.reload()` plus the "Ten Lessons" item's
      "Earned on" text, 20 s budget, then one more reload. Flow 2's unlinked parent is
      `closeoutParent`, paired with the positive on the same locator.
    - `e2e/routes/engagement.ts`: `{ path: "/achievements", as: "student" }`.
    - Before writing, `git grep` the suite for anything that counts nav links or Home
      `h3`s for a student (`shell.spec.ts`, `home-learning.spec.ts`,
      `feature-catalogues.spec.ts`) and update a count that the new entry or block
      breaks.
    - Mutation checks, each on a rebuilt bundle against the real stack: `BadgeList`
      ignoring `earned_at` (flow 1 red); parent mode reading `me/` (flow 2 red).
      Optional locally in an e2e port slot; CI is the authority.

14. [ ] **Dashboard full gate**: `_tools/dashboard-gate.sh "${WT}"` (tsc, lint,
    coverage, build, built-CSS colour check).

### Meta (docs, on the meta branch at landing)

15. [ ] `CLAUDE.md` D3: a row "`engagement` — progress UI (eng-dashboard-ui)" ✅ 2 flows,
    stating what is and is not covered (as in the spec), and the three engagement rows
    that say "belongs to `eng-dashboard-ui`" point at it.
    `docs/architecture/engagement.md`: the parent read pair and the UI.
    `docs/architecture/analytics.md`: the Learning panel's reserved block is filled.

16. [ ] **Hand-back**: freshness check, clean tree, `_tools/gitleaks-range.sh` per repo,
    the floor-touch grep, and the hand-back block with each mutation check's red line.

## Risks

- **The award is asynchronous.** It arrives through the real worker after the close-out
  commits, so flow 1 polls with reloads (20 s). If CI is slower, raise the bound in the
  spec rather than adding sleeps.
- **Seeds sharing the database.** A weekly window another seed uses would hand this
  teacher a second offer (`e2e_seeds.txt` rule 2); step 3 checks first. The ledger seed's
  reserved id range keeps clear of real lesson ids (step 5 proves it).
- **Shared files:** `seed_e2e.py`, `e2e_seeds.txt`, `nav.ts`, `ChildCard.tsx`,
  `StudentDashboardPanel.tsx`, `routes/_authed/index.tsx`, `i18n-namespaces.ts`,
  `routeTree.gen.ts`, `CLAUDE.md`. Conflicts at freshness are line appends; take both.
- **Existing e2e that count things** (step 13) may need one number changed. Changing a
  count is not lowering coverage; say so in the hand-back.
- **Per-child requests on the parent's Home:** one progress read per child. Families are
  small; if it shows up in the reflow or performance runs, note it in `ISSUES.md`, not
  here.
- **Arabic copy** is a draft (`hg-arabic-review`, deferred).

## Verification

- Each step: its tests red first, then green; each listed mutation check red with the
  change reverted.
- Whole: both full gates green, `lint-imports` unchanged in contract count, e2e green in
  CI with both new flow names in the log, the Arabic, reflow and axe sweeps green with
  `/achievements` in them.
- D9 (`dec-d9-substitute`): after deploy, the agent Playwright click-through on staging
  with the pool accounts in both themes, Arabic and 320px.
