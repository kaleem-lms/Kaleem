---
name: lb-error-tracking
phase: v1 (wave 1, ops stream)
modules: [platform, dashboard, infra/monitoring]
status: draft
created: 2026-12-24
closed: null
---

## Goal

When the backend or the dashboard fails for a real user, the operator gets a mail and can read
which line failed, in readable source, without learning anything about the user. Errors go to a
self-hosted GlitchTip on the monitoring host (ADR-0006 amendment; decision
`lb-dec-monitoring-services`). That host does not exist yet, so everything ships **not
configured**: with no DSN and no host, the backend, the dashboard and a staging deploy behave
exactly as today.

This replaces the programme entry's words about `ship.sh` step 4: the tracker runs in
`infra/monitoring`, beside Gatus, never on the application host.

## User flow

- **A user** sees no change. A report is sent in the background; a tracker that is slow, down or
  blocked changes nothing on the page, in a call or in an API response.
- **The operator** gets one mail per new kind of error, with a link to the issue: type, file, line,
  source context, release, route pattern and count. GlitchTip 7.0.3 mails once per issue, so one that
  returns after being resolved shows only in the tracker; the monthly check reads the list. The
  message text and the user are **not** there. For the backend, the full message is in the
  application host's journal at the event's time; for the dashboard it is nowhere, on purpose.
- **Setting up** follows `docs/runbook/monitoring.md`: fill three values on the monitoring host,
  `up.sh`, `tracker-setup.sh`, then give each surface its DSN.

## Data model delta

None in kaleem: no migration. GlitchTip has its own PostgreSQL on the monitoring host.

## API delta

None.

## What leaves a surface (the privacy control)

Many users are children, so both surfaces **build a new event from an allowlist** instead of
removing known-bad fields from the SDK's. A field the SDK adds in an upgrade is dropped by default.

| Kept | Never sent |
| --- | --- |
| event id, time, level, platform, SDK name, release, environment | exception **message text** (it can quote an email, a chat line, a payload) |
| exception type, module, mechanism; frames: file, function, line, column, `in_app`, our own source lines | frame variables, module list, server name |
| backend: route pattern or task name; request method; logger name; the log **template** of a `kaleem.*` logger | request URL, query string, body, headers, cookies; log parameters and formatted text; `extra` (Celery arguments); breadcrumbs |
| dashboard: route pattern; browser family and major version; React's error number | page address, breadcrumbs, user, storage |
| a grouping fingerprint: type plus our own last frame (the message no longer separates issues) | any user identifier: no id either, it is not needed to fix a bug |

- If building the event fails, the event is dropped, not sent.
- The dashboard's SDK is told not to ask the server to record the sender's address, and sends no
  referrer.
- Tracing, profiling, sessions, metrics, logs and client reports are off on both surfaces; their
  environment knobs are removed (amendment point 8).
- Second layer on the server: GlitchTip's own scrubbing on by default, and `TRUSTED_PROXIES` set so
  that no client address is stored (checked: none was).
- Retention: events 30 days (ADR-0068; inside `lb-dec-retention`), source maps and releases 90.
- `CSP_REPORT_URI` **stays empty**: the browser writes those reports, so they cannot go through the
  allowlist. Recorded in `ISSUES.md` for a later decision.

## Backend

`kaleem/platform/error_events.py` holds the allowlist and `init_error_tracking(dsn, release,
environment)`; `config/settings/base.py` calls it only when `SENTRY_DSN` is set. It replaces
`scrub_sentry_event`. `SENTRY_RELEASE` and `SENTRY_ENVIRONMENT` are optional. No requirement
changes (`sentry-sdk` 2.x is already there) and nothing under `signaling/` changes, so the
signaling fingerprint stays the same. Signaling and the inbox relay do not report (out of scope).

## Frontend

No route and no visible component.

- `src/lib/errors/report.ts`, in the entry: without a DSN it adds no listener and loads nothing.
  With one, `error` and `unhandledrejection` listeners and React's `onCaughtError` /
  `onUncaughtError` pass errors on; the first one lazily loads the tracker chunk. Console output
  stays as today.
- `src/lib/errors/tracker.ts`, lazy: `BrowserClient` from `@sentry/browser` 11.29.0 on its own
  scope, dedupe, the allowlist.
- **A user's network must not flood it.** Ignored: Axios errors, failed fetches and module loads,
  aborts, `OfflineError`, anything while offline, rejections that are not an `Error`, and errors
  with no frame from our own `/assets/` (extensions). At most 10 events per page load. The ingest
  rate limit below is the second bound.
- The tracker chunk is not precached by the service worker, and its failed load must not trigger
  the stale-chunk reload guard (Vite reports every failed lazy import to it, and a reload would
  drop a call). A tab from before a deploy may therefore lose its report; accepted.
