---
name: lb-password-policy
phase: v1 programme (security stream)
modules: [identity, platform]
status: draft
created: 2026-12-06
closed: null
---

> **Publication hold (ADR-0045 §4, `rch-d-security-disclosure`).** This spec and its plan
> describe a security control. They stay on `feat/lb-password-policy` and are not pushed or
> merged to the public meta repo until the backend change has deployed.

## Goal

Every new password kaleem stores meets one policy: Django's standard validator set,
configured in `AUTH_PASSWORD_VALIDATORS` (owner decision 2026-12-06). A password that fails
is refused on the field the person typed it into, in their language, and nothing is written.
People who already have a password keep it: the policy applies the next time a password is
set.

| Validator | Options |
| --- | --- |
| `UserAttributeSimilarityValidator` | `user_attributes = ("email", "full_name")` |
| `MinimumLengthValidator` | `min_length = 10` |
| `CommonPasswordValidator` | Django's bundled list |
| `NumericPasswordValidator` | none |

`user_attributes` is the one non-default: kaleem's `User` has `email` and `full_name`, while
Django's default list names `username`, `first_name` and `last_name`, which this model does not
have. With the default, the similarity check would compare against the email alone.

## Where the policy applies

The dependency `fix/ci-scanner-drift` (backend, landing first) routes every service that
writes a password through one helper, `identity.services._set_new_password(user, password,
*, field)`. It runs `password_validation.validate_password(password, user=user)` and raises the
platform `ValidationError` on `field`, text "Choose a different password. <Django's reasons>",
with an Arabic catalogue entry. Today, with no validators configured, it refuses nothing. This
unit supplies the configuration. The paths it covers:

| Path | Endpoint | Field |
| --- | --- | --- |
| Registration | `POST identity/register/` | `password` |
| Add a child with a password | `POST identity/children/` | `password` |
| Parent sets a child's password | `POST identity/children/<id>/set-password/` | `password` |
| Change password | `POST identity/me/password/` | `new_password` |
| Reset, child activation, teacher first password (all set-password links) | `POST identity/password/reset/confirm/` | `new_password` |

Not product surfaces, and covered by Django without code:

- **allauth** mounts no HTTP route (`config/urls.py`). Its forms call
  `adapter.clean_password`, which runs the same `validate_password`, so they would apply the
  same policy if one were ever mounted. A backend test calls the adapter directly, so an
  override of `clean_password` on the project adapter turns it red.
- **Django admin** password forms and `createsuperuser` run the configured validators.

Seeding commands write passwords directly with `set_password` or a hash, not through the
helper. They are covered as follows:

- **e2e seeds.** `E2E_PASSWORD` (`seed_e2e`) and the change-password spec's new password were
  checked against this policy and every seeded e2e account on 2026-12-06, and both pass. A
  backend test keeps that true.
- **Staging pool.** `seed_staging_pool` reads its password from stdin. It now runs
  `validate_password` on it before hashing and refuses with a message that never contains the
  password.
- **Load-test seeds** (`seed_load_*`) are out of scope: they already require 16 or more
  characters and never run in production.

## User flow

1. A person types a new password in any form listed above.
2. The client refuses a password shorter than 10 characters before sending it. The message
   is the existing localized zod `tooShort` ("Use at least 10 characters."), so the minimum
   moves from 8 to 10 in the five schemas that hold a new password.
3. The server refuses a common, all-digit or too-similar password with a 400:
   `{"<field>": ["Choose a different password. This password is too common."], "error_code":
   "validation_error"}`. The form shows the message under that field (`aria-invalid`,
   `role="alert"`), as the existing `parseApiError` → `setError` path already does in all five
   forms. The password is not changed and no account is created.
4. With the dashboard in Arabic, the dashboard sends `Accept-Language: ar`, and the message
   arrives in Arabic. Django ships Arabic for all four validator messages (verified against
   Django 6.0.8), and the dependency adds the Arabic for the wrapper sentence.
5. Signing in never runs the validators. An existing password shorter than 10 characters
   keeps working until its owner changes it.

