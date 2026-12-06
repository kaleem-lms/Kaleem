---
spec: docs/superpowers/specs/2026-11-22-adm-teacher-onboarding-design.md
status: approved
---

## Setup

**Start only after** `adm-families-and-subscriptions` (`platform.StaffRead`) and
`ntf-email-foundation` (`platform.email.is_delivery_configured`, `EmailNotConfigured`)
are on backend and dashboard `main`.

**Worktrees:** `backend-adm-teacher-onboarding` and `dashboard-adm-teacher-onboarding`,
on `feat/adm-teacher-onboarding` (runbook section 1). Meta changes (the architecture
doc, the D3 row, ISSUES) go in `meta-adm-teacher-onboarding`.

**Gates** run only through `_tools/backend-gate.sh <wt> [pytest args]` and
`_tools/dashboard-gate.sh <wt> [file]`.

**Rules for every step:**

- Write the failing test first.
- Mutation-check every regression test: revert the fix and see red.
- There is no migration. `makemigrations --check` must stay clean.

## Steps

### Backend

1. [ ] **Matcher honours the pool** (`scheduling/matching.py`). Write tests first in
   `scheduling/tests/test_matching_pool.py`:
   - a teacher out of the pool gets `list_offers_for == []`;
   - `is_eligible` is false for them;
   - `accept_offer` refuses them, the same way it refuses any ineligible teacher;
   - a teacher in the pool still gets offers;
   - an existing `TeacherAssignment` keeps working after its teacher leaves the pool.

   Then:
   - add `in_pool` to `_passes_hard_filters`, and make an unknown profile fail closed;
   - pass it from both paths;
   - return `[]` early in `list_offers_for`.

   Fix the fixtures this turns red: give the teachers in `scheduling/tests/conftest.py`
   (`teacher`, `other_teacher`, the arabic teacher) `is_in_pool=True`, plus the direct
   `TeacherProfile.objects.create` calls in the `test_matching_*` files. Mutation:
   drop the filter from each path in turn.
2. [ ] **`set_teacher_in_pool(user_id, in_pool)`** (`identity/services.py`). Tests in
   `identity/tests/test_staff_teachers.py`:
   - sets and clears the flag;
   - idempotent;
   - `NotFoundError` for an unknown id, a non-teacher and an erased teacher.
3. [ ] **Seeds.** Grep `management/commands/seed_*` for every seed whose teacher must
   receive offers (`seed_e2e_matching` at least; check `seed_e2e_family_booking`,
   `seed_e2e_rebook`, `seed_load_*` and `seed basic`). Call
   `identity_services.set_teacher_in_pool(teacher.id, True)` next to their
   `set_teacher_gender`.
   - Extend each seed's existing test to assert the flag.
   - `seed_staging_pool_accounts` keeps `False`; assert that it is unchanged.
   - `seed_staging_pool_lessons` sets `True`, because it accepts a match through the
     pool-gated path; assert that too.
   - Add `ONBOARD_PREFIX = "e2e.onboard."` to `seed_e2e._prune`, with a prune test
     beside the existing ones.
4. [ ] **Create.** Widen `create_teacher_account` and add `staff_create_teacher(full_name,
   email) -> (User, link_sent)`. Tests:
   - normalise with `User.objects.normalize_email`;
   - refuse when `_child_email_in_use` (a primary in any case, or an alias);
   - a name trimmed to 1 to 255 characters;
   - an unusable password, a verified primary `EmailAddress` and `is_in_pool=False`;
   - the link queued via `transaction.on_commit`, asserted with
     `django_capture_on_commit_callbacks`;
   - `EMAIL_DELIVERY_CONFIGURED=False` queues nothing and returns `link_sent=False`;
   - the queued body contains `FRONTEND_URL/reset-password#uid=` and no backend host.

   Keep the existing `test_admin.py` tests green. Mutation: send before commit; skip the
   alias check.
5. [ ] **List and link services.**
   - `staff_list_teachers() -> (list, truncated)`: erased teachers and non-teachers
     excluded, ordered by `full_name`, then `id`, a cap of 200 plus `truncated`, and
     `has_password` taken from `has_usable_password()`.
   - `staff_send_teacher_password_link(user_id)`: raises `ConflictError` when a password
     is set and `EmailNotConfigured` when delivery is off, and uses the 404 rule.

   Add Arabic `msgstr`s for the new messages to `identity/locale/ar/LC_MESSAGES/django.po`
   and compile it.
6. [ ] **DRF status map** (`platform/drf.py`). Map `EmailNotConfigured` to 503. Test it
   in `platform/tests/test_drf.py`: the body is `error_code: email_not_configured`.
7. [ ] **Views, serializers and URLs** (`identity/api/`): `StaffTeachersView` (GET and
   POST), `StaffTeacherView` (PATCH) and `StaffTeacherPasswordLinkView` (POST), all
   `IsStaff`. Each successful response calls `staff_reads.record` with the spec's
   action and subjects. Tests in `identity/tests/test_staff_teachers_api.py`:
   - the permission matrix: anonymous, parent, student and teacher, with no
     `StaffRead` written and nothing changed;
   - every success and error shape in the spec, including `error_code`;
   - the exact `Teacher` field set, with no gender, notes, timezone or last login;
   - one `StaffRead` per success, and none for an empty list;
   - a patched `record` that raises gives 500, with no user created and nothing queued;
   - the versioning test stays green.

   Mutation: remove `IsStaff`; drop one `record` call.
