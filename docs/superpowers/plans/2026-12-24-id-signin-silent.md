---
spec: docs/superpowers/specs/2026-12-24-id-signin-silent-design.md
status: approved
---

Branch `feat/id-signin-silent` in backend, dashboard and meta, started from `feat/id-signup-silent`.
No migration, dependency, infra change, environment variable or floor edit. Mutation-check every
regression test (revert, see red, restore, note the failure line). Commit messages and comments
describe the rule only. New tests go in new files where a file is shared with that unit.

## Steps

### Backend (`backend-id-signin-silent`)

1. [x] **Tests first**, new `kaleem/identity/tests/test_signin_silent.py`, with
   `ACCOUNT_EMAIL_VERIFICATION = "mandatory"` and a cleared cache. Cases: unknown address, wrong
   password, account without a password, right password unconfirmed (also typed in upper case, on an
   unconfirmed alias, and for staff), deactivated with the right password.
   - each: equal status, `resp.content` and headers except `X-Request-ID`, in en and ar; no
     `sessionid` cookie; nothing in `mailoutbox`;
   - each: the same number of `PASSWORD_HASHERS[0].encode` calls (two);
   - at `base.py`'s real rates: ten attempts answered 400 and the eleventh 429, the same sequence and
     `Retry-After` for each; `login-address` counts the unconfirmed case when it is on;
   - confirmed: a student signs in and staff get `second_step_required`, neither counted.
2. [x] Implement in `api/serializers.py`: `LoginSerializer.validate` refuses an address
   `email_is_verified` does not know, through the one existing `raise`. When no account has the
   address confirmed, the backends are given a password that matches nobody; when another account
   has, the backends that follow `user.backend` are asked too. Tests cover an address held by two
   accounts, in both letter cases. Move `_email_is_verified` out of `views.py`. `LoginView`: drop the branch,
   update the `release()` comment and the 400 description. `throttling.py`: the docstring says an
   attempt is given back when the sign-in is accepted.
3. [x] Replace the old expectations: `test_login_throttle.py`
   (`..._unverified_address_is_not_counted`), `test_api_second_step.py`
   (`test_an_unverified_address_is_still_told_so`), `test_api_server_strings.py`, `test_api_auth.py`,
   `test_account_delete.py`. `platform/tests/test_drf.py` uses the retired code as a sample: use
   `invalid_verification_key`.
4. [x] **Tests first** for the email: in `test_signup_silent.py` the `unverified` case becomes
   `set_password` and `child-with-password` stays `verify_email`; add an added child who is now 18, and
   an unconfirmed student linked by an invite code (both `set_password`). In
   `test_api_resend_verification.py`, the same accounts plus alias and deactivated (`verify_email`),
   confirmed teacher and unknown (nothing); the mail goes to the stored spelling; following the link
   confirms the address, the new password signs in, the old one does not, and no security alert is
   sent. Fix that file's `test_prefers_the_account_whose_primary_address_it_is` for the new mail.
5. [x] Implement in `services.py`: `_send_next_step(address)` holding the spec's table, used by
   `_tell_address_holder` and by a new `resend_confirmation(email)` that takes over the lookup from
   `ResendVerificationView`. `_send_child_activation` (the parent's paths) does not change.
6. [x] Copy: the sign-in message, and the sentence in `set_password.txt` and `.html`; update the
   Arabic in identity's `django.po` and drop the two retired entries. Update the template tests.
7. [x] Measure once by hand in the gate image with the real Argon2 hasher: the median of 50 refusals
   for each of unknown, wrong and right-but-unconfirmed. Put the numbers in the hand-back, not in a
   commit. If they differ by more than 10 %, stop and report.
8. [x] `_tools/backend-gate.sh` full run. Mutations: put the check back in the view with its own body;
   pass the typed password through for an address nobody confirmed;
   skip the remaining backends; release before the address check; always send the confirmation link;
   ignore the parent rule. Each must turn a named test red.

### Dashboard (`dashboard-id-signin-silent`)

9. [x] **Tests first**, `LoginForm.test.tsx`: replace the three not-verified tests with the spec's unit
   list. New `ResendVerification.test.tsx`: idle, pending, sent, limited, other failure, no address.
   `verify-pending.test.tsx` stays green unchanged. `api.test.ts`: another sample code.
10. [x] Implement: `ResendVerification.tsx` (a prop returns the address or nothing), `LoginForm.tsx`
    (`trigger("email")` before sending; the control unmounts on a new submit, so an old "sent" goes
    too), `VerifyPendingPage.tsx`, `LoginPage.tsx`; drop `onNotVerified` from
    `throttle-surfaces.test.tsx` and the unused route from `login.test.tsx`; the two locale keys.
    `grep -rn "notVerified\|email_not_verified\|invalidCredentials" src e2e` must be empty.
11. [x] e2e: the two flows of the spec. Flow 1 uses `uniqueEmail("register")` and `clearInbox` before
    the button, compares status and body of the three answers and the alert's text, and ends signed
    in. Update the sentence in `login-throttle`, `account-delete` and `server-strings` (there the
    negative assertion must name the new English text, or it proves nothing), and `inbox.spec.ts`'s
    header. No new account or fixture.
12. [x] `_tools/dashboard-gate.sh` full run. e2e locally if a slot is free, else CI is the first run;
    say which. Mutations: show the control only for a 400; put it inside the alert; e2e flow 1 against
    a backend that answers the unconfirmed case on its own.

### Meta (`meta-id-signin-silent`)

13. [ ] (the `CLAUDE.md` D3 row is added at landing; the rest is done) ADR-0058, in place and dated 2026-12-24: `email_not_verified` is retired and not reused; one
    hand-written code remains. ADR-0080, same way: an attempt is given back when the sign-in is
    accepted. `docs/architecture/identity.md` (limits, login, resend, error codes, the sign-up mail
    table), `docs/architecture/platform.md` line 366. `CLAUDE.md` D3: one row, with what is not
    covered; correct the `account deletion` and validation rows if they quote the old sentence.
14. [x] Merge `origin/main` (`origin/master` in meta) into each branch, full gates again,
    `_tools/gitleaks-range.sh`, then `_tools/semgrep-unit.sh id-signin-silent` on the committed
    branches. Hand back, naming the base branch.

## Risks

- **The base lands with changes.** Merge the trunk before handing back and re-check that `LoginView`
  has one refusal and that no later code reads the retired code.
- **A person who retries an unconfirmed sign-in** now meets the limit: at most a five-minute wait. The
  message already says why, and the button works meanwhile.
- **The resend email asks for a password** when the person expected a confirmation. The new sentence
  says that it also confirms the address.
- **An older dashboard tab** shows the sentence without the button until it is reloaded.
- **If step 5 needs more than the one function**, leave steps 4 to 6's email part out and say so; the
  sign-in rule stands alone.
- **Rollback:** revert dashboard and backend in either order. No stored data changes.

## Verification

Each step has its own tests. The whole: both full gates, the two e2e flows in CI, then on staging a
wrong password, an unknown address and an unconfirmed account side by side: the same page and the
same API answer, in both themes, in Arabic and at 320px.
