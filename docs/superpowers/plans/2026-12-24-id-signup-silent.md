---
spec: docs/superpowers/specs/2026-12-24-id-signup-silent-design.md
status: approved
---

Branch `feat/id-signup-silent` in backend, dashboard and meta. No migration, no dependency, no infra
change, no environment variable, no floor edit. Mutation-check every regression test (revert, see
red, restore, note the failure line). Commit messages and comments describe the control only.

`id-parent-sign-in-scope`, `id-staff-second-factor` and `sec-hardening-batch-1` touch
`identity/services.py`, `api/views.py`, `emails.py`, the `.po` file and `test_api_auth.py`. Put new
tests in new files, keep edits to those files small, and merge `origin/main` before handing back.

## Steps

### Backend (`backend-id-signup-silent`)

1. [ ] **Tests first**, new `kaleem/identity/tests/test_signup_silent.py`, with
   `ACCOUNT_EMAIL_VERIFICATION = "mandatory"` and a cleared cache:
   - one parametrized case per row of the spec's table: mail template, recipient, and the holder's
     row, password, name and profiles unchanged. For the two "not held" rows, a new account exists;
   - a held address typed in another case is held, and the mail goes to the stored spelling;
   - a new address typed in mixed case is stored in lower case and signs in typed either way;
   - new and held: equal status, `resp.content` and headers (apart from the typed values, which are
     the same here), and no `id`;
   - for each bad field (email format, email over 254 characters, birthdate, time zone, account type,
     common password, password similar to the email or name): the same 400 body for a new and a held
     address, no mail, nothing counted;
   - one `PASSWORD_HASHERS[0].encode` call and one `send_templated_email.delay` call in both cases;
   - race: with the lookup patched to miss once, an address taken in between gives the 201 answer and
     the holder's mail, not an error;
   - an erased account's placeholder address as input: the same 201, and the worker suppresses it;
   - `EMAIL_DELIVERY_CONFIGURED = False`: the same 201 in both cases, nothing in `mailoutbox`.
2. [ ] **Tests first** for the limit, same file, at `base.py`'s real rate:
   - the fourth valid sign-up in a day for a held address: same answer, no mail; another address is
     unaffected; the next window sends again;
   - spelling variants share one count; invalid forms are not counted;
   - a new account at an exhausted count still gets its verification mail;
   - with `cache_outage`: 503 `rate_limit_unavailable` for a new and a held address, no account, no
     mail. Extend `test_sign_up_refuses_during_an_outage_only_when_the_limit_is_on` in
     `test_account_throttles.py`: an invalid form still gets 400, a valid one 503.
   - add `register-email` to `_ATTEMPT_LIMITS` in `tests/test_local_settings.py`, and assert `3/day`.
3. [ ] **Tests first**, new `kaleem/identity/tests/test_account_exists_email.py`, en and ar: subject,
   `lang`/`dir`, Arabic copy in both parts with no English left, `/login` on the button and
   `/forgot-password` in the body, each absolute and alone on its line in the text part, no address,
   no name and nothing typed; the holder's language wins over the request's.
4. [ ] Implement:
   - `services.py`: split `register_user` into `_new_account(...)` (all checks, then
     `_set_new_password` on an **unsaved** `User`, so it validates and hashes once) and
     `_save_account(user, account_type)`. `register_user` keeps its signature and result; tests in
     several modules use it.
   - `services.sign_up(...) -> None`: `_new_account` with the email in lower case; reserve
     `AttemptLimit("register-email", normalise_email(email), strict=True)`; `_address_holder(email)`;
     if free, save in a savepoint, create the primary unverified `EmailAddress` and send the
     confirmation. On `IntegrityError`, look up once more and continue as held. If held and the
     reservation was granted, `_tell_address_holder`.
   - `_address_holder`: verified `EmailAddress` first, then `User.email`, both `iexact`. Both queries
     run every time.
   - `_tell_address_holder`: the spec's table, reusing `_send_child_activation`'s two mails.
   - `emails.send_account_exists(*, to, locale)` and the three templates.
   - `RegisterSerializer`: drop `validate_email`, add `max_length=254`. `RegisterView`: call `sign_up`,
     answer from `validated_data`; drop `id` from `RegisterResponseSerializer`; update the summary.
   - `ResendVerificationView`: `.order_by("-primary", "id")`, with a test in
     `test_api_resend_verification.py`.
   - `register-email` in `base.py` (`3/day`), `local.py` and `test.py` (`1000/day`).
   - Arabic in identity's `django.po`. "A user with this email already exists." stays: staff teacher
     creation uses it.
   - Replace `test_register_duplicate_email_returns_400` in `test_api_auth.py`.
