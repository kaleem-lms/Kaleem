---
spec: docs/superpowers/specs/2026-12-14-ana-parent-dashboard-design.md
status: approved
---

# Plan: ana-parent-dashboard

Branch `feat/ana-parent-dashboard` in `backend`, `dashboard` and meta, using worktrees
`kaleem-worktrees/{backend,dashboard,meta}-ana-parent-dashboard` (runbook section 1). Gates
run only through `_tools/backend-gate.sh` and `_tools/dashboard-gate.sh`. **No migration,
no dependency change, no ADR, no floor edit** (dec-floor-ownership).

Every step is TDD: write the named test, see it fail, then write the code. Every
regression test is mutation-checked: revert the fix, see it fail, restore it.

## Steps

### Backend (`backend` worktree)

1. [ ] **Service: `analytics.services.get_family_overview`.**
   - Tests first, in `kaleem/analytics/tests/test_family_overview.py`, reusing and
     extending `tests/conftest.py`'s `world` fixture with a parent linked through
     `ParentStudent`. They cover spec tests 1–7:
     - `test_two_children_in_family_order`
     - `test_other_family_never_appears` (shared teacher, earlier lesson in family B)
     - `test_co_parents_both_see_child`
     - `test_teacher_parent_sees_only_children`
     - `test_cancelled_and_completed_are_never_next_running_lesson_is`
     - `test_query_count_constant_one_vs_three_children`
     - `test_due_session_credit_does_not_trip_write_guard`, which builds a
       `SessionCredit` with `after_cycle_end` before the current cycle and asserts no
       `SessionCreditApplication` row exists afterwards.
   - Code: frozen `NextLesson` and `ChildOverview` dataclasses. The function is
     `get_children` to get ids in order, then `get_users` for names, then
     `next_session_per_child`. Add it to `__all__` under `@read_only`. The existing
     `test_services_contract.py` then also covers it.
   - Mutation checks:
     - Drop the `child_ids` scoping and use `upcoming_sessions` instead:
       `test_other_family_never_appears` goes red.
     - Call `scheduling_services.get_quota` per child inside the function:
       `test_due_session_credit…` goes red with `AnalyticsWriteRefused`.
2. [ ] **Endpoint: `GET analytics/family/`.**
   - Tests first, in `kaleem/analytics/tests/test_family_overview_api.py`:
     - exact response keys (child and `next_lesson`), times as ISO UTC;
     - student-only user gets 403, teacher-only user gets 403, anonymous gets 403;
     - a parent with no children gets `{"children": []}`;
     - `POST` gets 405;
     - no `@` in any string value;
     - cross-family through HTTP.
   - Code: `FamilyOverviewSerializer` in `api/serializers.py`, and `FamilyOverviewView` in
     `api/views.py`. The view uses `IsAuthenticated` and refuses with DRF `PermissionDenied`
     when `identity_services.get_parent_profile(user.id)` is None. Add
     `path("family/", …, name="family-overview")` in `api/urls.py`.
     `test_api_versioning_is_enforced.py` stays green because the route sits under the
     `analytics/` include.
   - Mutation check: remove the parent-profile check, and the student-only test goes red.
3. [ ] **e2e fixture.**
   - In `kaleem/identity/management/commands/seed_e2e.py`, add five accounts owned by
     `home-family.spec.ts` alone, each with its own comment block:
     - `e2e.home.parent@` (ParentProfile), linked to two children:
       `e2e.home.childa@` and `e2e.home.childb@` (StudentProfile);
     - `e2e.home.teacher@`;
     - `e2e.home.emptyparent@` (ParentProfile, no children).
   - New `kaleem/scheduling/management/commands/seed_e2e_home_family.py`. It follows
     the `seed_e2e_rebook` pattern and the scheduling-owned precedent of
     `seed_e2e_assessment_lessons`. It is DEBUG-guarded, atomic and convergent:
     - the parent gets a FAMILY dev plan (`grant_dev_subscription(parent,
       plan_type=FAMILY)`);
     - child A gets an interest and availability, is matched to the home teacher, claims a
       weekly time and generates sessions;
     - child B gets no interest and no availability (e2e_seeds rule 2), so no lesson but
       a covered quota.
   - Append one line, `seed_e2e_home_family`, to `config/e2e_seeds.txt`.
   - Test first, in `kaleem/scheduling/tests/test_seed_e2e_home_family.py`:
     - running twice converges;
     - child A has a SCHEDULED future session;
     - child B has none;
     - `get_quota(childB).remaining == plan.sessions_per_cycle`, which pins the number the
       e2e asserts;
     - `get_quota(childA).remaining` equals the value the e2e asserts.
   - Measure that value before hardcoding it. Four weekly sessions fill a 30-day dev cycle,
     so the expected value is 0.
4. [ ] **Full backend gate:** `_tools/backend-gate.sh <wt>`. This runs migrate, the
   makemigrations check (expected empty), pytest with coverage, ruff and lint-imports.

### Dashboard (`dashboard` worktree)

5. [ ] **API and query** in `src/features/analytics/family/`.
   - Tests first: `api.test.ts` (the zod schema accepts the spec payload and rejects a
     payload missing `next_lesson`) and `queries.test.tsx` (`useFamilyOverview` calls
     `analytics/family/`). Mirror `src/features/admin/overview/{api,queries}.test.*`.
   - Code: `api.ts` and `queries.ts`. Export them from `src/features/analytics/index.ts`.
