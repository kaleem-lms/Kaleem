---
spec: docs/superpowers/specs/2026-12-06-lb-password-policy-design.md
status: draft
---

> **Publication hold (ADR-0045 §4).** This plan is not pushed or merged to the public meta repo
> until the backend change has deployed.

Worktrees: `backend-lb-password-policy`, `dashboard-lb-password-policy` and
`meta-lb-password-policy`, each on `feat/lb-password-policy` (runbook §1). Gates run only
through `_tools/*.sh`, one at a time. Never print a password: check seed passwords with code
that reports pass or fail only.

## Steps

### Backend

1. [ ] **Base on the dependency.** In the backend worktree, run `git merge --no-edit
   fix/ci-scanner-drift` (local branch). Confirm `_set_new_password` and
   `kaleem/identity/tests/test_password_validation.py` are present. Then run a focused gate on
   that file: green.
2. [ ] **Red: the configuration and the policy, with real settings.** Create
   `kaleem/identity/tests/test_password_policy.py`. Do not use `override_settings`. It
   contains:
   - `test_validators_are_the_standard_four`. It asserts the four `NAME`s,
     `min_length == 10` and `user_attributes == ("email", "full_name")`, read through
     `password_validation.get_default_password_validators()`.
   - Parametrized API tests (`APIClient`), using the following payloads:
     - 9 characters;
     - `password123`;
     - `1234567890`;
     - the email local part plus one digit, with a local part of at least 10 characters
       (verified: `abdulrahman1` is refused for `abdulrahman@example.com`, and a doubled
       local part passes, so do not double it).

     Run them against each path:
     - `identity/register/` (`password`): 400, and no `User` row;
     - `identity/children/` (`password`): 400, and no child;
     - `identity/children/<id>/set-password/` (`password`): the old password still checks;
     - `identity/me/password/` (`new_password`): the old password still checks;
     - `identity/password/reset/confirm/` with a valid uid and token (`new_password`): the old
       password still checks.

     Each response asserts `error_code == "validation_error"` and the field key.
   - `test_ten_strong_characters_are_accepted` (register).
   - `test_refusal_is_arabic_with_accept_language_ar`: the `password` message contains Arabic
     script (`[\u0600-\u06FF]`).
   - `test_existing_short_password_still_signs_in`: `create_user(password=<6 chars>)`, then
     `POST identity/login/` returns 200. This one is green from the start, and it guards
     against anyone adding validation to sign-in.

   Everything but the last is red: no validators are configured yet.
3. [ ] **Green.** In `config/settings/base.py`, beside the ALLAUTH block, add
   `AUTH_PASSWORD_VALIDATORS` with a short comment that names the spec. Also check that
   `test.py` does not override it.
4. [ ] **Red: one minimum, one message.** Add `test_too_short_reports_the_policy_minimum`,
   which sends 7 characters to each path and expects the field message to state 10. It is red
   because the serializers' `min_length=8` answers first, with DRF's "at least 8".
5. [ ] **Green.** Remove `min_length=8` from the five new-password serializer fields in
   `kaleem/identity/api/serializers.py` (spec, API delta). Run a focused gate on
   `kaleem/identity/tests/`. Fix only the fixtures that now fail on a validating path (identity
   API and service tests). On 2026-12-06 there were 170 sub-10-character literals across 60 test
   files, and most go through `create_user`, which does not validate. Leave those untouched
   (D10). Use one module-level constant per test file, not a sweep.
6. [ ] **Red then green: the e2e seed.** In `kaleem/identity/tests/test_seed_e2e.py`, add
   `test_e2e_password_meets_the_policy_for_every_seeded_account`. After `call_command("seed_e2e")`,
   it calls `validate_password(E2E_PASSWORD, user=u)` for every `User`. It passes today (verified
   2026-12-06). Mutation-check it: point the assertion at a 9-character literal and see it go red,
   then restore it.
7. [ ] **Red then green: the staging pool.** In `kaleem/platform/tests/test_seed_staging_pool.py`,
   add a test where a 16-digit numeric password on stdin raises `CommandError`. Neither the
   message nor the captured stdout/stderr contains it. Then, in
   `seed_staging_pool._password`, after the length check, call
   `password_validation.validate_password(password)` and re-raise as
   `CommandError("The pool password does not meet the password policy: " + " ".join(messages))`.
   Django's messages never echo the password. Leave the existing 16-character check in place.
   Existing tests in that file that feed a weak password get compliant ones.
