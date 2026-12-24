---
number: 0080
title: Rate limiting, and the one definition of a client address
status: accepted
date: 2026-12-22
---

# ADR-0080: Rate limiting, and the one definition of a client address

## Context

Some controls count or record "per client address": the scoped throttles, the upload throttle for
a visitor with no session, and the address passed to the security check on public forms. The API
is reached through one gateway (Traefik), and in some environments an edge provider's network
stands in front of the gateway. All of these controls need one definition of the client address,
and a request must not be able to choose it.

This record holds the decisions about rate limiting. It starts with the trusted proxies.
`rch-ratelimit-drf` adds the limits themselves.

## Decision

### Trusted proxies

**The gateway decides which peers may state a forwarded address.** The `traefik` service carries

```yaml
- --entrypoints.websecure.forwardedHeaders.trustedIPs=${TRUSTED_PROXY_IPS:-}
```

`TRUSTED_PROXY_IPS` is a comma-separated list of networks: the edge provider's published ranges.
From a listed peer Traefik keeps the forwarded headers and appends the peer. From any other peer
it discards them and writes the peer alone. Unset or empty trusts no peer. Only `websecure` takes
the list: `web` redirects to https and answers ACME challenges.

**The API reads the address from a fixed position in the chain.** `REST_FRAMEWORK["NUM_PROXIES"]`
is `2`, so DRF's `get_ident` takes the second `X-Forwarded-For` entry from the end, or the only
entry when there is one:

| Request | `X-Forwarded-For` at the API | Address used |
| --- | --- | --- |
| through a listed edge | what the client sent, then `client`, then `edge` | `client` |
| from any other peer | `peer` | `peer` |
| no gateway (CI, tests) | absent | `REMOTE_ADDR` |

The count is a constant and not an environment value, because it is right in all three rows.

**The list is an operator value and is not committed.** It belongs to whichever provider is in
front of a given environment, and it changes on that provider's schedule.

**A list the gateway cannot load never reaches it.** Traefik exits on an entry it cannot read.
`ship.sh` step 0b reads the resolved flag back and refuses to start, before anything is pulled or
stopped, unless every entry is an IPv4 network of /8 to /32 or an IPv6 network written
`<groups>::/n` with n from 16 to 128. It names the entry's position and never its value.

**CI proves the pair against a real Traefik.** The image tag `traefik:v3` floats, so the shape of
the chain is tested: `check-traefik-static-config.sh` reads the loaded configuration, and
`check-client-address-chain.sh` sends a request through the production flags from a listed and
from an unlisted peer.

### Rules for later code

- Take the client address from DRF's `get_ident` only.
- Never read `X-Real-Ip`, `X-Forwarded-Host` or the first `X-Forwarded-For` entry.
- Keep `USE_X_FORWARDED_HOST` off.
- Leave `ALLAUTH_TRUSTED_PROXY_COUNT` unset. allauth raises when the chain is shorter than the
  count, and the API mounts no allauth view.

### Limits

| Scope | Counts | Per | Limit | While the cache is away |
| --- | --- | --- | --- | --- |
| `login` | unsuccessful sign-ins, API and Django admin together | email and client network | 10 in 5 minutes | keeps serving |
| `login-address` | unsuccessful sign-ins | client network | 100 in 15 minutes | keeps serving |
| `register-address` | sign-ups | client network | 30 an hour | 503 |
| `register-email` | valid sign-ups | email | 3 a day | 503 |
| `password-check` | change password, add an email, set the primary email, together | user | 10 an hour | 503 |
| `family-mail` | add a child, change a child's email, resend an activation, together | user | 20 an hour | 503 |
| `invite-accept` | entering a parent's invite code | user | 10 an hour | keeps serving |
| `second-step` | wrong second-step codes, app and backup, API and Django admin together | user | 5 in 15 minutes | 503 |

The last column follows ADR-0067: a limit that guards a password re-ask or an outbound email
refuses during an outage. Sign-in does not, so a cache outage never means that nobody can sign
in. The limits that already existed keep their rates and keys.

