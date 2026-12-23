---
name: rch-ratelimit-drf
phase: v1 programme (wave 2, sec stream)
modules: [identity, platform]
status: draft
created: 2026-12-23
closed: null
---

## Goal

Sign-in and the other sensitive account actions each have a limit that slows repeated attempts
down, never locks an account, and tells the person how long to wait. This unit adds the limits to
ADR-0080, which already defines the client address (`rch-sec-client-ip-trust`).

Per `rch-d-security-disclosure` this document describes the control only.

Grounded in backend `0e68e70` plus the local `feat/rch-sec-client-ip-trust`, dashboard `8e69721`,
meta `97a8541`.

## User flow

1. A person enters a wrong password. They see "Invalid credentials."
2. After ten unsuccessful sign-ins for one email address from one place within five minutes, the
   next one is refused: "Too many attempts. Try again in 4 minutes." (Arabic in Arabic.) Trying
   again during the wait does not make it longer.
3. When the wait ends they sign in normally. Successful sign-ins never count.
4. An address with no account behaves exactly the same, so the limit says nothing about whether an
   account exists.
5. Password changes, adding or changing an email address, adding a child, and entering an invite
   code show the same message when their own limit is reached.

## The limits

| Scope | Counts | Per | Limit | While the cache is away |
| --- | --- | --- | --- | --- |
| `login` | unsuccessful sign-ins, dashboard and Django admin together | email + client address | 10 in 5 minutes | keeps serving |
| `login-address` | unsuccessful sign-ins | client address | 100 in 15 minutes | keeps serving |
| `register-address` | sign-ups | client address | 30 an hour | 503 |
| `password-check` | change password, add an email, set the primary email (together) | user | 10 an hour | 503 |
| `family-mail` | add a child, change a child's email, resend a child's activation (together) | user | 20 an hour | 503 |
| `invite-accept` | entering a parent's invite code | user | 10 an hour | keeps serving |

The existing scopes keep their rates and keys. The last column follows ADR-0067: a limit that
guards a password re-ask or an outbound email refuses during an outage, and sign-in does not, so a
cache outage never means "nobody can sign in".

**The two `*-address` limits are off until an operator turns them on.** The new setting
`ADDRESS_LIMITS_ENABLED` (`DJANGO_ADDRESS_LIMITS_ENABLED`, default off, "not configured") says that
the host's trusted-proxy list (ADR-0080) is in place, or that the host needs none. Off, they
neither count nor refuse. Every other limit works without it.

## Decisions (recorded in ADR-0080)

- **Account and address together, with a short wait.** A count on the account alone would let one
  person's mistakes decide whether another can sign in. Counting the pair keeps them apart, and the
  wait is at most five minutes, runs from the first counted attempt, and is not extended by refused
  ones. There is no lock state, nothing to unlock and no staff action.
- **Unsuccessful attempts only.** A family sharing one connection, a class signing in at once and
  the e2e suite are not slowed by signing in correctly. An attempt is counted before the password
  is checked and given back on success, so simultaneous attempts are counted correctly. A correct
  password on an unverified address is given back too.
- **The same answer for every address.** The key is the submitted email, normalised, never a looked-up
  account. The refusal comes before the password check.
- **An IPv6 client is its /64 network.** That is what one home or phone is given, and devices change
  address inside it constantly. An IPv4 address is itself, and an IPv4-mapped IPv6 address is its
  IPv4 address. A /48 would join unrelated customers.
- **Keys hold no address in the clear.** A key carries a keyed digest of the email and the network.
- **Not chosen:** a lasting account lock (needs an unlock path, and can be caused by someone else);
  a delay inside the request (holds a worker); a security check after N failures, or recognising a
  returning browser (each needs a provider or a new cookie and its privacy text; a later unit may
  add one).

## Data model delta

None. No migration.

## API delta

No new route. The routes above can answer **429** with `Retry-After` in whole seconds and
`error_code: "throttled"`, the shape every existing limit already uses. `login`'s OpenAPI entry
gains the 429.

`CORS_EXPOSE_HEADERS = ["Retry-After"]`: the dashboard is on another origin, and a browser shows a
script only the headers a response exposes.

The Django admin's sign-in answers 429 with `Retry-After` and a plain sentence.

## Frontend

No new route. All in the identity feature:

- `parseApiError` gains `retryAfterSeconds`, read from the header.
- One hook, `useThrottleMessage`, turns a refusal into the sentence: minutes rounded up, at least
  one, with Arabic plural forms; without a usable header, "Too many attempts. Please try again
  later."
- Used by sign-in, sign-up, forgot password, verify pending, change password, add email, set
  primary, add child, change child email, resend activation, accept invite, data export and delete
  account. It never shows the server's English text.
- Forgot password shows the wait on a 429 instead of "sent". Any other failure stays silent, so it
  still never says whether an account exists.
- The message sits in the form's existing destructive `Alert` (`role="alert"`). What was typed
  stays, and the button stays enabled: no countdown and no focus change.

## Personal data (ADR-0023)

- **What:** short-lived counts under a keyed digest of an email address and a client network, or
  under a user id. Children's sign-ins are counted like everyone's. No new category.
- **Why:** to slow repeated attempts.
- **How long:** the window, at most one hour, in the cache instance (no persistence).
- **Who sees it:** nobody in the product. The first refusal in a window logs its scope only, never
  an email, an address or a user id.

## Deploy

Nothing for an operator to do at landing; no infra change. Both colours work through the blue-green
window: the old bundle shows the API's own text for a 429, and the old colour does not count.
Turning on the address limits is a deferred runbook step: set the trusted-proxy list, pass its live
probe, then set the variable; unset in the reverse order.

## Module boundaries

`platform` owns the counting (`throttling.py`), `identity` applies it. No cross-module import.

## Out of scope

- Any change to an existing limit, its rate or its key.
- Limits in other modules, and limits at the gateway or the edge.
- Setting values on a host (`hg-vps-env`), the Arabic copy review (`hg-arabic-review`).

## Test plan

- **Backend, with real rates through `override_settings`:** the eleventh unsuccessful sign-in is
  429 with `Retry-After`; success neither counts nor is refused below the limit; the wait ends when
  promised and refused attempts do not extend it; another address, and another email, are
  unaffected; known and unknown emails give identical bodies and headers; two addresses in one /64
  are one client and two /64s are two; the address limits do nothing while off and refuse when on;
  API and admin share one count; simultaneous attempts cannot exceed the limit; the outage column
  above; no email in any key or log line.
- **Dashboard unit:** header parsing, rounding, each Arabic plural form, the fallback, and every
  listed surface.
- **e2e (one flow, about 15 s, `e2e/login-throttle.spec.ts`):** reach the real limit for a unique
  address, then the form shows the wait in English and, after switching, in Arabic with no Latin
  letters; a different address in the same browser still gets the ordinary answer. It proves the
  header crosses the two origins in a real browser, which no unit test can. Not covered: waiting the
  time out (a backend test moves the clock), the address limits (off in CI), Safari and iOS.
- **Local and e2e rates:** every new scope is raised in `local.py` and `test.py` in the same change.
  `login` is raised only to 20 in 5 minutes, so the flow can reach it; other specs are unaffected
  because successes do not count.

## ADR

Extends ADR-0080; no second ADR.

## Open questions

None.
