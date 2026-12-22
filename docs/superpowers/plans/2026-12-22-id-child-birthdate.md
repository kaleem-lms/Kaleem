---
spec: docs/superpowers/specs/2026-12-22-id-child-birthdate-design.md
status: draft
---

- Worktrees `backend-id-child-birthdate` and `dashboard-id-child-birthdate`, branch
  `feat/id-child-birthdate`, off `origin/main` (runbook section 1).
- TDD loop: `_tools/backend-gate.sh "${WT}" <test file>` and
  `_tools/dashboard-gate.sh "${WT}" <test file>`. Write each step's tests first and see them red.
- No migration. `makemigrations --check` in the gate proves it.

## Steps

### Landing 1: backend (`kaleem/identity`)

1. [ ] **One date rule.** Move the body of `RegisterSerializer.validate_birthdate` into a
   module-level `validate_birthdate(value)` in `api/serializers.py`, used through `validators=`
   by sign-up and by the new fields. `TestRegisterBirthdate` stays green unedited, with one test
   added for the 120-year edge.
2. [ ] **Create with a date.** Tests in `test_services.py` and `test_api_children_invites.py`:
   - `create_child(..., birthdate=d)` stores it. The function saves with
     `update_fields=["full_name", "password"]`, so pass the date to `create_user`; the test reads
     the row back from the database.
   - `POST children/` stores a valid date; today is accepted; tomorrow and 121 years ago give 400
     on `birthdate` and create no user; an adult date gives 201.
   - Without the field: 201 and no date. Name it as the previous-bundle test; landing 2 flips it.
3. [ ] **`has_birthdate` in `GET children/`** and `ChildResponseSerializer`. Tests: false, then
   true; no `birthdate` key and no ISO date in the raw body.
4. [ ] **Set it once.** `services.set_child_birthdate(parent_user_id, student_profile_id,
   birthdate)`: `_get_own_child`, then one conditional
   `User.objects.filter(pk=..., birthdate__isnull=True).update(...)`, and `ConflictError` when it
   changed no row. `ChildSetBirthdateSerializer`, `ChildBirthdateView`, and
   `children/<int:student_profile_id>/birthdate/` in `api/urls.py`. Tests:
   - 200 and stored; 400 empty, future, too old; 401/403 signed out.
   - Another parent's child, an unknown id, and the child calling for themselves: 404.
   - A second call: 409, `error_code` `conflict`, the first date kept.
   - Two linked parents (rows made directly): the second gets 409.
5. [ ] **What it switches.** In `messaging/tests`: a parent reads their undated child's chat;
   after `set_child_birthdate` with an adult date the parent has no access; with an under-18 date
   the parent still reads. In `identity/tests`: `get_adult_user_ids` before and after, and the
   user admin's change form has `birthdate` (the staff correction path).
6. [ ] **Seeds.** `seed_e2e.py`:
   - A `CHILD_BIRTHDATE` (2016-01-01) for the children passed to `_link_guardian`. Two stay
     undated on purpose, with a comment: `BOOKED_STUDENT_EMAIL` (the prompt's sweep; the
     messaging specs describe it as undated) and `LB_CHILD_EMAIL`.
   - A new pair `e2e.birthdate.parent` and `e2e.birthdate.child`, linked, the child undated.
     `_account` already resets the birthdate on every run, so a reseed restores the prompt.
     Update "Seeded 75 e2e accounts" and its test to 77.
   - `seed_staging_pool_accounts.py`: the student is converged to no birthdate, so the staging
     check can be repeated. Test: a drifted date is cleared.
   - `seed_load_accounts.py`: no change (API load only, and undated already means under 18).
7. [ ] **Text and comments.** The Arabic `msgstr` for the 409 message in
   `identity/locale/ar`; the lines saying parent-created children have no birthdate
   (`services.get_adult_user_ids`, `engagement/tests`).
8. [ ] Full backend gate.

### Landing 1: dashboard (`src/features/identity`, `src/features/home`)

