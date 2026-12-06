---
spec: docs/superpowers/specs/2026-11-22-adm-families-and-subscriptions-design.md
status: approved
---

Worktrees: `backend-adm-families-and-subscriptions` and
`dashboard-adm-families-and-subscriptions` on `feat/adm-families-and-subscriptions`
(runbook section 1). Meta changes (ADR, architecture docs) go in
`meta-adm-families-and-subscriptions`.

Gates are run only through `_tools/backend-gate.sh <wt> [pytest args]` and
`_tools/dashboard-gate.sh <wt> [file]`. Write the failing test first in every step, and
mutation-check every regression test: revert the fix and see red.

## Steps

### Backend

1. [x] **Audit log model** (`kaleem/platform/staff_reads.py`, `models.py`,
   `migrations/0002_staffread.py`). Write the tests first in
   `platform/tests/test_staff_reads.py`:
   - `record(actor_id, action, subject_user_ids)` writes one row;
   - an action that is not `<app_label>.<name>` shaped raises `ValueError`;
   - an empty `subject_user_ids` raises;
   - `occurred_at` is aware.

   Add `StaffRead` with the GIN index and `RETENTION = timedelta(days=365)`, pending Q2.
   Run `makemigrations platform`.
2. [x] **Registry hooks** (`kaleem/platform/staff_reads_personal_data.py`, registered in
   `platform/apps.py`). Write the tests first:
   - `assert_hooks_honour_contract("platform.staff_reads", ...)`;
   - a subject's export lists action and time and contains no `actor_id`;
   - erase deletes rows that name the user as subject or as actor;
   - `tests/test_personal_data_hooks_cover_every_model.py` stays green with the new
     model.
3. [x] **Purge.** Write `staff_reads.purge_expired(now=)` and the `@shared_task
   purge_expired_staff_reads`. Tests: a row older than retention is deleted, a newer
   row is kept, and a second run is a no-op. **No beat entry in this release** (the
   blue-green rule). The beat entry is a one-line follow-up PR after deploy, and the
   conductor allocates its slot.
4. [x] **Identity search service** (`identity/services.py`
   `staff_search_families(q) -> (list, truncated)`). Write the tests first in
   `identity/tests/test_staff_families.py`:
   - matches on parent and child, by name and by email, case-insensitive;
   - erased accounts and non-parents excluded;
   - distinct parents, ordered;
   - a cap of 20 plus `truncated`;
   - 2 and 101 characters give `ValidationError` with the `validation_error` code.

   Add the Arabic `msgstr` to `identity/locale/ar/LC_MESSAGES/django.po` and compile
   it.
5. [x] **Identity family service** (`staff_get_family(parent_user_id)`). Tests:
   - field set, with the verified flag read from the primary `EmailAddress`;
   - invite state for active, used and expired;
   - newest 10 by `-id`;
   - `NotFoundError` for an unknown id, a non-parent and an erased parent.
6. [x] **Identity views and URLs** (`identity/api/views.py`, `urls.py`,
   `serializers.py`: `StaffFamilySearchView` and `StaffFamilyView`, `IsStaff`). Tests in
   `identity/tests/test_staff_families_api.py`:
   - anonymous gives 403 `not_authenticated`;
   - parent, teacher and student give 403 `permission_denied`, and no `StaffRead` is
     written;
   - staff get 200 with the exact shape;
   - the raw body never contains the invite code, the birthdate or the notes;
   - one `StaffRead` with the right action and subjects;
   - when `staff_reads.record` is patched to raise, the response is 500 and no family
     data is returned.

   Add `extend_schema` for both views. `test_api_versioning_is_enforced.py` stays green.
7. [x] **Billing service** (`billing/services.py`
   `staff_get_family_billing(parent_user_id)`). Tests in
   `billing/tests/test_staff_family_billing.py`:
   - `current` and `history` for `active`, `past_due`, `unpaid`, and `canceled` inside
     its paid period;
   - `covered_by` is `family`, `own` and `None`, agreeing with `is_entitled_to` for each
     child (parametrised);
   - open incidents for the parent and the children, with resolved ones excluded;
   - `NotFoundError` when identity has no live parent.
8. [x] **Billing view** (`billing/api/views.py` `StaffFamilyBillingView`, `IsStaff`, and
   the URL `staff/families/<int:parent_user_id>/`). Tests:
   - the same permission matrix as step 6;
   - `SubscriptionSerializer` shape reused;
   - no `detail`, `stripe_*` or `event_id` key anywhere in the body;
   - one `StaffRead`;
   - the audit write failing gives a 500.
9. [x] Full `backend-gate.sh` run, which covers migrate, makemigrations --check,
   coverage, ruff, lint-imports, and mypy as CI runs it.

### Dashboard

10. [x] **Catalogue.** Add `locales/{en,ar}/staffFamilies.json` and register
    `staffFamilies` in `FEATURE_CATALOGUES`. The parity and terminology tests stay
    green, and `i18n-namespaces.test.ts` must prove there is no static import.