- **Initial JS: measured on a prototype.** 538,309 bytes today, about 538,800 with the entry part;
  the budget is 580,000. The lazy chunk is 60 KB (21 KB gzip) and is fetched only after an error.

**Runtime configuration**, like `KALEEM_UPLOADS_ORIGIN`: optional `KALEEM_ERROR_DSN` (strict
`https://<key>@<host>/<id>`), `KALEEM_RELEASE`, `KALEEM_ENVIRONMENT`. The hook derives the
tracker's origin from the DSN and adds it to `connect-src` in both policies. No DSN: `env.js` and
both policy files are byte-identical to today's, whatever the other two say. Malformed: refused by
name, like every other value.

**Source maps** (`dec-sourcemaps`): `sourcemap: "hidden"` (the JS stays byte-identical: checked).
The build then moves every map out of `dist/`, and fails if a map or a `sourceMappingURL` is left.
The served image never holds one. They leave the Docker build through a separate `sourcemaps`
stage and CI uploads them by release.

## Infra and CI: the exact changes

The conductor reviews these (pre-approved). **This deploy recreates none of signaling, postgres
and Traefik.**

1. `infra/monitoring/docker-compose.tracker.yml` (new, added by `up.sh` only when configured):
   - `glitchtip/glitchtip:7.0.3@sha256:c25e1eb4cfdab78e58a9a32e6a91e2ba883151c3424ae82673b275318436150a`,
     1024 MB, one process, no Valkey, sign-up and organisation creation closed, uptime and logs off;
   - `postgres:18.6-alpine@sha256:9ba53c7d41ea093baf5c1ba635ba5434c4f979880527d49bb7d9237d3193085b`,
     768 MB, on an internal network, no published port;
   - a Traefik router on `TRACKER_DOMAIN`; ingest paths limited to 2 events a second (burst 50) per
     address and 5 a second (burst 100) in all. GlitchTip 7.0.3 stores a per-key limit without
     applying it, so Traefik is the bound;
   - mail through the `ALERT_*` values already there.
2. `docker-compose.monitoring.yml`: the `gatus` service gains `TRACKER_ENABLED: "false"` and an
   empty `TRACKER_DOMAIN`, which the tracker file overrides. `gatus/monitor.yaml` gains the check
   `monitor/tracker` on `/_health/full/`, disabled by that value (checked on the pinned image).
3. `up.sh`, `.env.example`: `TRACKER_DOMAIN`, `TRACKER_SECRET_KEY`, `TRACKER_DB_PASSWORD`, all or
   none, as for mail. None: the stack is today's.
4. `tracker-setup.sh` (new): creates the organisation, the two staging projects, the mail alert and
   the CI token; a second run changes nothing.
5. `docker-compose.production.yml`:
   - `django-*`, `celery-worker-*`, `celery-beat-*` (blue and green), under `environment:`:
     `SENTRY_RELEASE=${DEPLOY_SHA:-latest}`, `SENTRY_ENVIRONMENT=${SENTRY_ENVIRONMENT:-staging}`;
   - `dashboard`: `KALEEM_ERROR_DSN=${DASHBOARD_ERROR_DSN:-}`, `KALEEM_RELEASE=${DEPLOY_SHA:-latest}`,
     `KALEEM_ENVIRONMENT=${SENTRY_ENVIRONMENT:-staging}`.

   All of these are recreated on every deploy anyway. `ship.sh` does not change.
6. `.github/workflows/ci.yml`, `deploy-staging`: after the dashboard image, export the `sourcemaps`
   stage and upload it with `getsentry/sentry-cli:4.9.0@sha256:515b091acc4582709f6aefe649223b7fa9236e38a0999640adf543d9d22b53f0`
   (`--no-rewrite`, `SENTRY_CLI_NO_TELEMETRY=1`, `DO_NOT_TRACK=1`). It is skipped while the secrets
   `TRACKER_URL` and `TRACKER_UPLOAD_TOKEN` are unset, and a failure is a warning: a dead monitor
   never blocks a deploy. A tracker that hangs is bounded too: the export has 5 minutes and the
   upload 2 (`--init`, so the client can be stopped), each killed 10 s later, and the step has
   `timeout-minutes: 8` and `continue-on-error`. `dashboard-build` also checks that `dist/` holds no
   map.

**Later, by hand:** `SENTRY_DSN` and `DASHBOARD_ERROR_DSN` go into `.env.production`, which **does**
recreate signaling and postgres at the next deploy. Do it once, with the other setup values and no
lesson in progress.

## Does the server size stand? Yes: 2 CPUs, 4 GB, 40 GB

Measured 2026-12-24 with the pinned images, those memory limits, 2 CPUs and no Valkey, on a
development machine: 31,000 events of 16 KB, at 5 and 60 a second, then 10,000 as fast as the
server took them (645 a second). Every event was accepted.