**`register-email` limits the mail, not the request.** Over it, a sign-up for an address that
already has an account sends nothing and is answered as before; a new account always gets its
one verification email. It is counted after the form is checked and before the address is looked
up, so the count, the answer and the 503 are the same for every address (`id-signup-silent`).

**The two `*-address` limits are off until an operator turns them on.** Until the gateway trusts
the right peers, many visitors can share one address. `DJANGO_ADDRESS_LIMITS_ENABLED` (default
off) says that the list above is in place, or that the host needs none. Off, they neither count
nor refuse. Every other limit works without it.

**Sign-in is counted per email and network together, with a short wait.** A count on the account
alone would let one person's attempts decide whether another can sign in. The wait is at most
five minutes, runs from the first counted attempt and is not extended by refused ones. There is
no lock state, nothing to unlock and no staff action.

**The second step is counted per person and refuses during an outage** (ADR-0084). Reaching it
needs the password, so a count per network would add nothing. Replacing a device and renewing
backup codes also count under `password-check`.

**Only unsuccessful sign-ins count.** An attempt is counted before the password is checked and
given back when the sign-in is accepted (signed in, or passed on to the second step), so
attempts made at the same moment are counted correctly. A family or a class on one connection is
not slowed by signing in correctly. _Amended 2026-12-24 (`id-signin-silent`): an attempt on an
address that is not confirmed is refused, and is counted like any other refusal._

**The answer is the same for every address.** The key comes from the submitted email, normalised,
never from a looked-up account, and the refusal comes before the password check. The key holds a
keyed digest, so no email or address is stored in the clear.

**An IPv6 client is its /64 network.** That is what one home or phone is given, and devices
change address inside it constantly. An IPv4 address is itself, and an IPv4-mapped IPv6 address
is its IPv4 address. A /48 would join unrelated customers.

**A refusal is 429 with `Retry-After`** and `error_code: "throttled"`. The header is exposed to
the dashboard's origin (`CORS_EXPOSE_HEADERS`), which shows the wait in the person's language.

### Rules for later limits

- Count attempts with `platform.throttling.AttemptLimit` (atomic, fixed window, can be given
  back) or one of its DRF adapters. `client_network` is the per-network ident.
- A limit by address is an `AddressThrottle`, so it waits for the operator's setting.
- Choose open or strict for a cache outage on purpose (ADR-0067).
- A new scope ships its `local.py` and `test.py` values in the same change.

## Alternatives considered

- **`forwardedHeaders.insecure=true`.** It accepts the headers from every peer, so the gateway
  would no longer decide who may state an address.
- **The provider's own client-address header.** It ties the API to one provider and needs a
  second path for an environment with no provider in front.
- **A middleware of our own.** DRF and Traefik already do both halves with one setting each.
- **The count as an environment variable.** One more value to keep in step with the gateway, for
  no case where another number is right.
- **Committing the ranges.** A list in the repository goes stale without a deploy, and it would
  have to differ per environment.
- **A lasting account lock.** It needs an unlock path, and someone else can cause it.
- **A delay inside the request.** It holds a worker for the length of the delay.
- **A security check after some failures, or recognising a returning browser.** Each needs a
  provider or a new cookie and its privacy text. A later unit may add one.

## Consequences

- One function gives every per-address control the same answer, with no edit at the callers.
- The list has to be refreshed when the provider changes it (`docs/runbook/deploy.md`, Trusted
  proxies). A peer that is not listed is treated as the client, so a request still cannot choose
  its address.
- Order matters: set the variable only once a release with `NUM_PROXIES` is live, and unset it
  before rolling back to a release without it.
- A second proxy layer between the edge and the API would change the position of the client's
  entry; adding one means revisiting the count.
- A sign-in from one email and network can be delayed by up to five minutes after ten wrong
  passwords from that same place.
- A rate is one line in `base.py`; rolling a limit back is a revert with no data to undo.