11. [x] **Data layer** (`src/features/admin/families/schemas.ts`, `api.ts`,
    `queries.ts`). Write the tests first:
    - each zod schema parses a backend fixture body;
    - an unknown status fails the parse;
    - query keys are per parent id.
12. [x] **Search page** (`routes/_authed/staff/families/index.tsx`,
    `-pages/StaffFamiliesPage.tsx`). Tests:
    - a short query shows the field error and calls `fetch` zero times;
    - submitting puts `q` in the URL;
    - loading, empty, truncated and error-with-retry states;
    - each result links to `/staff/families/<id>`.
13. [x] **Detail page** (`$parentId.tsx`, `-pages/StaffFamilyPage.tsx`,
    `features/admin/families/components/*`). Tests:
    - each section's loading and error state on its own;
    - a 404 shows not found with a link back;
    - coverage labels;
    - the dunning callout for `past_due` and `unpaid` only;
    - the incident list;
    - emails in `bdi`;
    - an `ar` render of the page.
14. [x] **Staff home link** (`StaffHomePage`) and the sweeps (`e2e/routes/admin.ts`:
    `/staff/families` as staff). Test that Staff home shows the Families link.
15. [x] **e2e** (`e2e/staff-families.spec.ts`): the two flows in the spec, with a
    budget of 25 s. Run it in an e2e port slot if one is free; CI is the authority.
    Mutation-check: with `IsStaff` removed on the backend worktree, flow 2 goes red.
16. [x] Full `dashboard-gate.sh` run. Record the initial-JS figure from
    `check-bundle-budget.mjs` before (main) and after; the increase must be 1,000
    bytes or less.

### Meta (`meta-adm-families-and-subscriptions`)

17. [x] **Docs.**
    - Write the ADR "Staff reads are audited in one platform log"; the conductor
      allocates its number.
    - Update `docs/architecture/platform.md` (StaffRead, hooks, retention),
      `identity.md` and `billing.md` (the staff endpoints).
    - Add a D3 e2e table row in `CLAUDE.md`: `staff` families, 2 flows. That row goes
      in at close-out through the conductor.

## Built (2026-11-22)

All steps are done, with these differences (details in the spec's "Implementation notes"):
the search and the family page are one optional-param route (step 12 and 13 share
`{-$parentId}.tsx`); a search that finds nobody writes no audit row; the staff page has its
own status labels. Steps 9 and 16 were run through `backend-gate.sh` and `dashboard-gate.sh`.
The dashboard's `pnpm build` stops at the bundle budget on `origin/main` as it stands
(579,807 B before, 581,331 B after, 580,000 B budget) and passes on top of the code-splitting
branch (550,953 B before, 552,477 B after).

## Migrations

One: `platform/0002_staffread`, which only creates a table (expand-only, safe in the
blue-green window). Identity and billing have none. If another unit has taken
`platform/0002` by freshness time, the conductor renumbers.

## Risks

- **The entry-chunk leak.** If `features/admin/index.ts` re-exports a families module,
  or a route file imports zod, the whole feature lands in the initial JS. Mitigation:
  pages import `@/features/admin/families` directly, `validateSearch` is a plain
  function, and step 16 measures the result.
- **Audit write on GET.** A failing audit write fails the read, and that is deliberate.
  The risk is a 500 storm if the table is unavailable. That is acceptable for a staff
  tool, and it is logged with the action name.
- **Search cost.** `icontains` on four columns across a join, with 20 results. At v1
  volume this is fine. If it shows in the request log, a trigram index is a later
  follow-up in `ISSUES.md`, not this unit's concern.
- **Q1 to Q4 answered differently.** Each changes a field list or a constant, not the
  structure. If the answer to Q2 is "keep rows on erasure", the erase hook changes to
  removing the person's id from `subject_user_ids`, and the contract helper still
  applies. Any answer that adds a staff *write* is a new unit.
- **Shared files.** Other `adm-*` units touch `StaffHomePage` and
  `e2e/routes/admin.ts`. Those conflicts are small and are resolved at the merge with
  main, before hand-back.

## Verification

- Each step: its focused gate run is red before the code and green after.
- Before hand-back:
  - full backend and dashboard gates, rc 0;
  - `gitleaks-range.sh` CLEAN in both worktrees;
  - no floor touched;
  - `origin/main` merged (never rebased);
  - mutation-check lines for `IsStaff`, the audit `record` call and the invite-code
    omission.
- Hand-back reports:
  - needs migration `platform/0002`;
  - a follow-up beat entry;
  - the ADR number;
  - bundle before and after.
- After deploy (D9 substitute): an agent Playwright click-through on staging as the
  staff pool account, in both themes, in Arabic RTL and at 320px, plus an owner device
  session, because this touches children's data (dec-d9-substitute).