9. [ ] **Schema and API.** Extract `birthdateSchema` from `registerSchema`; use it in
   `addChildSchema` and a new `setChildBirthdateSchema`. `Child.has_birthdate?: boolean`,
   optional because the previous API omits it. `identityApi.setChildBirthdate` and
   `useSetChildBirthdate`, which refetches the children on success and on a 409. Tests in
   `schemas`, `api` and `queries`.
10. [ ] **`AddChildForm`.** The date field (`type="date"`, `autoComplete="off"`), with the hint
    placed before it in reading order: `Field` owns the input's `aria-describedby`, and `src/ui`
    is not this unit's to change (in the dialog the hint is the `DialogDescription`). Add `birthdate` to the hand-built no-password payload;
    the test asserts the exact body on both branches. Also: empty and future dates are refused
    with no request, and the server's `birthdate` error shows under the field.
11. [ ] **`SetChildBirthdateDialog` and the row prompt in `ChildrenCard`.** Follow
    `ChangeChildEmailDialog`. Prompt only when `has_birthdate === false`; absent and true show
    nothing. Tests: success, field error, 409, network failure keeps the value, focus on the row
    after Save (the trigger has unmounted, SC 2.4.3), the child's name in the button's accessible
    name, axe.
12. [ ] **`MissingBirthdateNotice` on Home**, mounted in `FamilyChildren` above the list. Tests:
    one missing, none missing, field absent, loading, error, axe. `FamilyChildren.test.tsx` must
    now mock the children read.
13. [ ] **Text** in `family.json` and `familyHome.json`, `en` and `ar`. The parity and key-usage
    tests are the gate.
14. [ ] **e2e.**
    - Fill the date in `family.spec.ts` and `inbox.spec.ts` (every UI path that adds a child).
      In `family.spec.ts`, after the reload, assert the new row has no Add date of birth button.
    - `child-birthdate.spec.ts` as `birthdateParent` (`e2e/accounts/identity.ts`), `retries: 0`
      because the save cannot be undone without a reseed. Anchor each "prompt is gone" assertion
      on the child's visible row first, so an unloaded page cannot pass.
    - `{ path: "/family", as: "guardian" }` in `e2e/routes/identity.ts`.
15. [ ] Full dashboard gate.

### Landing 2: contract (backend only, after landing 1 is live on staging)

16. [ ] Branch `feat/id-child-birthdate-required`. Flip step 2's previous-bundle test to 400 on
    `birthdate` and see it red, make the field required in `ChildCreateSerializer`, and add the
    date to every `POST children/` in `test_api_children_invites.py` and
    `test_password_policy.py` (otherwise their 400s pass for the wrong reason). Full gate.

### Close-out

17. [ ] `docs/architecture/identity.md`: `create_child`, `set_child_birthdate`, `has_birthdate`,
    the set-once rule and staff correction. Text for the conductor: the D3 `identity — family`
    row and a journal line. The spec is `shipped` only after landing 2.

## Risks

- **A wrong date cannot be undone by the parent**, and an adult one ends their reading of the
  chats. The hint says so before saving; staff can correct it.
- **A tab opened before landing 1 and still open after landing 2** gets a 400 for a field it
  does not show. Nothing is created, and a reload fixes it. Accepted: production is not live.
- **Seeded children gaining a date** could turn a spec red that relied on none. An under-18 date
  gives the same answers as none, so treat a red spec as a finding.
- **The Home notice adds a read** of the children list. It fails silently by design; the Family
  page shows the load error.
- **Conflicts:** `identity/services.py`, `seed_e2e.py` and its account count are shared with
  other units. Recount at the freshness step.

## Verification

- Mutation checks, each seen red and then restored: drop `birthdate__isnull=True` (the second
  set must fail its test); drop the date from `create_user`; drop `birthdate` from the
  no-password payload; make the set endpoint return 200 without writing (the e2e must fail after
  the reload).
- Gates: both full gates, then `_tools/gitleaks-range.sh "${WT}" origin/main..HEAD` in each
  worktree. CI runs the e2e suite and is the authority.
- Staging (D9, dec-d9-substitute), with the unit's pool parent: the prompt on Home and
  `/family` in both themes, in Arabic and at 320px; set a date; reload; add a child with a date.
  After landing 2, a `POST children/` without a date answers 400.
