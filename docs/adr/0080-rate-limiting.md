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
  count, the API mounts no allauth view, and kaleem calls no allauth code that limits by address.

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

## Consequences

- One function gives every per-address control the same answer, with no edit at the callers.
- The list has to be refreshed when the provider changes it (`docs/runbook/deploy.md`, Trusted
  proxies). A peer that is not listed is treated as the client, so a request still cannot choose
  its address.
- Order matters: set the variable only once a release with `NUM_PROXIES` is live, and unset it
  before rolling back to a release without it.
- A second proxy layer between the edge and the API would change the position of the client's
  entry; adding one means revisiting the count.
- IPv6 grouping and the limits themselves are `rch-ratelimit-drf`'s.
