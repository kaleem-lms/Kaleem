---
name: msg-realtime
phase: v1 (wave 4, msg stream)
modules: [messaging]
status: approved (conductor, 2026-12-22; dec-msg-realtime answered by the owner)
created: 2026-12-22
closed: null
---

## Goal

A new chat message reaches the other person's open browser in about a second instead of at the
next poll (up to 10 s in an open thread, 30 s for the list and the badge). ADR-0050 (accepted,
`dec-msg-realtime`) fixes how: a **separate relay container** (`inbox`, escape hatch E5), a
**notifier and not a carrier**, with polling kept as the fallback.

Three constraints shape everything below:

1. **A live lesson call is never affected by this unit's code or its releases.**
2. **It ships "not configured".** With the new variable absent, the dashboard polls exactly as
   today and the deploy succeeds.
3. **The API stays the only place that decides who may read what.** The socket says "chat 12 has
   something new"; the browser fetches through the existing endpoints.

Decisions followed: `dec-msg-realtime` (ADR-0050), ADR-0035, ADR-0037, ADR-0064 (signaling),
ADR-0067 (pub/sub stays on the broker Redis), ADR-0029, ADR-0056 (CSP), ADR-0023.
`needs_adr: none`: ADR-0050 covers the container, the boundary and E5.

## User flow

1. A person signs in. In the background the dashboard asks the API for a realtime ticket and
   opens one socket. Nothing on screen says so.
2. Someone sends or unsends a message in a chat they are a member of. Within about a second the
   open thread, the chat list and the unread badge update.
3. **The socket drops** (deploy, network, expiry): the dashboard reconnects with backoff and
   refreshes once on reconnecting. Polling never stopped, so nothing is missed.
4. **Not configured, relay down, or socket blocked:** same screens, today's speed, no error
   shown.
5. **More than five tabs:** the oldest tab's socket is closed and that tab polls.

There is no new screen, text or setting, so no Arabic copy.

## Design

```
send_message / send_attachment / unsend_message
   └─ on commit: PUBLISH kaleem.inbox.v1 {"chat_id", "user_ids"}   (broker Redis)
        └─ inbox container: one subscriber → the sockets of those users
             └─ {"type":"chat","chat_id":12} → browser refetches through the API
```

### Relay (`backend/inbox/`, new top-level package)

Same image as Django and signaling, run as `uvicorn inbox.app:app` on port 9001. No Django, no
database.

- `WS /ws/inbox`. The browser offers `["kaleem.inbox.v1", <token>]`, the same handshake shape as
  signaling. The server sends `{"type":"ready"}` once the socket is registered, then
  `{"type":"chat","chat_id":n}`. A client sends nothing; any frame from one closes it (4400).
- **Token.** Reuses the `signaling.tokens` codec unchanged, with two independent layers keeping
  the two purposes apart: the HMAC key is derived from `DJANGO_SIGNALING_SECRET` for this purpose
  only, and the claim names the inbox. A room token cannot open an inbox, and an inbox token
  cannot open a room. No new secret.
- **Lifetime.** 15 minutes. The socket is closed (4401) when its token expires, so a session is
  re-checked by the API at least that often.
- **Limits.** 5 sockets per user (the oldest is closed with 4410) and 4,000 in total (1013),
  under a descriptor limit of 65,536 set in compose.
- **A slow browser cannot delay another.** The subscriber only adds the chat id to each socket's
  pending set; each socket's own task sends it, at most one batch a second, so a burst becomes
  one refresh.
- **Subscriber failure is loud.** If the Redis subscription ends for any reason, the relay marks
  itself not ready, logs the error class, closes every socket (1013), refuses new ones and
  retries with backoff. An open socket therefore always means a live subscription (ADR-0050 R2).
- `/health/live/` is the process (used by compose and so by Traefik routing);
  `/health/ready/` is 200 only with a usable secret **and** a live subscription.

`signaling/` is **not modified**. Its fingerprint (ADR-0064) covers that package and the
installed distributions, so this unit's releases leave the running relay, and every call, alone.

### Publishing (`kaleem/messaging/realtime.py`)

- Recipients are the chat's **current members**, the author included (their other tabs). A
  removed group member is not told. **A parent reading a child's chat is not a member and is not
  pinged**; they keep today's polling. This matches `msg-notifications`.
- `transaction.on_commit(..., robust=True)`: a rolled-back send publishes nothing. The Redis call
  has 0.25 s timeouts; a failure is one WARNING with the error class and never fails the send.
- Not configured: no recipient query and no publish.

## Data model delta

None. No migration.

## API delta

`POST /api/v1/messaging/realtime/` (session and CSRF, any signed-in user, `Cache-Control:
no-store`) → 200:

```json
{"url": "wss://<ws host>/ws/inbox", "token": "<ticket>"}
```

Not configured (`DJANGO_INBOX_URL` or the signing secret blank): 200 `{"url": null, "token": null}`.
Not an error, because it is the expected state until the setup step. No throttle: a ticket costs
less than the list poll beside it, and the client's backoff bounds it. Existing endpoints are
unchanged.

## Frontend

- `<MessagingRealtime />`, rendering nothing, mounted once in `routes/_authed.tsx` by path
  import. The lesson room is under `_call`, not `_authed`, so **no chat socket exists on the call
  page**.