## Data model delta

None. There is no migration and no forced reset.

## API delta

No new endpoints and no new response shape. Field errors keep `error_code:
"validation_error"`. No client branches on a password refusal, so no specific code is added.
The five serializers' `min_length=8` on a new password field (`RegisterSerializer`,
`ChildCreateSerializer`, `SetChildPasswordSerializer`, `ChangePasswordSerializer`,
`PasswordResetConfirmSerializer`) is removed, so the minimum length lives in one place,
`AUTH_PASSWORD_VALIDATORS`, and too-short is reported by the same validator, in the same words,
as every other refusal. `allow_blank=False` (DRF default) still refuses an empty field.

## Frontend

- No new routes. The touched forms are `/register` (signed out),
  `/reset-password` (signed out), `/account` change-password card (any role), and the parent's
  add-child form and set-child-password dialog (parent).
- `src/features/identity/schemas.ts`: one exported `PASSWORD_MIN_LENGTH = 10`, used by
  `registerSchema.password`, `addChildSchema.password` (optional, `""` still allowed),
  `setChildPasswordSchema.password`, `changePasswordSchema.new_password` and
  `resetPasswordSchema.new_password`. The `current_password` fields keep `min(1)`: an existing
  password may be shorter.
- No new strings: the client message is the existing `validation:tooShort`, and the server
  message arrives localized.
- Bundle delta is a few bytes, under the +3,000-byte budget.
- WCAG 2.2 AA and RTL: no new UI. The refusal uses the existing `Field` error, which is
  `role="alert"` and tied to the input by `aria-describedby`.

## Module boundaries

`identity` owns the policy's effect. The setting lives in `config/settings/base.py`.
`platform`'s `seed_staging_pool` calls `django.contrib.auth.password_validation`, which is
Django, not another module. There are no new events and no new cross-module imports.

## Out of scope

- Forcing existing users to change a password, and password expiry.
- Breached-password checks (for example, HIBP), a strength meter, and a custom validator.
- `seed_load_accounts` and `seed_load_scheduling` (16-character minimum, never in production).
- A specific `error_code` for a weak password: no client needs one.

## Test plan

Backend (pytest, real settings, no `override_settings`):

- `AUTH_PASSWORD_VALIDATORS` is exactly the four validators, with `min_length` 10 and
  `user_attributes` `("email", "full_name")`.
- Through each endpoint above, the following are refused with 400 on the right field, and the
  password is unchanged or no row is created:
  - 9 characters;
  - `password123` (common);
  - `1234567890` (numeric);
  - the account's email local part plus one digit (similar).
- A 10-character strong password is accepted.
- Registration with `Accept-Language: ar` returns the `password` message in Arabic script.
- An existing user whose stored password is 6 characters still signs in through
  `identity/login/`.
- `seed_e2e`: `E2E_PASSWORD` passes `validate_password` for every account the seed creates.
- `seed_staging_pool` refuses a 16-digit numeric password on stdin, and its output and error
  do not contain the password.
- Existing identity tests whose fixture passwords now fail the policy on a validating path are
  updated to compliant fixtures, and no others are changed.

Dashboard (vitest): each of the five schemas refuses 9 characters and accepts 10. The
add-child schema still accepts `""`. `RegisterForm` and `AddChildForm` show a server
`password` field error under the field (`SetChildPasswordDialog` and `ChangePasswordCard`
already test this, and the reset page gets one too).

e2e (Playwright; D3: the change is user-facing): a new `e2e/password-policy.spec.ts`, signed
out, with no fixture:

- `/register` in English with a fresh email and `password123`: the password field shows
  the server's refusal ("common") with `aria-invalid="true"`, and the URL stays `/register`.
- The same in Arabic (`kaleem-locale=ar`): the message is Arabic script with no Latin letters.
- `validation-i18n.spec.ts` "a 3-character password says to use at least 8" becomes 10.

## Open questions

None. The product shape was decided by the owner on 2026-12-06.
