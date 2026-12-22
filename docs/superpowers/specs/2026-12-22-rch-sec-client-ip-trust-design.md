---
name: rch-sec-client-ip-trust
phase: v1 programme (wave 1, sec stream)
modules: [gateway (infra compose, ship.sh), settings (backend `config/settings`)]
status: draft
created: 2026-12-22
closed: null
---

## Goal

Every control that counts or records "per client address" uses one definition of that address,
and a request cannot choose it. The gateway decides which peers may state a forwarded address;
the API reads the address from a fixed position in the chain. `rch-ratelimit-drf` builds its
per-address limits on this.

Per `rch-d-security-disclosure` this document describes the control only; anything more is in the
unit's private record.

Grounded in backend `4512be2`, infra `3f0ea67`, meta `4b165e4`. The programme entry names
`infra/traefik/traefik.yml`; that file no longer exists. Traefik's static configuration is the
`traefik` service's `command:` flags in `docker-compose.production.yml` (ADR-0019 amendment).

## User flow

None visible. A person who reaches a per-address limit still gets the same 429 with `Retry-After`.

## The change

**1. Gateway: an explicit trusted-peer list (infra).** One flag on the `traefik` service:

```yaml
- --entrypoints.websecure.forwardedHeaders.trustedIPs=${TRUSTED_PROXY_IPS:-}
```

- `TRUSTED_PROXY_IPS` is a comma-separated list of networks: the edge provider's published ranges.
  It is an operator value in `.env.production`, never committed.
- From a listed peer Traefik keeps the forwarded headers and appends the peer. From any other peer
  it discards them and writes the peer alone.
- It is **optional**. Unset or empty means no peer is trusted, which is Traefik's own default, so
  a missing value changes nothing and fails no deploy.
- Only `websecure` takes the flag. `web` redirects to https and answers ACME challenges.

**2. API: a fixed position in the chain (backend).** `REST_FRAMEWORK["NUM_PROXIES"] = 2` in
`config/settings/base.py`, inherited by every settings module. DRF's `get_ident` then takes the
second entry from the end, or the only entry when there is one:

| Request | `X-Forwarded-For` at the API | Address used |
| --- | --- | --- |
| through a listed edge | `<anything the client sent>, client, edge` | `client` |
| from any other peer | `peer` | `peer` |
| no gateway (CI, tests) | absent | `REMOTE_ADDR` |

It is a constant, not a variable, because it is right in all three rows. The existing callers get
it with no edit: every `ScopedRateThrottle`, the anonymous side of `UploadThrottle`, and the
`remote_ip` the teacher-application form passes to the security check.

**3. A malformed list cannot reach the gateway (infra).** Traefik exits on an invalid entry, which
would take every route offline. `ship.sh` gains step 0b, before anything is pulled or stopped: it
reads the resolved flag from `docker compose config` and refuses to start unless the list is empty
or every entry is an IPv4 network of /8 to /32 or an IPv6 network written `<groups>::/n` with n
from 16 to 128. The message names the entry's position, never its value, because deploy logs are
public.

**4. CI proves the pair against a real Traefik (meta).** The image tag `traefik:v3` floats, so the
chain's shape is tested, not assumed (see Test plan).

**Rules for later code (in the ADR).** Take the address from DRF's `get_ident` only. Never read
`X-Real-Ip`, `X-Forwarded-Host` or the first `X-Forwarded-For` entry, and keep
`USE_X_FORWARDED_HOST` off. `ALLAUTH_TRUSTED_PROXY_COUNT` stays unset: allauth raises when the
chain is shorter than the count, the API mounts no allauth view, and kaleem calls no allauth code
that limits by address.

Verified locally on 2026-12-22 against `traefik:v3` (3.7.19) and `v3.8.0`: an empty value behaves
as no flag, a listed peer yields the first row, an unlisted peer the second, and a malformed entry
stops the process.

## Data model delta

None. No migration.

## API delta

None. No route, status code or body changes.

## Frontend

None.

## Personal data (ADR-0023)

- **What:** client IP addresses, a category these stores already hold. Traefik's access-log field
  `ClientHost` holds the forwarded chain when the peer is listed.
- **Why:** abuse limits and operations.
- **How long:** throttle keys for the limit's window (at most a day); access logs at most 30 days
  (ADR-0068).
- **Who sees it:** operators with host access. gunicorn logs no address (ADR-0053). The security
  check's provider receives the address with the token, as `docs/architecture/curriculum.md` says.

## Deploy

- Compatible across the blue-green window: with the list unset, both colours see the same chain.
- **Order:** set `TRUSTED_PROXY_IPS` only once a release with `NUM_PROXIES` is live, and unset it
  before rolling back to a release without it.
- **Landing recreates Traefik**, because its command changes: a few seconds with no route, and
  every open WebSocket through it closes and reconnects (ADR-0064). Media does not pass through
  Traefik. Landing does not change `signaling`'s definition; `ship.sh` recreates it only if its
  fingerprint differs.
- **Setting the variable later recreates more:** every service with `env_file: .env.production`,
  including `signaling` and `postgres`, as any edit of that file does.
- Both happen with no lesson in progress.

## Module boundaries

No kaleem module changes. A settings value, the gateway, `ship.sh` and CI scripts.

## Out of scope

- New or changed limits, login throttling, IPv6 grouping (`rch-ratelimit-drf`).
- DNS records and proxy modes (`hg-dns`), and setting the variable on a host (`hg-vps-env`). Both
  are deferred to the setup step; this unit works in either proxy mode.
- Pinning the Traefik image. `signaling` and `inbox` read no client address.

## Test plan

- **Backend:** `get_ident` over each row of the table, longer chains, IPv6 and spacing; the
  teacher-application limit counts one client as one whatever entries it sends first, and counts
  two clients behind one edge separately; the security check gets the same address; production
  settings carry the value.
- **Infra:** a table of accepted and refused lists; `ship.sh` stops before the pull on a refused one.
- **Meta CI, real Traefik:** the loaded configuration has the exact list when set and none when
  unset; end to end through the production flags, a listed and an unlisted peer give the two chain
  shapes above.
- **Staging:** the live probe in the plan, run by the conductor.
- **Playwright: none, by design.** The e2e topology has no gateway and nothing visible changes.
  e2e time budget: 0.

## ADR

This unit creates the rate-limiting ADR with its "Trusted proxies" section;
`rch-ratelimit-drf` completes it. Next free number is 0080 (0079 is in flight); the conductor
confirms.

## Open questions

None.
