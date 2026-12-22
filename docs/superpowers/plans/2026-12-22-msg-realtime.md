---
spec: docs/superpowers/specs/2026-12-22-msg-realtime-design.md
status: draft
---

Worktrees `backend-`, `dashboard-` and `infra-msg-realtime` plus `meta-msg-realtime`, all on
`feat/msg-realtime`. No migration, no new dependency, no beat entry, no floor edit. One landing.

**Hard rule:** `git diff origin/main...HEAD --stat -- signaling requirements Dockerfile` in backend
is empty at hand-back. Any change there recreates signaling and drops live calls' sockets.

## Steps

### Backend

1. [ ] **Tokens.** Tests first, `inbox/tests/test_tokens.py`: round trip; expired, tampered and
   malformed → `TokenError`; `signaling.tokens.verify` with the raw secret refuses an inbox
   token; `verify_inbox` refuses a room token, **and** refuses a room claim signed with the inbox
   key (the claim layer alone). Then `inbox/tokens.py`: `inbox_key(secret)` (HMAC-SHA256 of a
   fixed label), `mint_inbox(user_id, expires_at, secret)`, `verify_inbox(raw, secret, *, now)`,
   wrapping `signaling.tokens.mint/verify` with `RoomToken(room_id="inbox", is_teacher=False)`.
2. [ ] **Registry.** Tests, `test_registry.py`: add and remove; the sixth socket of one user
   returns the oldest to evict; the total cap refuses; one user's sockets never appear for
   another. Then `inbox/registry.py`. A connection holds its socket, a pending set of chat ids
   and an `asyncio.Event`.
3. [ ] **Relay.** Tests, `test_app.py` with Starlette's `TestClient` and a fake pub/sub (every
   blocking receive has a deadline; see the `test_media_state` hang in `ISSUES.md`): the relay
   rows of the spec's test plan, plus `test_signaling_does_not_serve_the_inbox_path` (a socket to
   `/ws/inbox` on `signaling.app` is refused) and a log test: no token or user id in any record.
   Then `inbox/app.py` (endpoint, supervised subscriber, both health routes) and
   `inbox/logconf.json` (signaling's, with an `inbox` logger, reusing
   `signaling.logconf.RedactQueryString`).
4. [ ] **Boundaries.** In `pyproject.toml`: `inbox` in `root_packages`, `inbox/**` in the coverage
   `include`, the contracts "inbox imports neither kaleem nor django" and "signaling does not
   import inbox". Show each red with a planted import.
5. [ ] **Publishing.** Tests, `kaleem/messaging/tests/test_realtime.py`, using
   `django_capture_on_commit_callbacks` and a patched client: the publish rows of the test plan,
   for `send_message`, `send_attachment` and `unsend_message`. Then `kaleem/messaging/realtime.py`:
   `is_configured()`, `publish_activity(chat)`, `ticket(user)`, and one cached client on
   `settings.CELERY_BROKER_URL` (ADR-0067: pub/sub stays on the broker) with 0.25 s connect and
   read timeouts, catching `redis.RedisError` only. Call it inside the three existing
   `transaction.atomic()` blocks in `services.py`. Setting:
   `INBOX_URL = env("DJANGO_INBOX_URL", default="")`.
6. [ ] **Ticket endpoint.** Tests in `test_api.py`: configured and not configured shapes, the
   token verifies for the caller, anonymous 403, missing CSRF 403
   (`APIClient(enforce_csrf_checks=True)`), `no-store`. Then `RealtimeTicketView` at
   `messaging/realtime/`. Document `DJANGO_INBOX_URL` in `.env.example`.

### Dashboard

7. [ ] **Hook.** Tests first, `src/features/messaging/realtime.test.tsx` (injected socket, fake
   timers): the dashboard rows of the test plan. Then `messagingApi.realtimeTicket()` and
   `src/features/messaging/realtime.ts(x)` with `MessagingRealtime`, mounted in
   `routes/_authed.tsx` by path import. Export `pollKey` from `thread.ts`. Do not generalise
   `useSignaling`: its retry budget and terminal rules belong to calls. `pnpm build` must stay
   inside the bundle budget.
8. [ ] **CSP.** Extend `docker/test-runtime-config.sh` first: unset or empty → both policies
   byte-identical to today's; set → added once to both; equal to the signaling origin → not
   repeated; malformed (path, https, semicolon, space, quote) → refused. Then
   `40-kaleem-runtime-config.sh`, using the existing `check_optional`.
9. [ ] **e2e.** New `e2e/messaging-realtime.spec.ts`, serial, on `groupTeacher` and
   `groupStudentA` (seeded, actively linked; their direct chat is used by no other spec). Both
   flows: wait for the student's `ready` frame, wait for one `messages/?after=` response to
   finish, **then** send, and require the text within 5 s. The next poll is 10 s away, so a poll
   cannot satisfy it.
   - **Live delivery.** Uses the browser's real socket, so the enforced CSP is exercised. Also
     asserts every frame after `ready` is exactly `{type, chat_id}`.
   - **After a drop.** `page.routeWebSocket(/\/ws\/inbox/)` forwards to the relay, closes the
     first socket with 1012, waits for the second one's `ready`, then the same assertion.

   Mutation checks: no publish → flow 1 red; no reconnect → flow 2 red.

### Infra

