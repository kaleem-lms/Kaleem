---
spec: docs/superpowers/specs/2026-12-23-rch-ratelimit-drf-design.md
status: draft
---

Branch `feat/rch-ratelimit-drf` in backend, dashboard and meta. No migration, no dependency, no
infra change, no floor edit. Mutation-check every regression test (revert, see red, restore, note
the failure line). Test addresses come from the documentation ranges. Commit messages and comments
describe the control only (`rch-d-security-disclosure`).

## Steps

### Backend (`backend-rch-ratelimit-drf`)

0. [x] Create the worktree. If `feat/rch-sec-client-ip-trust` is not on `origin/main`, merge the
   local branch in (this unit needs `NUM_PROXIES`) and say so in the hand-back. Meta already has it.

1. [x] **Tests first**, new `kaleem/platform/tests/test_throttling.py`:
   - `client_network(request)`: IPv4 is itself; two IPv6 addresses in one /64 are equal and in two
     /64s differ; `::ffff:203.0.113.7` equals `203.0.113.7`; a value that is not an address is
     returned as it is; it goes through `get_ident` (a listed chain gives the client);
   - `AttemptLimit(scope, ident)`: `reserve()` gives `None` up to the limit, then the seconds left;
     refused calls do not move the end; after the window (time moved) it is `None` again;
     `release()` gives one back, and is harmless after expiry; two scopes and two idents are apart;
   - with threads on one key, exactly `limit` reservations succeed;
   - no key contains the ident (inspect the keys passed to the cache);
   - with `cache_outage`: the open form allows, the strict form raises `RateLimitUnavailable`;
   - the first refusal in a window logs one line with the scope only, later ones none;
   - rates parse: `10/5m`, `100/15m`, `30/h`, and DRF's `10/hour`.
2. [x] Implement in `kaleem/platform/throttling.py`:
   - `client_network`, on `BaseThrottle().get_ident` and `ipaddress`;
   - `AttemptLimit`: `cache.add(until_key, now + window, window)`, `cache.add(count_key, 0, window)`,
     `cache.incr(count_key)`; over the limit returns `until - now`. Use `incr`, not DRF's
     read-then-write history. A `ValueError` from `incr` (outage or eviction) means uncounted.
     `ident` goes into the key through `salted_hmac`. Rates are read from
     `api_settings.DEFAULT_THROTTLE_RATES` at call time, so `override_settings` is enough;
   - DRF adapters over it: `AttemptThrottle` (`allow_request`, `wait`, `release`) and
     `AddressThrottle` (ident = `client_network`, does nothing unless
     `settings.ADDRESS_LIMITS_ENABLED`). Leave the existing classes as they are.
3. [x] **Tests first**, new `kaleem/identity/tests/test_login_throttle.py` (clear the cache per
   test, real rates via `override_settings`), covering the spec's list for sign-in:
   - ten wrong passwords are 400 and the eleventh is 429, `Retry-After` between 1 and 300,
     `error_code` `throttled`; then the correct password is refused until the window ends and
     accepted after it;
   - fifteen successful sign-ins in a row are all 200; a correct password on an unverified address
     is not counted;
   - a second client address, and a second email, still get 400;
   - known and unknown email: same status, body and header at every step (freeze the clock);
   - email written in another case, or with spaces around it, is the same count, and the
     normalisation is at least as wide as the database's case-insensitive match;
   - `login-address`: off, 120 different emails from one address all get 400; on, the 101st is 429,
     and successes do not count;
   - the Django admin's sign-in shares the count both ways, answers 429 with `Retry-After`, still
     redirects staff on success, and `reverse("admin:login")` is unchanged;
   - with `cache_outage`, sign-in works.
4. [x] Implement in identity: `throttling.py` (`LoginThrottle` keyed on normalised email plus
   `client_network`, `LoginAddressThrottle`, and a `login_limits(request, email)` helper used by both
   sign-in paths); `LoginView` lists them, keeps the instances, and releases on success and on
   `email_not_verified`; `admin_login.py` wraps `admin.site.login` for POST and is mounted in
   `config/urls.py` at `ADMIN_URL + "login/"` before `admin.site.urls`. Add 429 to the OpenAPI entry.
5. [x] **Tests first**, new `kaleem/identity/tests/test_account_throttles.py`: each of
   `password-check` (one count across its three routes; wrong passwords count), `family-mail` (one
   count across its three routes), `invite-accept` and `register-address` (off, then on) refuses past
   its rate with `Retry-After`; `GET children/` and `GET me/emails/` are never refused; another user
   is unaffected. Extend `test_cache_outage.py`: `password-check` and `family-mail` answer 503, change
   nothing and send nothing; `invite-accept` serves.
