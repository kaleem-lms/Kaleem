---
spec: docs/superpowers/specs/2026-12-24-id-staff-second-factor-design.md
status: approved
---

Branch `feat/id-staff-second-factor` in backend, dashboard and meta. One identity migration, one
declared dependency (`cryptography`, already installed through allauth), no infra change, no floor
edit. Write each test first and see it fail; mutation-check the ones marked **[M]** (revert the
control, see red, restore, note the failure line). Commit messages and comments describe the control
only (`rch-d-security-disclosure`).

`id-parent-sign-in-scope` runs in parallel: do not edit `identity/services.py`, and keep the edits to
`api/views.py`, `api/urls.py`, `emails.py`, `personal_data.py` and `seed_e2e.py` to the lines named
here.

## Steps

### Backend (`backend-id-staff-second-factor`)

1. [ ] **Secrets.** `tests/test_mfa_adapter.py`: a round trip; the stored `Authenticator.data` holds
   neither the secret nor the backup-code seed in the clear **[M]**; a value written under an old
   `SECRET_KEY` reads when that key is in `SECRET_KEY_FALLBACKS` and raises our own error when it is
   not. Then `identity/mfa_adapter.py` (`MultiFernet`, HKDF-SHA256 with a fixed `info`), `MFA_ADAPTER`,
   `MFA_TOTP_TOLERANCE = 1`, `MFA_TOTP_ISSUER = "kaleem"` in `base.py`, `SECRET_KEY_FALLBACKS =
   env.list("DJANGO_SECRET_KEY_FALLBACKS", default=[])` in `production.py`, and `cryptography` in
   `requirements/base.txt`. Settings test: no settings module names `MFA_TOTP_INSECURE_BYPASS_CODE`.
   The requirements hash changes, so `backend-gate.sh` exits 3 until the gate image is rebuilt
   (runbook section 7).
2. [ ] **Events.** Model `StaffSecondStepEvent` and its migration (next free number; the conductor
   renumbers if the parallel unit lands first). Tests: retention deletes at 365 days and not at 364;
   the export holds dates, codes left and events and no secret **[M]**; erasure deletes the events.
   Edit `retention.py` and `personal_data.py` (the coverage guard in `tests/` must list the model).
3. [ ] **The service**, `identity/second_step.py`, the only importer of allauth's `internal` modules.
   `tests/test_second_step.py`:
   - `required_for(user)`: staff, superuser, neither;
   - `check_code`: right, wrong, one step early and late, two steps out; the same code twice is
     refused **[M]**; a backup code works once, writes an event and queues the alert; spaces and
     Arabic-Indic digits are accepted; an unreadable secret refuses and logs without the value;
   - the limit: the sixth wrong code is throttled, a right one is given back, app and backup codes
     share the count, and an outage raises `RateLimitUnavailable` **[M]**;
   - `activate`: device, ten codes, event, alert, and the first code cannot be used again; a second
     activation raises `ConflictError` (`transaction=True`, two threads);
   - `replace` and `renew_codes`: need the password and a current code; the old ones stop working;
   - a contract test for each allauth call used, so an upgrade fails here by name.
   Add the `second-step` rate to `base.py` (`5/15m`), `local.py` and `test.py` (`1000/15m`). Test the
   real rate through `override_settings`. Add four alert actions to `emails.py` and
   `security_alert.{html,txt}`, with the Arabic in `locale/ar`.
4. [ ] **The gate**, `identity/middleware.py`, `SecondStepMiddleware`, right after
   `AuthenticationMiddleware`. It wraps `request.user` (and `auser`) lazily, so a request that never
   asks who is calling still reads no session:

   ```python
   def _gated(request, user):
       if not user.is_authenticated or not second_step.required_for(user):
           return user
       return user if second_step.session_passed(request, user) else AnonymousUser()
   ```

   `tests/test_second_step_gate.py`: a staff `force_login` with no mark is anonymous; with the mark
   it passes; a mark for another person's device, a replaced one or a reset one does not **[M]**; a
   student made staff is refused on the next request **[M]**; a non-staff request adds no query and a
   staff request adds exactly one; the middleware's position in `MIDDLEWARE` is pinned.