10. [ ] **Compose** (`docker-compose.production.yml`), after `signaling`, which is not edited:

    ```yaml
    inbox:
      image: ghcr.io/kaleem-lms/backend:${DEPLOY_SHA:-latest}
      command: >
        uvicorn inbox.app:app --host 0.0.0.0 --port 9001
        --ws-max-size 1024 --log-config inbox/logconf.json
      restart: unless-stopped
      logging: *kaleem-logging
      mem_limit: 512m
      cpus: 1.0
      ulimits:
        nofile: 65536
      environment:
        - DJANGO_SIGNALING_SECRET=${DJANGO_SIGNALING_SECRET:-}
        - INBOX_REDIS_URL=${CELERY_BROKER_URL:-redis://redis:6379/0}
      healthcheck:
        test: ["CMD", "curl", "-sf", "http://localhost:9001/health/live/"]
        interval: 15s
        timeout: 5s
        retries: 3
        start_period: 30s
        start_interval: 1s
      labels:
        - "traefik.enable=true"
        - "traefik.http.routers.inbox.rule=Host(`${WS_DOMAIN:?WS_DOMAIN is required}`) && PathPrefix(`/ws/inbox`)"
        - "traefik.http.routers.inbox.priority=1000"
        - "traefik.http.routers.inbox.entrypoints=websecure"
        - "traefik.http.routers.inbox.tls.certresolver=letsencrypt"
        - "traefik.http.services.inbox.loadbalancer.server.port=9001"
    ```

    `DJANGO_INBOX_URL=${INBOX_URL:-}` on `django-blue` and `django-green`;
    `KALEEM_INBOX_URL=${INBOX_URL:-}` on `dashboard`; `INBOX_URL` documented, commented out, in
    `.env.production.example`. Check: `docker compose config --hash signaling` is the same before
    and after.
11. [ ] **ship.sh.** Tests first in `test-deploy-lib.sh`: `warn_if_inbox_unready` returns 0 and
    warns for no container and for a failing probe, returns 0 quietly when ready. Then the
    function in `deploy-lib.sh` (5 tries, 2 s apart, `docker exec kaleem-inbox-1 curl -sf
    http://localhost:9001/health/ready/`), one call after step 6b, and `inbox` in
    `SHARED_SERVICES`. `restore_signaling` and `choose_signaling_sha` are untouched.

### Meta

12. [ ] **CI** (`ci.yml`): `--cov=inbox` in backend-test; in `e2e-shard`,
    `DJANGO_INBOX_URL: ws://ws.kaleem.localhost:9001`, start uvicorn on 9001 with
    `INBOX_REDIS_URL: redis://localhost:6379/0`, wait on `/health/ready/`,
    `-e KALEEM_INBOX_URL=ws://ws.kaleem.localhost:9001` on the dashboard container, upload
    `/tmp/inbox.log`. `backend/inbox` in `semgrep-scan.sh`'s targets and its test's fixtures.
    `--cov=inbox` in both `justfile` commands. An `inbox` service in `docker-compose.local.yml`.
13. [ ] **Docs.** New `docs/runbook/inbox.md` (what it is, on, off, health, close codes, the
    signaling caveat); the realtime section of `docs/architecture/messaging.md`, whose opening
    says nothing here holds a socket. Send the conductor: the D3 row, the journal line, a setup
    checklist row for `INBOX_URL`, and `--cov=inbox` for `_tools/backend-gate.sh`.

## Risks

- **The inbox takes the deploy down.** Its health is never a gate. What remains is a container
  Docker refuses to *create*, which would fail step 4. **Conductor, before the merge, on
  staging:** `docker run --rm --ulimit nofile=65536 alpine sh -c 'ulimit -n'` prints 65536.
- **The relay is down, so its Traefik route disappears** and retries fall through to signaling's
  router on the same host. Signaling refuses an unknown path before accepting it (step 3 pins
  this), and the backoff bounds the rate at one try per tab per minute. Routing follows
  `/health/live/`, not `/ready/`, so a Redis outage does not cause it.
- **A malformed `INBOX_URL`** stops the dashboard container, like every value its hook checks. The
  runbook gives the exact line and the checklist row verifies it.
- **Load.** One message costs each open member tab up to three small reads, at most once a
  second. `list_chats` is the expensive one (`ISSUES.md`); `rch-capacity-measurement` runs after
  this unit.
- **A flaky timing test.** The 5 s bound sits inside a 10 s poll gap. If CI shows it tight, fix
  the wait for the poll boundary, never the bound upwards.

## Verification

- Each regression test mutation-checked (revert, see red, restore). At least: derived key → raw
  key; claim check removed; `on_commit` → immediate publish; member filter dropped; subscriber
  failure leaving sockets open; 4410 retried.
- `_tools/backend-gate.sh` and `_tools/dashboard-gate.sh` in full; `infra/scripts/test-deploy-lib.sh`,
  `.github/scripts/check-shipsh-services.sh`, `check-published-ports.sh` and
  `test-security-scripts.sh`; `_tools/gitleaks-range.sh` on every range.
- Local e2e slot: the new spec, `messaging*.spec.ts`, `call.spec.ts`, `csp.spec.ts` and
  `security-headers.spec.ts`. CI is the authority.
- **Staging, conductor, after the landing (not configured):** `inbox` is up and ready, the
  signaling container's ID and start time are unchanged by the deploy, messages still arrive by
  polling, no socket is attempted.
- **Staging, at the setup step (configured, no lesson in progress):** two pool accounts see live
  delivery through Traefik; stopping `inbox` leaves chat working by polling; a two-browser call
  keeps running while `inbox` is restarted.
