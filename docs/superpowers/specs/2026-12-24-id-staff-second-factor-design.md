---
name: id-staff-second-factor
phase: v1 programme (wave 5, sec stream)
modules: [identity]
status: approved
created: 2026-12-24
closed: null
---

## Goal

Every staff account (`is_staff` or `is_superuser`) signs in with a password **and** a second step:
a code from an authenticator app (TOTP), or a one-time backup code. One rule covers the dashboard,
the API and the Django admin. Teachers, parents and students are not affected. Owner decision,
2026-12-24.

Per `rch-d-security-disclosure` this document describes the control only. Grounded in backend
`649985f`, dashboard `652363f`, meta `9c2d682`, and django-allauth 65.

## User flow

1. **Signing in.** Staff enter email and password on `/login`, then see "Enter the code from your
   authenticator app". A right code signs them in. A backup code works in the same field.
2. **First time.** A staff member with no device goes from the password to "Set up your
   authenticator app": a QR code, the same key as text, and a field for the first code. A right code
   signs them in and shows ten backup codes once, to copy or download. Until then they are not
   signed in and can do nothing else.
3. **Wrong code.** "That code is not right. Try the newest one." After five wrong codes in 15
   minutes: "Too many attempts. Try again in N minutes."
4. **Too slow.** The password counts for 15 minutes. After that the page returns to `/login`.
5. **New phone.** On `/account`, "Replace device" asks for the password and a current code, then
   repeats the setup. The old device, the old backup codes and every other session of that person
   stop working. "New backup codes" asks for the same two things.
6. **Lost phone.** Sign in with one backup code, then replace the device using another as the
   current code. With no backup code left, an operator resets the device (below) and the next
   sign-in is a first time.
7. **Django admin.** Its sign-in form has a third field, the code. A staff member with no device is
   told to sign in to the dashboard first. A session that passed the second step in the dashboard is
   valid in the admin and the reverse, because it is the same session.
8. **Someone made staff while signed in** is signed out on their next request. They sign in again
   and set up a device.

There is no "turn off": the rule would ask for a new device at once, so replacing covers it. The
device of a person who stops being staff is not asked for, and an operator can remove it.

## The rule and where it is enforced

**A staff account is nobody until its session has passed the second step.** One middleware, right
after Django's `AuthenticationMiddleware`, decides who `request.user` is. If the session's user is
staff, the session must hold a mark naming that person's current device; otherwise the request is
anonymous. DRF's session authentication, `IsStaff`, `IsAuthenticated`, `DocsPermission` and
`admin.site.has_permission` all read `request.user`, so none needs its own check and a new route is
covered the day it is mounted. The mark is checked on every request (one indexed query, staff only),
which is what makes these take effect at once: becoming staff, replacing a device, an operator reset.

**A password alone creates no session.** For staff, `login/` does not call Django's `login()`. It
empties the browser's session and stores a *pending sign-in*: user id, the password's session hash,
the time. It grants nothing except the second-step routes, lasts 15 minutes, and is void if the
password changes or the account is deactivated. `login()` runs only after a right code, so the
session key and CSRF token change there.

**Sessions from before the deploy** have no mark, so staff are signed out once and sign in again.
Nobody is locked out: the password still works and leads to setup. Everyone else's session is
untouched.

## allauth

`allauth.mfa` is already installed and migrated. We use its `Authenticator` model, its TOTP and
backup-code classes and its adapter, and none of its views (ADR-0010). Those classes sit in allauth
modules named `internal`, so only `identity/second_step.py` imports them and a contract test pins
the calls we make. No new service and no new package.

- **Encrypted at rest.** allauth stores secrets as given and offers `encrypt`/`decrypt` adapter
  hooks. Ours use Fernet with a key derived (HKDF) from `SECRET_KEY`, and also read
  `SECRET_KEY_FALLBACKS`, so no new required variable. `cryptography` is already installed through
  allauth and is now declared directly. A secret that cannot be decrypted refuses the code and logs
  an error; the operator reset is the way back.