5. [ ] Measure once, by hand, in the gate image with the real Argon2 hasher and `.delay` stubbed: the
   median of 50 sign-ups for new addresses and 50 for held ones. Put both numbers in the hand-back.
   Expected difference: a few milliseconds. If it is over 10 % of the total, stop and report.
6. [ ] `_tools/backend-gate.sh` full run. Then mutation checks: restore the serializer's lookup; move
   the hash after the lookup; send to the typed address; drop the reservation; count an unverified
   alias as held. Each must turn a named test red.

### Dashboard (`dashboard-id-signup-silent`)

7. [ ] **Tests first:** `RegisterForm.test.tsx`: `onSuccess` gets the typed email when the response has
   a different one; replace the duplicate-email test with a server format error on the email field.
   `verify-pending.test.tsx`: the new copy with the email, links to `/login` and `/forgot-password`,
   no axe violations, and the Arabic copy.
8. [ ] Implement: `RegisterForm.tsx`, `api.ts` (`register` returns nothing, drop `RegisterResponse`),
   `VerifyPendingPage.tsx`, `auth.checkInbox` and `auth.verifyPendingBody` in `en` and `ar`
   `common.json`.
9. [ ] e2e flow in `e2e/inbox.spec.ts` as the spec describes, on `uniqueEmail("register")` (pruned by
   the next seed). Compare the text of `main` and the API's status and body between the two sign-ups;
   `clearInbox` before the second. The second sign-up uses another name; assert the mail does not hold
   it. No new fixture or account. Update the file's header.
10. [ ] `_tools/dashboard-gate.sh` full run. e2e locally if a slot is free, else CI is the first run;
    say which. Mutation: with the backend refusing a used address again, the flow must go red.

### Meta (`meta-id-signup-silent`)

11. [ ] ADR-0080: the `register-email` row, and one line saying that over it the mail is skipped and the
    answer stays the same. `docs/architecture/identity.md`: `sign_up`, the table of mails, the limit
    row, the resend order, the new template, and that `register_user` is the direct form. `CLAUDE.md`
    D3, `identity` inbox row: the new flow and what it does not cover.
12. [ ] Merge `origin/main` in each repo, full gates again, `gitleaks-range.sh`, hand back.

## Risks

- **Conflicts with the three units in flight.** New files for tests, small edits, merge last. After
  merging, re-check that no new route or sign-up path answers from the address lookup.
- **A cache outage now stops sign-up** (503). This is ADR-0067's rule for limits on outbound email;
  the person can retry.
- **Someone uses up a recipient's three mails.** The holder then already has three that day, and
  resend and reset still work under their own limit.
- **A person who forgot an unverified sign-up** types a new password that is not used. After confirming
  they sign in with the first one or reset it; the reset link is on the page.
- **Rollback:** revert dashboard and backend in either order. Accounts created meanwhile are ordinary.

## Verification

Each step has its own test. The whole: both full gates, the e2e flow in CI, then on staging, with an
unused address and the same address again: identical page and identical API answer, in both themes, in
Arabic and at 320px. Reading the mail on staging waits for the mail credentials.