8. [ ] **Backend full gate:** `_tools/backend-gate.sh <backend wt>`. This covers
   migrate, `makemigrations --check`, pytest with coverage at the floor, ruff, format,
   `lint-imports` and mypy if it is in the gate. Do not touch the floor.

### Dashboard

9. [ ] **Schemas, api and queries** (`src/features/admin/teachers/`). Tests first:
   - zod parses every response shape;
   - each mutation invalidates the list query;
   - the pool mutation rolls back on error.
10. [ ] **Catalogue.** Add `src/locales/{en,ar}/staffTeachers.json`, one line in
    `FEATURE_CATALOGUES`. The Teachers link label is `staffTeachers:title`, loaded by the
    `/staff` layout route with `staffFamilies` (no `staff.teachers` in `common.json`). The parity
    and no-static-import tests must stay green. The Arabic copy is a first draft for
    `hg-arabic-review`.
11. [ ] **Components and page.** Build `CreateTeacherForm`, `TeacherList` and
    `TeacherRow`, and `StaffTeachersPage`. Tests:
    - field errors, including the server's `email` error placed on the Email field;
    - both link outcomes;
    - list loading, empty, error with retry and truncated;
    - the checkbox's accessible name contains the teacher's name;
    - Send link on Invited rows only, with the 409 and 503 messages;
    - emails in `<bdi dir="ltr">`;
    - axe clean in both directions.
12. [ ] **Route and staff home.** Add `src/routes/_authed/staff/teachers.tsx`, with a
    loader that awaits the namespace and the lazy component. Regenerate
    `routeTree.gen.ts`. Add the Teachers link to `StaffHomePage`. Route tests:
    - staff render it;
    - non-staff are redirected (the guard).
13. [ ] **Dashboard full gate:** `_tools/dashboard-gate.sh <dashboard wt>`. Record the
    `check-bundle-budget.mjs` before and after figures (Node 22, at most +3,000 bytes).

### e2e and docs

14. [ ] **`e2e/staff-teachers.spec.ts`.** Write both flows from the spec, using
    `uniqueEmail`-style `e2e.onboard.<uuid>@kaleem.test` and the `support/inbox.ts`
    helpers. Add `/staff/teachers` (as `staff`) to `e2e/routes/admin.ts`. Mutation-check
    flow 1 against a build where the PATCH does not persist: the assertion after the
    reload must go red. Run it in an e2e slot if one is free; CI is the authority.
15. [ ] **Meta docs:**
    - `docs/architecture/identity.md`: the staff teacher endpoints, and that the pool
      now gates matching;
    - `docs/architecture/scheduling.md`: the hard filter;
    - a D3 row in `CLAUDE.md` (the staff teachers flows and what they do not prove);
    - one ISSUES line: teachers out of the pool see no explanation.
16. [ ] **Hand-back:** merge `origin/main` (never rebase), rerun both full gates, and
    commit with explicit paths.

## Risks

- **Matching e2e goes red** because a seed teacher is now out of the pool. Step 3 greps
  every seed. If a flow still fails, the missing `set_teacher_in_pool` call is the first
  suspect.
- **Staging matching stops** for teachers who were matched before, until staff tick them
  in. This is intended (Q2). The hand-back says so, so the conductor can tick in any
  staging teacher an owed staging check needs.
- **Shared files** with `adm-families-and-subscriptions` and later admin units:
  `identity/services.py`, `identity/api/{views,urls,serializers}.py`, the `ar` `.po`,
  `StaffHomePage.tsx`, `common.json`, `i18n-namespaces.ts`, `routeTree.gen.ts` and
  `e2e/routes/admin.ts`. Starting after families lands avoids most conflicts. Resolve
  any others by merging, and regenerate `routeTree.gen.ts`, never hand-merge it.
- **The bundle** goes over +3,000 bytes. A single route plus a catalogue measured about
  1,500 bytes for families. If the mutations push past the allowance, drop the
  staff-home description first, then escalate. Never move code into `common`.
- **The mailpit flow is flaky** if another spec clears the same inbox. The address is
  unique per run and `clearInbox` is scoped to it.
- **An owner answer differs** from the proposal on Q1 to Q4. Update the spec before step
  1. Q2 answered "no" removes step 1 and makes the toggle informational, which the spec
  would then have to say.

## Verification

- Every step's tests are red first, then green.
- The mutation checks in steps 1, 4, 7 and 14 go red when their fix is reverted.
- Both full gates are green on the merged `origin/main`.
- The e2e spec is green in CI.
- A manual click-through (D9) happens on staging after deploy:
  1. create a teacher, and see either "not configured" or the mail, depending on
     staging's email setup;
  2. toggle the pool and reload;
  3. confirm a non-staff account is refused.
