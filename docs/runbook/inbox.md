# Inbox relay runbook

## What it is

`inbox` tells an open browser that a chat has something new, so the message shows in about a
second instead of at the next poll (ADR-0050). It is a separate process from the backend image
(`uvicorn inbox.app:app`, port 9001, container `kaleem-inbox-1`), with no Django and no database.

It is a notifier, not a carrier. Django publishes a chat id and the member ids on the broker
Redis after a send or an unsend commits; the relay passes the chat id to those members' sockets;
the browser fetches the message through the API. Polling never stops, so anything wrong with the
relay costs speed and nothing else, and no screen shows an error.

It has nothing to do with lessons. `signaling` is a different container with a different
package, and neither imports the other.

## Configuration

| Variable | Set where | Meaning |
| --- | --- | --- |
| `INBOX_URL` | `.env.production`, by hand | `wss://<WS_DOMAIN>`: the signaling host, no path. Unset: not configured |
| `DJANGO_INBOX_URL` | compose, from `INBOX_URL`, on both Django colours | the API mints tickets and publishes only when it is set |
| `KALEEM_INBOX_URL` | compose, from `INBOX_URL`, on `dashboard` | adds the origin to the policy when it differs from signaling's; in production it does not |
| `DJANGO_SIGNALING_SECRET` | already in `.env.production` | the ticket key is derived from it; no new secret |
| `INBOX_REDIS_URL` | compose, from `CELERY_BROKER_URL` | pub/sub stays on the broker Redis (ADR-0067) |

The container gets only the last two. No DNS record or certificate is needed: Traefik sends the
path `/ws/inbox` on the signaling host to this container.

**Not configured** is the state after the first deploy of this unit: the container runs idle,
`POST /api/v1/messaging/realtime/` answers `{"url": null, "token": null}`, no browser opens a
socket, and chats poll as before. A deploy does not need `INBOX_URL`.

## Switching it on

⚠ **Do it with no lesson in progress.** `signaling` loads the whole of `.env.production`, so
**any** edit to that file makes compose recreate it on the next `up -d`, which drops every live
call's signaling socket (clients reconnect, ADR-0064, but not during a lesson by choice). Set it
together with any other deferred variables, once.

1. On the host, add one line to `/opt/kaleem/.env.production`, exactly this shape, with the value
   of `WS_DOMAIN` written out, `wss://`, no path and no trailing slash:

   ```
   INBOX_URL=wss://ws.example.com
   ```

   A malformed value stops the `dashboard` container from starting, as every value its start-up
   hook checks does.
2. Apply it with a deploy: the next normal one, or `bash scripts/ship.sh <the live SHA>` (the
   last line of `.deploy-history`). See `docs/runbook/deploy.md`.
3. Verify: `docker exec kaleem-dashboard-1 printenv KALEEM_INBOX_URL` prints the value and the
   dashboard is up; two accounts in one chat see a new message within about a second.

**Before the first deploy that carries this service**, confirm the host accepts the descriptor
limit: `docker run --rm --ulimit nofile=65536 alpine sh -c 'ulimit -n'` must print `65536`. A
limit Docker refuses would stop the container from being created, and that fails the deploy.

## Switching it off

- **Now, without touching the env file:** `docker stop kaleem-inbox-1`. Open sockets close and
  browsers poll. Retries fall through to signaling's router on the same host, which refuses the
  path; each tab backs off to about two tries a minute (a random wait of up to 60 s, and each
  try also asks Django for a ticket). The next deploy starts the relay again.
- **For good:** remove the `INBOX_URL` line and deploy. The same signaling caveat applies.

## Health

```bash
docker exec kaleem-inbox-1 curl -s -w ' %{http_code}\n' http://localhost:9001/health/ready/
```

- `/health/live/`: the process is up. Compose uses it, so Traefik keeps the route while Redis is
  away.
- `/health/ready/`: 200 only with a usable secret **and** a confirmed Redis subscription. While
  it is 503 the relay holds no sockets and refuses new ones.

`ship.sh` asks `/health/ready/` after the signaling check and **only warns**. Nothing about this
service rolls a deploy back.

What ready cannot prove: that the relay holds the **same** secret as the API. If they differ,
every socket is closed with 4401 and the log says `refused an inbox socket: bad signature`.

## Close codes

| Code | Meaning | The browser |
| --- | --- | --- |
| 4400 | it sent a frame, and a client sends nothing | retries |
| 4401 | ticket refused or expired. Normal every 15 minutes | retries with a new ticket |
| 4410 | a sixth tab for one person: the oldest socket is closed | that tab stops and polls |
| 1013 | relay full (4,000 sockets) or not subscribed | retries |
| 1012 | the process is restarting | retries |

Retries use a random part of 1 s doubling to 60 s.

## Logs

`docker logs kaleem-inbox-1`. No ticket, chat id or user id is logged.

| Line | Meaning |
| --- | --- |
| `refused an inbox socket: <reason>` | a bad or expired ticket, or the relay is full |
| `inbox subscription lost: <error class>` | Redis went away; every socket was closed; it retries, at most 30 s apart |
| `ignored a malformed publish` | something else published on the channel |
| `inbox publish failed: <error class>` (Django's log) | a send could not reach Redis; the message was still saved |

## Deploys and rollback

The relay runs `DEPLOY_SHA`, so every deploy recreates it: a chat reconnect and nothing else.
Rolling back to a SHA from before this service leaves it restarting, because the package is not
in that image: the deploy warns, the ticket endpoint is a 404 and browsers poll.
`docker stop kaleem-inbox-1` quiets it.

## Limits

One replica, 512 MB, 1 CPU, `nofile` 65536; 5 sockets per person and 4,000 in all. Capacity has
not been measured (`rch-capacity-measurement`).
