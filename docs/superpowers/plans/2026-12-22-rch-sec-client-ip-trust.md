---
spec: docs/superpowers/specs/2026-12-22-rch-sec-client-ip-trust-design.md
status: draft
---

Three repos, branch `feat/rch-sec-client-ip-trust` in each: backend and infra (worktrees per
runbook section 1) and meta (`meta-rch-sec-client-ip-trust`). No migration, no dependency change,
no floor edit, no Playwright spec (the spec says why). Mutation-check every regression test:
revert the fix, see red, restore, and record the failure line. Test addresses come from the
documentation ranges only (`192.0.2.0/24`, `198.51.100.0/24`, `203.0.113.0/24`, `2001:db8::/32`).
Commit messages and comments describe the control only.

## Steps

### Backend (`backend-rch-sec-client-ip-trust`)

1. [ ] **Tests first**, new `kaleem/platform/tests/test_client_address.py`, driving
   `BaseThrottle().get_ident` with a `RequestFactory` request whose `REMOTE_ADDR` is the gateway:
   - parametrized: no header gives `REMOTE_ADDR`; `peer` gives `peer`; `client, edge`,
     `a, client, edge` and `a, b, client, edge` give `client`; the same with no spaces and with
     IPv6 addresses;
   - `settings.USE_X_FORWARDED_HOST` is false.
2. [ ] In `kaleem/curriculum/tests/test_application_public_api.py`, beside the existing
   address-limit test and with the real rates:
   - six posts with a different first entry each and the same `client, edge` ending: the sixth is
     429, and a different client behind the same edge is still accepted;
   - with `captcha_on`, `verify` receives `client`.
3. [ ] In `tests/settings/`, new `test_num_proxies.py`: importing `config.settings.production`
   gives `REST_FRAMEWORK["NUM_PROXIES"] == 2` (follow `test_cache_settings.py`'s import fixture).
4. [ ] See 1 to 3 red, then add `"NUM_PROXIES": 2` to `REST_FRAMEWORK` in
   `config/settings/base.py` with a short comment: what the two entries are, and the ADR.
   `local.py` and `test.py` spread the base dict; do not repeat it there.

### Infra (`infra-rch-sec-client-ip-trust`)

5. [ ] **Tests first** in `scripts/test-deploy-lib.sh`, for a new `trusted_proxies_error LIST`:
   - returns 0 and prints nothing: empty; one IPv4 network; IPv4 and IPv6 mixed;
   - returns 1 and prints the 1-based position: a word, a space after a comma, an empty entry
     (`a,,b`, trailing comma), an octet over 255, no prefix, `/33`, `/0`, `/7`, IPv6 `/0`, `/129`;
   - a refused entry's text never appears in the output.
6. [ ] Implement it in `scripts/deploy-lib.sh` (pure bash, no Docker).
7. [ ] `docker-compose.production.yml`: the one flag from the spec on `traefik`, with a comment
   (what the list is, empty trusts nobody, the ADR).
8. [ ] `scripts/ship.sh` step 0b, right after 0a and before the first image operation: read the
   flag's value from `docker compose ... config` (strip YAML quotes), call the function, exit 1
   on a refusal. Print nothing from the resolved configuration. Test: extend `test-deploy-lib.sh`
   to assert that step 0b precedes `prune_superseded` and `pull` in `ship.sh`.
9. [ ] `.env.production.example`: a commented `# TRUSTED_PROXY_IPS=` entry. Say it is optional,
   the format, that the values are the edge provider's published ranges, that the ranges are not
   committed, and the set-after / unset-before order.

### Meta (`meta-rch-sec-client-ip-trust`)

10. [ ] `.github/scripts/test-check-traefik-static-config.sh` first: add the flag to
    `base_flags`; new failing fixtures: the flag removed, the flag hardcoded to a network, and
    `--entrypoints.websecure.forwardedHeaders.insecure=true` added. Then
    `check-traefik-static-config.sh`: resolve once with the variable unset (no trusted list, not
    insecure, on either entrypoint) and once with a two-network probe value (exactly that list on
    `websecure`, none on `web`).
11. [ ] New `.github/scripts/check-client-address-chain.sh <compose-file>` and its
    `test-check-client-address-chain.sh`. On a private Docker network with nothing published:
    start the real image on the real flags plus a file provider routing `websecure` to a pinned
    echo container (`traefik/whoami`, by digest), then send a request carrying
    `X-Forwarded-For: 198.51.100.9, 203.0.113.7` from a client container with a fixed address.
    - Variable unset: the echo sees exactly one entry, the client container's address.
    - Variable set to that address: it sees `198.51.100.9, 203.0.113.7, <client container>`, so
      the second entry from the end is `203.0.113.7`.
    - Self-test: a compose without the flag fails the second case, one with `insecure=true` fails
      the first. Clean up containers and network on every exit path.
12. [ ] `.github/workflows/ci.yml`: run the new self-test and check in the step "The deploy
    pipeline's scripts and service lists", after the Traefik config check.
13. [ ] `docs/adr/0080-rate-limiting.md` (number from the conductor): context, the "Trusted
    proxies" decision (the table, the rules for later code, allauth's setting left unset, why the
    count is a constant and the list is not committed), alternatives (`insecure=true`; the
    provider's own client-address header, which ties the API to one provider; a middleware of our
    own), consequences. State that `rch-ratelimit-drf` adds the limits.