- One attempt = ticket, then socket, with a 10 s connect deadline. A null `url`, a 401/403/404
  from the ticket, or close code 4410 stops it for this mount. Anything else reconnects forever
  with full-jitter backoff, 1 s doubling to 60 s, reset by `ready`.
- `ready` and `chat` invalidate the thread poll, the list and the unread queries. In a hidden tab
  they are only marked stale, and refetch when the tab is shown.
- **Poll intervals do not change** (10 s and 30 s). ADR-0050 asks for a slow poll that keeps
  running; keeping today's means a silent stall costs at most today's delay, and the reading
  parent needs no special case. Slowing them is left to `rch-capacity-measurement`.
- CSP: the start-up hook accepts an **optional** `KALEEM_INBOX_URL` and adds it to `connect-src`
  in both policies, only when it is set and differs from the signaling origin. Unset, the policy
  is byte-identical to today's. CI needs it because the two relays have different ports there.
- "Done" = deployed to staging in the not-configured state with polling verified, then live
  delivery verified once `INBOX_URL` is set.

## Infrastructure (conductor review, `hg-shipsh-review`)

- **Compose:** one new shared service, `inbox`: image `${DEPLOY_SHA}`, 512 MB and 1 CPU limits,
  `nofile` 65536, no published port, no `depends_on`. It gets **only** the signing secret and the
  Redis URL, not `.env.production`. Traefik: `Host(WS_DOMAIN) && PathPrefix(/ws/inbox)` with an
  explicit higher priority, on the existing host and certificate, so no DNS change. Both Django
  colours get `DJANGO_INBOX_URL=${INBOX_URL:-}` and the dashboard `KALEEM_INBOX_URL=${INBOX_URL:-}`.
- **ship.sh:** `inbox` joins `SHARED_SERVICES`; after the signaling check, a readiness check that
  **only warns**. Nothing about the inbox can roll a deploy back.
- **ci.yml:** coverage of `inbox`, the e2e job starts it, semgrep scans it. The deploy file list
  already carries the compose file and both scripts.
- It is recreated on every deploy. That costs a chat reconnect and nothing else.

**Switching it on** is one line, `INBOX_URL=wss://<WS_DOMAIN>`, in `.env.production`, at the
deferred setup step. ⚠ `signaling` loads that whole file, so **any** edit to it makes compose
recreate signaling on the next `up -d` (checked with `docker compose config --hash`: adding the
`inbox` service leaves signaling's hash unchanged; adding a line to the env file changes it).
Clients ride that out (ADR-0064), but it is done with no lesson in progress, together with the
other deferred variables. Removing the line switches it off, with the same caveat.

**Blue-green.** Additive throughout. The old colour does not publish; an old dashboard bundle
never asks for a ticket. Rolling back to a SHA from before this unit leaves `inbox` restarting
(its package is not in that image): the deploy warns, the ticket is a 404, clients poll.

## Module boundaries

`messaging` owns the feature and imports only `inbox.tokens`, as `scheduling` does
`signaling.tokens`. New import-linter contracts: `inbox` imports neither `kaleem` nor `django`;
`signaling` does not import `inbox`. No new edge between Django modules, no bus event.

## Personal data (ADR-0023)

- **What:** a chat id and its members' user ids, some of them children's. No text, name, email or
  chat kind.
- **Why:** to know which open browsers to nudge.
- **How long:** in memory while in transit. Redis pub/sub stores nothing; the relay forgets a
  socket when it closes. Ids and tokens are not logged.
- **Who sees it:** a member's own browser gets the chat id. Nobody gains access to anything they
  could not already read.

## Out of scope

Typing indicators, presence, "Seen" marks, the notification bell, live membership changes, pings
for a reading parent, slower polling, more than one relay replica, and any change to
`signaling/`.

## Test plan

- **Tokens:** each purpose refused by the other's verifier, by the key alone and by the claim
  alone; expired, tampered and malformed refused.
- **Relay:** no, wrong or reversed offer → 4401; `ready` after registering; delivery only to the
  named users; burst coalesced; sixth socket evicts the first; total cap; closed at expiry; client
  frame → 4400; malformed publish skipped and the next one delivered; subscriber failure closes
  sockets, turns ready to 503 and recovers; a stalled socket does not delay another.
- **Publish:** after commit only; text, attachment and unsend; direct and group recipients, a
  removed member and a reading parent excluded; Redis down → the send still returns 201; not
  configured → no query, no publish; the payload holds exactly two keys.
- **API:** configured and not configured shapes; anonymous and missing-CSRF refused; `no-store`.
- **Dashboard:** every stop and retry rule with fake timers, the deadline, hidden-tab behaviour,
  cleanup on unmount, and polling unaffected in each failure.
- **Deploy scripts:** the service lists match; the warn-only check returns 0 for a missing, a
  failing and a ready container.
- **e2e (D3), 2 flows, about 40 s:** live delivery across two browser contexts, sooner than a poll
  could bring it, with frames that carry only an id; and delivery again after a dropped socket
  reconnects. **Not proven:** Traefik's path routing and the real container (staging check once
  configured), Safari and iOS, capacity.

## Open questions

None. Transport, container and rollout were answered by `dec-msg-realtime`.