8. [ ] **Full backend gate** (`backend-gate.sh <wt>`). It covers coverage, ruff, format,
   `lint-imports`, `makemigrations --check` (expects no migration) and mypy as ci.yml runs it.
   Commit `feat(identity): enforce the password policy at every password write`.

### Dashboard

9. [ ] **Red.** In `src/features/identity/schemas.test.ts`, write one parametrized test per
   new-password schema (register, addChild, setChildPassword, changePassword, resetPassword)
   that refuses 9 characters and accepts 10, plus a test that `addChildSchema` still accepts
   `password: ""`. Then write server-field-error tests where none exist:
   - `RegisterForm.test.tsx`: a 400 `{password: [msg], error_code: "validation_error"}` shows
     `msg` in the password field's `role="alert"`, with `aria-invalid`;
   - the same in `AddChildForm.test.tsx`;
   - `new_password` in the reset-password page's test.
10. [ ] **Green.** In `schemas.ts`, export `PASSWORD_MIN_LENGTH = 10` and use it in the five
    schemas. Update the `addChildSchema` comment ("otherwise min 8"). Raise the test fixture
    passwords that now fail the schema (`schemas.test.ts`, `RegisterForm.test.tsx`, and any form
    test that submits through zod), and nothing else. Run focused gate runs per test file
    (`dashboard-gate.sh <wt> <file>`, capped at 2 workers).
11. [ ] **e2e.** Add `e2e/password-policy.spec.ts`, signed out, with no fixture:
    - English: on `/register`, fill a `uniqueEmail()` and `password123`, then submit. The
      password input has `aria-invalid="true"`, its described-by text matches `/common/i`, and
      the URL is still `/register`.
    - Arabic (`kaleem-locale=ar` init script, as `validation-i18n.spec.ts` does): the same, with
      the message matching Arabic script and no Latin letters.

    In `validation-i18n.spec.ts`, rename the test and change `format(8)` to `format(10)`.
    Mutation-check: with `AUTH_PASSWORD_VALIDATORS = []` in the local e2e Django, the English
    flow goes red. Run locally on an e2e slot (runbook §2) if one is free. CI is the authority.
12. [ ] **Full dashboard gate** (`dashboard-gate.sh <wt>`, Node 22). Check the bundle delta
    against the +3,000-byte budget. Commit `feat(identity): ten-character minimum on every
    new-password form`.

### Meta and hand-back

13. [ ] **Docs.** Update the following:
    - `docs/architecture/identity.md`: a "Password policy" paragraph covering the four
      validators, the helper, no forced change, and seeds;
    - `CLAUDE.md` D3 table: the `identity` rows gain the two password-policy flows (meta,
      conductor lands);
    - `ISSUES.md`: nothing, because no weakness stays open.
14. [ ] **Hand-back.** In each submodule worktree, `git merge --no-edit origin/main` (never a
    rebase). Then re-run the full gates and run the runbook §3 five checks (gitleaks range, no
    floor touched). The hand-back block must state that the backend contains
    `fix/ci-scanner-drift`, which has to land first.

## Risks

- **The dependency changes shape or lands late.** This unit has no helper of its own. If
  `fix/ci-scanner-drift` drops `_set_new_password`, stop and escalate rather than re-implement
  it.
- **The staging pool password may fail the policy.** It is private and this unit never reads
  it. After deploy, the conductor's next `seed_staging_pool` run (password over stdin, as
  today) is the check: it either seeds or prints the policy refusal, never the password. If it
  is refused, the fallback is to rotate the pool password (the conductor owns credentials).
- **Fixture churn.** Fixtures that go through `create_user` do not validate. Only validating
  paths need new fixtures, so the change stays scoped to identity tests. If a red test appears
  outside identity, fix its fixture, not the policy.
- **Similarity false refusals.** If a name-derived password is refused, it is working as
  intended. The e2e register flow uses `password123`, which is common, so it does not depend on
  the similarity ratio.
- **The Arabic wording** of Django's messages is Django's, and the wrapper sentence's wording
  is the dependency's. The `hg-arabic-review` gate owns the wording. Tests assert script, not
  words.

## Verification

- Every red test is seen red before its code, and the steps 6 and 11 tests are
  mutation-checked.
- Full backend and dashboard gates are green, `makemigrations --check` is clean, and floors are
  unchanged.
- e2e: the two new flows and the updated i18n flow are green in CI.
- Manual click-through on staging after deploy (D9): on `/register`, `password123` is refused
  under the field in English and Arabic. Changing an existing account's password to a 10+
  character strong one succeeds, and that account's old sign-in worked before the change.