- `MFA_TOTP_TOLERANCE = 1` (30 seconds of clock drift either way) and `MFA_TOTP_ISSUER = "kaleem"`.
  A used code is refused for its whole window (allauth's marker).
- No "trust this browser", and no bypass code: a test fails if any settings module names
  `MFA_TOTP_INSECURE_BYPASS_CODE`.
- The Django admin does not list devices, so the flows here are the only way to change one.

## Limits (added to ADR-0080)

| Scope | Counts | Per | Limit | While the cache is away |
| --- | --- | --- | --- | --- |
| `second-step` | wrong codes, app and backup, API and Django admin together | user | 5 in 15 minutes | 503 |

Per user and not per network: reaching this step needs the password. It refuses during an outage
because the limit is what protects a six-digit code; staff already signed in keep working. Replacing
a device and renewing backup codes also count under `password-check`.

## Data model delta

allauth's `mfa_authenticator` is unchanged. One new table and one identity migration, additive:

```
User 1 --- * StaffSecondStepEvent
             action       set_up | replaced | codes_renewed | backup_code_used
                          | reset | enrolled | prepared
             reason       "" | lost_phone | new_phone | suspected_misuse | staging_check
             operator_id  staff user id for an operator action, else null (no FK, as StaffRead)
             occurred_at
```

**Personal data (ADR-0023).** *What:* a device secret and backup-code seed (credentials, encrypted),
when they were set and last used, and the events. *Whose:* staff only, never a child. *Why:* to
protect staff access and account for changes to it. *How long:* the device until it is replaced,
reset or the account erased; events 365 days, as `StaffRead` (purged by the existing nightly
`identity.apply_retention`). *Who sees it:* the person (dates and codes left) and an operator. The
export gains the dates, the number of codes left and the events, never a secret. Erasure already
deletes the device and now deletes the events.

## API delta

All under `/api/v1/identity/`. The `second-step/` routes need a pending sign-in and always check
CSRF; the `me/second-step/` routes need a full staff session. Responses that carry a secret are `Cache-Control: no-store`. Codes
may be typed with spaces or Arabic-Indic digits.

| Route | Body | Answer |
| --- | --- | --- |
| `POST login/` (changed, staff only) | unchanged | 403 `{detail, error_code: "second_step_required", step: "code" \| "setup"}` |
| `GET second-step/` | | `{step}` |
| `POST second-step/verify/` | `{code}` | the `me/` payload; signed in |
| `POST second-step/setup/` | | `{secret, otpauth_url, qr_svg}`, the same on a reload |
| `POST second-step/setup/confirm/` | `{code}` | `{me, backup_codes}`; signed in; 409 if a device exists |
| `GET me/second-step/` | | `{set_up_at, backup_codes_left}`; 404 for a non-staff account |
| `POST me/second-step/replace/` | `{current_password, code}` | as `setup/` |
| `POST me/second-step/replace/confirm/` | `{code}` from the new device | `{backup_codes}` |
| `POST me/second-step/backup-codes/` | `{current_password, code}` | `{backup_codes}` |

`login/` answers with a refusal, like `email_not_verified`, so a dashboard bundle from before the
deploy shows `detail` ("One more step is needed. Reload the page and sign in again.") and never
treats the person as signed in. A wrong code is 400 on `code`.

The primary address gets the existing security alert, with new wording, when a device is set up or
replaced, when it is reset, when backup codes are renewed, and when a backup code is used.

## Operator command

`manage.py staff_second_step <action>`; runbook `docs/runbook/staff-second-step.md`.

| Action | Does |
| --- | --- |
| `status` | lists staff accounts: device set, codes left, address verified |
| `reset EMAIL --by STAFF_EMAIL --reason R` | removes the device and codes, ends that person's sessions, records the event, sends the alert |
| `prepare EMAIL --by STAFF_EMAIL` | records a staff account's address as verified, so an account made with `createsuperuser` can reach setup in the dashboard before email delivery is configured |
| `enrol EMAIL` | **staging only** (`staging_pool.require_staging`): gives a staff account with no device a new random secret and prints it once |

The runbook says how the operator confirms who is asking before a `reset`.

**Automation, with no bypass.** Both paths compute real codes against the real check.

- *e2e:* `seed_e2e`, which refuses to run without `DEBUG`, gives `e2e.staff` a device with a fixed
  fixture secret, and `e2e/support/totp.ts` computes the code with `node:crypto`. `login(page,
  "staff")` signs in once per run through the real form, saves the session cookies in Playwright's
  output directory, and later calls reuse them. A saved session that no longer works triggers a real
  sign-in.
- *Staging:* the conductor's staff-account script runs `enrol` when it turns the account on, writes
  the secret to its private file, and runs `reset --reason staging_check` when it turns it off.

## Frontend

- `/second-step`, a signed-out route in `AuthLayout`. Its loader reads `GET second-step/`; no
  pending sign-in goes to `/login`. States: code, setup, backup codes, throttled, expired.
- `/account` gains a "Sign-in security" card for `is_staff`: date set up, codes left (a warning at
  three or fewer), Replace device, New backup codes.
- Text lives in a new lazy `secondStep` catalogue, en and ar. Arabic is a draft (`hg-arabic-review`).
- WCAG 2.2 AA and RTL: the code field is `autocomplete="one-time-code"`, `inputmode="numeric"`,
  `dir="ltr"`, and accepts paste (3.3.8). The QR is an `<img>` with alt text on a light tile in both
  themes, and the key beside it can be copied, so setup never depends on seeing the QR. Focus moves
  to the heading on each step; errors are announced. Leaving the backup codes needs "I have saved
  these codes".

## Module boundaries

Identity only; no cross-module import and no event. New files hold the work (`second_step.py`,
`middleware.py`, `mfa_adapter.py`, `api/second_step_views.py`). `services.py`, which
`id-parent-sign-in-scope` is changing, is not touched.

## Deploy

Backend and dashboard land in one meta PR: the rule needs its page. No required variable;
`DJANGO_SECRET_KEY_FALLBACKS` is optional. While both colours run, a staff session made by the old
one is asked to sign in again. Rolling back leaves the new rows unused and harmless. Right after the
deploy an operator runs `status` and, for any staff account whose address is unverified, `prepare`.

## Out of scope

Passkeys and security keys, SMS or email codes, trusting a browser, a second step for non-staff, a
staff screen for resets, and any change to who is staff.

## Test plan

- **Backend.** With a staff session that has not passed, every `IsStaff` route, `me/`, the API docs
  and the admin index refuse (walks the URLconf); with one that has, they answer. Promotion, reset
  and replacement take effect on the next request. Pending sign-in: grants no other route, expires,
  dies with a password change. Code and backup-code replay, the limit shared by API and admin, the
  outage answers, encryption at rest and key fallback, CSRF, event rows, retention, export and
  erasure, each command action and its refusals. Non-staff sign-in is byte-for-byte unchanged.
- **Dashboard unit.** Each state of the page and card, both languages, axe.
- **e2e, `staff-second-step.spec.ts`, three flows, budget 25 s in total:** code sign-in (before the
  code, `/staff` goes to `/login` and a staff endpoint answers 403; a wrong code is refused); first
  setup, then signing in again with a backup code that works once, with the page in Arabic at 320px
  under axe in both themes; the Django admin refusing a password without a code and accepting one
  with it. A teacher going straight from password to Home is asserted in the first flow.
- **Not covered by e2e:** a real authenticator app scanning the QR (one owner check on staging), the
  limit's wait and the outage (backend tests), the alert emails' delivery, Safari and iOS.

## ADR

One new ADR (number allocated by the conductor): the middleware as the single point of enforcement,
allauth's classes without its views, encryption from `SECRET_KEY`, and why no browser is trusted.
ADR-0080 gains the row above.

## Open questions

None.