5. [ ] **Existing tests.** Add a root `conftest.py` fixture `sign_in_staff(client, user)` that
   creates a device, logs in and marks the session. Use it wherever a test calls `force_login` or
   `client.login` with a staff user (`test_api_access_surface.py`, `test_object_access_matrix.py`,
   `test_matching_staff_api.py`, and the messaging, billing, assessment and content API tests that
   the run shows red). `force_authenticate` tests need nothing. Change no assertion.
6. [ ] **Every route.** In `tests/test_api_access_surface.py`: a staff session with no mark gets 403
   `not_authenticated` from every non-public route on every method, and from the three docs routes
   **[M]** (remove the middleware, see the list). The admin index redirects it to the admin sign-in.
7. [ ] **API.** `tests/test_api_second_step.py`, then `api/second_step_views.py`, serializers and
   URLs. `PendingStepAuthentication` subclasses `SessionAuthentication`, always calls `enforce_csrf`
   on an unsafe method (the CSRF walk in step 6's file covers every route), and returns the pending
   user or `None`.
   - `login/`: 403 `second_step_required` with the right `step`; no `_auth_user_id` in the session
     **[M]**; the CSRF cookie is set; an earlier session in that browser is emptied; a non-staff
     answer is unchanged; an unverified address still gets `email_not_verified`;
   - pending: opens no other route, is void after 15 minutes (clock moved), after a password change,
     and on deactivation;
   - `verify`, `setup`, `setup/confirm`, and the four `me/second-step/` routes as the spec's table;
     the session key changes on success; `setup/` for an account with a device is 409 **[M]**;
     secrets are `no-store` and appear in no log line;
   - replace confirm keeps this session and ends the others.
   In `LoginView`, one branch before `login(request, user)`. Add the new `me/` routes to
   `test_object_access_matrix.py`.
8. [ ] **Django admin.** Extend `test_login_throttle.py` and `test_admin.py`: password without a code
   is refused; with a code it redirects and marks the session **[M]**; no device gives the "set it up
   in the dashboard" message, only after a right password; wrong codes count with the API's; the
   message is Arabic under `ar`; `Authenticator` is not registered. Then a `StaffLoginForm` whose
   `confirm_login_allowed` runs `check_code`, its template (Django's `admin/login.html` prints its
   fields by name, so the third field needs our own), `admin.site.login_form` and `login_template` in
   `identity/admin.py`, `admin.site.unregister(Authenticator)`, and the mark set after the 302 in
   `admin_login.py`. `test_staff_still_sign_in_to_the_admin_and_are_not_counted` signs in 15 times:
   move the clock 30 seconds per sign-in.
9. [ ] **Command** `staff_second_step`. Tests for each action: `reset` needs `--by` (a staff address)
   and a listed `--reason`, removes the device, writes the event, queues the alert, and the person's
   open session is refused on its next request; `prepare` refuses a non-staff account; `enrol` refuses
   outside staging **[M]**, refuses a non-staff account and an existing device, and prints only the
   secret; `status` prints no secret.
10. [ ] **Seed.** In `seed_e2e.py`: a fixed base32 `STAFF_TOTP_SECRET` that reads as a fixture (no
    gitleaks finding), a device for `e2e.staff` reset on every run, and two staff accounts owned by
    the new spec: `e2e.staff.code` (that secret) and `e2e.staff.new` (no device, any left over
    removed). Update `test_no_other_seeded_account_is_staff` to the exact set of three.
11. [ ] Full backend gate, compiled Arabic catalogues included.

### Dashboard (`dashboard-id-staff-second-factor`)

12. [ ] `api.ts`, `schemas.ts`, `queries.ts`: the eight calls. `useLogin` never writes `me` for a
    refusal. `LoginForm` test: `second_step_required` calls `onSecondStep` and shows no error **[M]**;
    `LoginPage` goes to `/second-step`.
13. [ ] `secondStep` catalogue (en, ar), registered in `FEATURE_CATALOGUES`. Route
    `src/routes/second-step.tsx` with a page of three components: `SecondStepCodeForm`,
    `SecondStepSetup`, `BackupCodes`. Tests: no pending sign-in redirects to `/login`; each error and
    the throttle sentence (`useThrottleMessage`); an expired pending sign-in; codes copied and
    downloaded; Continue is off until the box is ticked; focus on each step; axe and RTL. The QR is a
    `data:` image (the CSP's `img-src` allows it) on a token-coloured light tile.
14. [ ] `SecondStepCard` on `/account` for `is_staff`, reusing `SecondStepSetup` and `BackupCodes` in
    a dialog. Tests: absent for other roles, low-codes warning, both flows.
15. [ ] **e2e.** `support/totp.ts` (RFC 6238 over `node:crypto`, with a step offset) and a staff branch
    in `fixtures.ts` `login()`: under an exclusive lock file, sign in once through the real form and
    save the cookies in the output directory (Playwright empties it at the start of a run); otherwise
    add the saved cookies and open `/`; if that lands on `/login`, sign in again. One sign-in per run
    is also what keeps parallel local workers from needing the same code twice. Then
    `staff-second-step.spec.ts`: the spec's three flows, serial, retries 0, on its own two accounts.
    The admin flow uses offset +1 so it never repeats the first flow's code. Mutation checks: the
    middleware removed turns flow 1 red; the admin form's check removed turns flow 3 red.
16. [ ] Full dashboard gate (bundle budget included); run the e2e suite in a local slot if one is
    free, and compare its time with `main`.

### Meta (`meta-id-staff-second-factor`)

17. [ ] The ADR; the ADR-0080 row; `docs/architecture/identity.md`; `docs/runbook/staff-second-step.md`
    (commands, confirming who is asking, a new staff member, `createsuperuser`, rotating
    `SECRET_KEY` with a fallback); `docs/developer-guide/local-setup.md` (adding the fixture secret to
    an authenticator app); the D3 row in `CLAUDE.md`, with what is not covered.

## Hand-back to the conductor

- Land backend and dashboard in **one** meta PR.
- Rebuild the gate image for the `requirements/base.txt` change.
- Update `_tools/staging-staff.sh`: after turning the account on, `staff_second_step enrol` with
  stdout to a mode-600 private file; in `off`, `staff_second_step reset` before clearing `is_staff`.
  Until then staging staff checks cannot sign in.
- After the deploy: run `status`, `prepare` any staff account with an unverified address, tell the
  owner they will be signed out once and asked to set up a device, and ask them to scan the QR with a
  real app.

## Risks

- **A staff member cannot get in after the deploy.** The normal sign-in leads into setup;
  `status`, `prepare` and `reset` cover the rest. Fallback: revert the pins. The new rows are
  harmless to the old release.
- **allauth's `internal` modules move.** One importer and a contract test make it a red build and not
  a runtime failure.
- **`SECRET_KEY` rotated without a fallback** makes every device unreadable. The runbook gives the
  order; `reset` is the way back.
- **Clock drift on the host** over 30 seconds refuses good codes. Backup codes still work.
- **e2e time.** Later staff sign-ins get faster than today; the new spec adds about 25 s to one
  shard. If the shard nears Playwright's 9-minute limit, stop and escalate.
- **Migration number** clash with `id-parent-sign-in-scope`: renumber at freshness.

## Verification

- `backend-gate.sh` and `dashboard-gate.sh`, focused per step and full at 11 and 16;
  `gitleaks-range.sh` on both ranges; each **[M]** failure line in the hand-back.
- CI: every shard green and `staff-second-step.spec.ts` in the log.
- Staging (D9 substitute): first setup, code sign-in, a backup code, replace device, `reset`, and the
  Django admin, in both themes, Arabic and 320px; then a pool teacher signs in with no second step.