6. [ ] **`ChildCard` and `FamilyChildren` panel.**
   - Tests first, `FamilyChildren.test.tsx`:
     - loading has `aria-busy`;
     - error shows the alert, and Retry refetches;
     - no children shows the empty state, with a link to `/family`;
     - two children give two `h3` cards;
     - a card with no lesson reads "No lesson booked";
     - a card's next lesson shows the date in `Intl` form, the subject and the teacher;
     - the four quota states (count, 0 with reset date, 404 `no_entitlement` with a
       `/billing` link, any other error);
     - `queryByRole(/join/i)` is null;
     - Arabic plus `dir="rtl"` renders the `ar` strings.
   - Code: `ChildCard.tsx` uses `useQuota(child.id)` and `isNoEntitlementError` from
     `@/features/booking`. `src/features/home/FamilyChildren.tsx` renders the cards as an h3
     list under the Family h2. Styles use semantic token utilities only.
   - Mutation checks:
     - pass `undefined` instead of `child.id` to `useQuota`, and the count test goes red;
     - render the session's join link, and the no-Join test goes red.
7. [ ] **Wire it.**
   - `src/features/home/sections.ts`: the `parent` entry gets `Panel: FamilyChildren`.
   - `src/routes/_authed/index.tsx`: the loader loads `familyHome` when
     `me.profiles.includes("parent")`.
   - Add the new catalogue `src/locales/{en,ar}/familyHome.json` and register it in
     `FEATURE_CATALOGUES` (`src/lib/i18n-namespaces.ts`).
   - Tests first, in the existing `src/routes/_authed/index.test.tsx` (Home's
     suite): "the parent section mounts FamilyChildren" and "the loader loads
     familyHome for a parent, not for a student". The `i18n-namespaces` and
     locale-parity tests stay green.
   - Mutation check: drop the profile condition, and the route test goes red.
8. [ ] **e2e `e2e/home-family.spec.ts`**, plus `e2e/accounts/home-family.ts`, which reuses
   the emails from the seed's constants. Two flows:
   1. A two-child parent: both cards; child A's subject, teacher and lessons left (the
      seed-pinned value); child B's "No lesson booked" and the plan count. Reload, and
      the same data shows. No element with the name Join in the Family section. Axe in
      both themes, asserting that color-contrast was evaluated. `scrollWidth <=
      clientWidth` at 430×932.
   2. An empty parent: "No children linked yet", and the link lands on `/family`.
   - Mutation check against a local run (runbook section 2, e2e slot):
     - hide card B, and flow 1 goes red;
     - render a Join link, and flow 1 goes red.
   - Budget: about 25 s.
9. [ ] **Full dashboard gate:** `_tools/dashboard-gate.sh <wt>`. This runs tsc, lint,
   coverage, build and the built-CSS check. Before committing, grep the built CSS for any
   class name that appears only in a comment (Tailwind v4 emits utility names it finds in
   prose).

### Meta (`meta-ana-parent-dashboard`)

10. [ ] **Docs.**
    - `docs/architecture/analytics.md`: the new read, the endpoint, and why quota stays
      out of analytics.
    - One line in `ISSUES.md`: "billing `get_session_allowance` writes (credit application)
      inside a read; analytics cannot call `get_quota`". This is the D10 note, not a fix.
    - The D3 row text goes to the conductor (`_ops/d3-ana-parent-dashboard.md`), because
      `CLAUDE.md` is the conductor's to edit.
11. [ ] **Hand-back** (runbook section 3):
    - merge `origin/main`, never rebase;
    - re-run the full gates;
    - run `gitleaks-range.sh`;
    - run the floor-touch grep;
    - write the hand-back block, which says `needs: none`.

## Risks

- **Shared-file conflicts** with `ana-student-dashboard` and `ana-teacher-dashboard`.
  - All three edit `sections.ts`, the `index.tsx` loader, `i18n-namespaces.ts`,
    `analytics/services.py` (`__all__`), `analytics/api/{urls,views,serializers}.py`,
    `seed_e2e.py` and `e2e_seeds.txt`.
  - Each edit is additive and one entry wide. Resolve them by keeping both sides
    (e2e_seeds: dependency order).
- **`get_quota` inside analytics.** This is the trap the spec avoids. Test 7 and its
  mutation check guard against it coming back.
- **Quota fan-out.** There is one request per child. A family is small, and the cache is
  shared with `/schedule`. If a family with many children ever shows up, the fallback is
  a batched quota endpoint in scheduling, in a separate unit.
- **The e2e lessons-left value** depends on how many weekly occurrences a 30-day dev cycle
  holds. Step 3 pins it in a backend test before the e2e hardcodes it, so a drift fails the
  backend test with a clear message, not a flaky e2e.
- **Timezone.** The card formats `starts_at` in the browser's zone. CI and staging run UTC,
  so the e2e asserts the subject and teacher, not a clock time.
- **`ana-dec-parent-quota` answered No.** Drop step 6's quota states, `useQuota`, step 3's
  quota assertions and the e2e's lessons-left lines. No other step changes.

## Verification

- Per step: the named tests are red, then green, then the mutation check is red again.
- Whole unit:
  - both full gates rc=0;
  - `lint-imports`: 0 broken, no new contract edge;
  - the e2e flows appear by name in the CI log;
  - `gitleaks-range` is CLEAN.
- After deploy, D9 substitute:
  - an agent Playwright click-through on staging with a pool parent of two children, in
    both themes, Arabic RTL and 320 px;
  - the parent sees no Join anywhere on Home.
- Owed, not blocking: `hg-arabic-review` for `familyHome`.
