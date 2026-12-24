---
number: 0084
title: A second step at sign-in for staff
status: accepted
date: 2026-12-24
---

# ADR-0084: A second step at sign-in for staff

## Context

Staff accounts (`is_staff` or `is_superuser`) reach other people's data, children's included.
The owner decided on 2026-12-24 that every one of them signs in with a password and a code
from an authenticator app (TOTP), or a one-time backup code. Teachers, parents and students
are not affected. There are two ways to sign in that yield a staff session: the API the
dashboard uses, and the Django admin.

## Decision

### One place enforces it

**A staff account is nobody until its session has passed the second step.**
`identity.middleware.SecondStepMiddleware`, directly after Django's
`AuthenticationMiddleware`, decides who `request.user` is. If the session's user is staff, the
session must hold a mark naming that person's current device; otherwise the request is
anonymous. DRF's session authentication, `IsStaff`, `IsAuthenticated`, the API docs'
permission and `admin.site.has_permission` all read `request.user`, so none of them has a
check of its own and a new route is covered the day it is mounted. The mark is checked on
every request (one indexed query, staff only), so becoming staff, replacing a device and an
operator's reset take effect on the next request.

A password alone creates no session: `login()` runs only after a right code. Until then the
session holds a pending sign-in (15 minutes, void on a password change or deactivation) that
opens the `second-step/` routes and nothing else.

### allauth's classes, without its views

`allauth.mfa` was already installed (ADR-0010 keeps allauth behind `identity`). We use its
`Authenticator` model, its TOTP and backup-code classes and its adapter, and none of its views.
The classes live in modules allauth names `internal`, so `identity/second_step.py` is their
only importer and a contract test pins each call.

### Secrets are encrypted from `SECRET_KEY`

allauth stores a secret as given and offers `encrypt`/`decrypt` hooks. Ours use Fernet with a
key derived by HKDF from `SECRET_KEY`, and read `SECRET_KEY_FALLBACKS` (optional,
`DJANGO_SECRET_KEY_FALLBACKS`), so no new required variable exists.

### No trusted browser, no bypass

No "remember this browser" and no bypass code anywhere; a test fails if a settings module
names allauth's. Automation computes real codes: the e2e seed (which refuses to run without
`DEBUG`) gives the staff fixtures a fixed key, and the staging staff-check account is given a
new random key by an operator command that refuses to run outside staging.

## Alternatives considered

- **A permission class on staff routes.** It has to be remembered on every new route and does
  not cover the admin or a route that only asks `IsAuthenticated`.
- **allauth's views and its login stages.** A second HTTP surface beside `/api/v1/`, with its
  own forms and redirects (ADR-0010, ADR-0029).
- **A new package for the second factor.** allauth already provides it.
- **A separate encryption key variable.** One more secret to generate, store and lose, for a
  value only the application reads.
- **Trusting a browser for some days.** It would be a second credential to store and revoke.
- **Turning it off per account.** The rule would ask for a new device at once; replacing the
  device covers the need.

## Consequences

- Sessions of staff from before the release have no mark, so staff sign in once more and set
  up a device. Nobody else notices.
- Rotating `SECRET_KEY` needs the old key in the fallbacks, or every device becomes unreadable;
  an operator reset is the way back (`docs/runbook/staff-second-step.md`).
- Tests that sign staff in must use the `sign_in_staff` fixture: `force_login` alone is
  refused.
- While the cache is away no code is checked, so staff cannot sign in; staff already signed in
  keep working.
- An allauth upgrade that moves its internal modules fails the contract tests.