6. [x] Implement with `FailClosedScopedRateThrottle` / `ScopedRateThrottle` and `throttle_scope`;
   use `get_throttles` where only the POST is limited (the `messaging` pattern).
   `register-address` is an `AddressThrottle` in its strict form.
7. [x] Settings. **Tests first:** `tests/test_local_settings.py` (each new scope: real value in
   `base.py`, raised in `local.py`), and in `tests/settings/` that `ADDRESS_LIMITS_ENABLED` defaults
   to false, reads the variable, and `CORS_EXPOSE_HEADERS` has `Retry-After`; a request with an
   allowed `Origin` gets `Access-Control-Expose-Headers` on a real 429. Then `base.py` (rates, the
   setting, the header), `local.py` (`login` and `login-address` keep their windows at 20 and 1000;
   the rest `1000/hour`), `test.py` (all raised). `PlatformConfig.ready` says once, at INFO, that
   address limits are not configured (the email-delivery precedent).
8. [x] Focused runs, then the full `backend-gate.sh`.

### Dashboard (`dashboard-rch-ratelimit-drf`)

9. [x] **Tests first:** `api.test.ts` (`retryAfterSeconds` from the header; absent, zero, negative or
   non-numeric gives `undefined`); new `useThrottleMessage.test.tsx` (1 s and 60 s give 1 minute, 61 s
   gives 2; Arabic for 1, 2, 5, 11 and 60; the fallback).
10. [x] Implement both; `throttle.wait_*` and `throttle.later` in `common.json`, en and ar together.
    Remove `throttled` from `account.json` and `family.json` once nothing uses it. Check the bundle
    budget: `common` is in the entry chunk.
11. [x] **Tests first**, then the surfaces the spec lists. `LoginForm`: a 429 shows the wait, never
    the server's text, keeps the typed email, and is announced (`role="alert"`), in en and ar.
    `ForgotPasswordPage`: a 429 shows the wait, any other failure still shows the neutral message.
12. [x] `e2e/login-throttle.spec.ts`, one flow: post wrong passwords to the real endpoint for
    `e2e.throttle.<uuid>@kaleem.test` until 429 (fail if none within 25, or if any of the first ten
    is not 400), then submit the form: the wait in English with a number; switch to Arabic, submit
    again: Arabic letters, no Latin ones; another unique address gets the ordinary answer. No seed:
    the address needs no account. Mutation check: without `CORS_EXPOSE_HEADERS` it goes red.
13. [x] Full `dashboard-gate.sh`; the e2e slot if one is free (CI is the authority).

### Meta (`meta-rch-ratelimit-drf`)

14. [x] ADR-0080: a "Limits" section (the table, the spec's decisions and rejected alternatives,
    the setting) and drop its closing "are `rch-ratelimit-drf`'s" line.
    `docs/architecture/platform.md` (throttling, choosing open or strict, `AttemptLimit`) and
    `identity.md` (which route has which scope). `docs/runbook/deploy.md`, "Trusted proxies": turning
    the address limits on after probe B passes, and off first.
15. [ ] Send the conductor: the D3 row (spec's e2e paragraph, not-covered list included), the journal
    line, one setup-checklist line for `DJANGO_ADDRESS_LIMITS_ENABLED`, and the matching commented
    line for `infra/.env.production.example` to ride with the next infra unit.

## As built

- One DRF throttle, `LoginThrottle`, applies both sign-in limits through `login_limits`, the
  same object the admin's sign-in uses, instead of a separate `LoginAddressThrottle`.
- Each window has its own count key, so a count can never outlast the wait it was told.
- The outage cases of the new scopes are in `test_account_throttles.py` and
  `test_login_throttle.py`; `test_cache_outage.py` is unchanged.
- `auth.resendThrottled` left `common.json` too: nothing uses it.

## Risks

- **The e2e suite signs in dozens of times.** Successes do not count, so only wrong-password specs
  touch the limit. If a spec needs more than 20, give it its own address; do not raise the rate past
  what the flow can reach.
- **Local-memory cache in tests keeps counts between tests.** Raised rates in `test.py`, and an
  explicit clear in the throttle tests.
- **Simultaneous sign-ins.** Attempts in progress count until they finish; more than ten at once for
  one email from one place is not a real case, and the wait is short.
- **A limit proves too tight.** Rates are one setting in `base.py`; rollback is a revert, with no
  data to undo. The old counts expire within the hour.
- **Two colours during a deploy.** Both read the same cache; only the new one counts.

## Verification

- Every step by its own tests, then both full gates and `gitleaks-range.sh`.
- **Staging (conductor, after deploy):** with a unique address that has no account, eleven wrong
  sign-ins: the form shows the wait in English and in Arabic at 320px in both themes, and
  `Retry-After` is on the response. A pool account signs in normally from the same browser. Confirm
  the address limits report "not configured".