| | Estimate | Measured |
| --- | --- | --- |
| GlitchTip memory | 1024 MB limit | 168 MiB idle, 305 MiB peak |
| PostgreSQL memory | 768 MB limit | 95 MiB idle, 577 MiB peak, of which about 130 MiB is not reclaimable cache |
| Valkey | 128 MB "if used" | not used |
| Event storage | 15 GB for 500,000 events | about 6 KB an event: 500,000 are 3 GB, plus up to 1 GB of write-ahead log |
| Source maps | 2 GB | **too low**: about 12 MB a release. 97 merges to master in the last 30 days is about 3.5 GB in 90 days; the row becomes 5 GB |
| Images | in the 7 GB row | 712 MB and 304 MB |

Totals become about 2.6 GB of 4 GB of memory and 33 GB of 40 GB of disk, with the 15 GB events row
kept as room. At the rate limit's ceiling (432,000 events a day) disk grows by about 2.5 GB a day,
so the disk alarm mails days before the host is full. Not measured: a rented server's slower disk
and 30 days of real use.

## Backup

This unit owns the tracker's database backup: `rch-backup-automation` landed first and left it out,
since its job runs on the application host. The state is one item, a `pg_dump` of GlitchTip's
database. It is **taken by hand** (before an upgrade and monthly, encrypted to the backup keys, kept
at most 28 days; `docs/runbook/monitoring.md`). Scheduling it on the monitoring host needs changes
to the backup scripts and a heartbeat of its own, so it is in `ISSUES.md`, due when that host is
built. `TRACKER_SECRET_KEY` sits in the password manager with the rest of `.env`. Source maps are
not backed up: CI uploads the next release's. Without a dump, a rebuild is `up.sh` and
`tracker-setup.sh`; only history and the DSNs are lost.

## Module boundaries

`platform` owns the backend part; no other module is called and there is no event. No ADR is
needed: the ADR-0006 amendment covers the choice, and its size table is corrected here.

## Out of scope

- Creating the host, DNS, accounts and any DSN (`hg-monitoring-host`, `hg-vps-env`).
- Reporting from signaling, the inbox relay and marketing (`ISSUES.md`).
- Tracing, performance data, session replay, CSP reports.
- The production environment's projects: the same script, when production exists.
- Turning `valid-source-maps` green in Lighthouse: hidden maps fail it by design.

## Test plan

- **Backend, real SDK output into a capturing transport:** a DRF view failing on a POST with bait
  in the body, query, headers, cookies, user and message; a chained exception; a Celery task with
  bait arguments; `logger.error` with bait parameters. No bait anywhere in the serialised event,
  while type, file, line and route pattern are still there.
- **Dashboard, real `BrowserClient` into a capturing transport:** the same, with bait in the
  message, page address, breadcrumbs and user; each ignored error sends nothing, each beside a
  control that is sent.
- Every scrub and every ignore rule is mutation-checked.
- **Not configured:** no SDK init, no listener, no chunk load, byte-identical `env.js` and policies,
  the existing Playwright suite unchanged.
- **Broken tracker:** an unreachable DSN neither fails nor delays a request or a page.
- **Stack, on the pinned images:** an event is ingested, no address is stored, sign-up is refused,
  the rate limit answers 429, an alert mail reaches the mail catcher, an uploaded map gives the
  original line, and `tracker-setup.sh` twice gives one of everything.
- **e2e: no new Playwright flow.** Nothing is visible to a user, and CI has no tracker. The D3 table
  gets a "by design" row saying so.
- **On staging, once the host exists:** one test event from each surface arrives, readable.
  Nothing is verified on Safari or iOS (no Apple device).

## Found while building (2026-12-24)

The pinned images and SDKs differ from what the sections above assumed in these places.

- **`sentry-cli` 4.9.0** reads the server from `SENTRY_URL`, not `--url`; the command is
  `sourcemap upload`; and `--url-prefix` needs its trailing slash (`~/assets/`) or no map is found.
- **Dashboard events** reach the transport only if `buildEvent` made them: the SDK sends an event
  of its own when its pipeline fails, and that one passes neither `beforeSend` nor the processors.
- **React:** only `onCaughtError` is replaced. React's default for an uncaught error already
  raises the window's `error` event, which is listened to.
- **Sign-up** is also closed at the proxy, so it is closed from the first start, before the
  operator exists.
- **The address:** the tracker stores only public addresses, so its test sends one through a test
  proxy that forwards it. With the committed settings none is stored.
- **`sentry-cli` as a container's first process ignores SIGTERM**, so a time limit on `docker run`
  alone does not hold: it needs `--init`.
- **The browser SDK adds a setting after the event is built** that asks the server to record the
  sender's address; `dataCollection: { userInfo: false }` turns it to "never".
- **A restored database still lists source maps whose files are gone**, and the tracker then does
  not store them again; the runbook's restore clears the list (tried on the pinned images).

## Open questions

None.