14. [ ] `docs/runbook/deploy.md`: a "Trusted proxies" section with the variable's row, how to set,
    refresh (each quarter, and when the provider announces a change) and remove it, the order
    rule, what is recreated, and the live probe below. `docs/runbook/log-retention.md`: one line
    on `ClientHost`. `docs/architecture/platform.md`: three lines under "Per-environment
    settings" pointing to the ADR.
15. [ ] Pin backend and infra (conductor).

### Gates

16. [ ] `backend-gate.sh <wt>` full; `bash scripts/test-deploy-lib.sh` in infra; in meta, the four
    scripts of steps 10 and 11 against the infra worktree's compose file; `shellcheck` on changed
    scripts; `gitleaks-range.sh` on all three branches.

Text for the conductor-only files: a D3 row, "`platform` — client address trust: ❌ by design", with
what proves it (steps 1, 2, 5, 11) and what does not (the live probe); a journal line.

## Conductor review list (pre-approved kinds of change)

| File | Change |
| --- | --- |
| `infra/docker-compose.production.yml` | one flag on `traefik` |
| `infra/scripts/ship.sh` | step 0b, a refusal before anything is pulled |
| `infra/scripts/deploy-lib.sh` | one pure function |
| `.github/workflows/ci.yml` | two lines in an existing step |

**This deploy recreates Traefik.** It does not change `signaling`'s definition, and none of this
unit's code is in its fingerprint, but a rebuilt image with newer OS packages can still recreate
it; the log line "signaling unchanged" or "signaling changed" says which. Land with no lesson in
progress.

## Live probe (conductor only)

Record pass or fail. Never paste an address, a key or a header into a PR, the journal or a public
log. `<API>` is the environment's `API_DOMAIN`.

**A. After landing, variable unset**

1. Before the merge, on the host:
   `docker inspect -f '{{.Name}} {{.Created}}' kaleem-traefik-1 kaleem-signaling-1`. Repeat after
   the deploy: Traefik's time has changed, and `signaling`'s matches the deploy log's line.
2. `curl -s -o /dev/null -w '%{http_code}\n'` for `https://<API>/health/live/`, the dashboard's
   `/login` and the marketing home: 200 each. Signing in works, and a chat still updates.
3. On the host, in the live colour:
   `docker exec kaleem-django-$(cat /opt/kaleem/.active-color)-1 python -c "import django; django.setup(); from rest_framework.settings import api_settings; print(api_settings.NUM_PROXIES)"`
   prints `2`.

**B. After the variable is set (setup step, `hg-vps-env`)**

1. With no lesson in progress and A passed, add `TRUSTED_PROXY_IPS` to `.env.production` from the
   provider's published IPv4 and IPv6 lists (commas, no spaces), then run
   `ship.sh <the live SHA>`. A refusal at step 0b names the bad entry's position and changes nothing.
2. From your machine note your public address: `curl -4 -s https://<API>/cdn-cgi/trace | grep '^ip='`.
   No such line means the host is not behind the edge; take the address another way. The probe is
   the same.
3. Send four requests, each with a different first entry. The body is empty, so nothing is stored
   and no mail is sent. Expect 400 or 503 each time, never 201:

   ```bash
   for n in 1 2 3 4; do
     curl -4 -s -o /dev/null -w '%{http_code}\n' -X POST \
       -H "X-Forwarded-For: 198.51.100.$n" "https://<API>/api/v1/curriculum/teacher-applications/"
   done
   ```

4. On the host:
   `docker exec kaleem-redis-cache-1 redis-cli --scan --pattern '*throttle_teacher-application_*'`.
   **Pass:** one new key, ending in your address, and none containing `198.51.100.`.
5. Repeat step 3 once from a second network (a phone hotspot). **Pass:** a second key, ending in
   that network's address.
6. Send two more from the first network. **Pass:** the second is the sixth and answers 429 with
   `Retry-After`; the second network still does not get 429.
7. Delete only the keys this probe made: `redis-cli del <key>` for each, and the matching
   `*throttle_upload_<address>`.

If B fails, unset the variable, run `ship.sh <the live SHA>` again and repeat A.

## Risks

- **A wrong list takes the gateway down.** Step 0b refuses it before anything changes. A form the
  check accepts and Traefik does not would still stop Traefik; the accepted forms are deliberately
  narrow for that reason.
- **The provider's ranges change.** An unlisted peer is treated as the client, so a request still
  cannot choose its address. The quarterly refresh covers it.
- **`traefik:v3` floats** and a release could change how the chain is built. Step 11 runs in CI on
  whatever the tag points at.
- **Order.** The variable without `NUM_PROXIES`, or a rollback past this unit with it set, is
  covered by the order rule in the runbook.
- **CI scripts and `ci.yml`** are a serialization point: merge master in (never rebase) before landing.

## Verification

Each step has its own red then green run. The whole is verified by the full gates, green CI on the
meta PR including the chain check, probe A after landing and probe B at the setup step. The unit
is not fully proven live until B passes; the hand-back says so.
