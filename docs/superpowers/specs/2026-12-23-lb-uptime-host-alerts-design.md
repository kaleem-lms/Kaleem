---
name: lb-uptime-host-alerts
phase: v1 (wave 1, ops stream)
modules: [infra/monitoring]
status: draft
created: 2026-12-23
closed: null
---

## Goal

Tell the operator by email when kaleem is down, when a host runs low on disk or memory, and when a
scheduled job goes quiet, from a machine that is not the one being watched. Give later units one
way to raise an alert. Decision: `lb-dec-monitoring-services` (self-hosted). This unit owns the
ADR-0006 amendment.

Everything ships **not configured**. There is no monitoring host yet and no value is set; until
there is, a staging deploy does exactly what it does today.

**Today.** `infra/monitoring/` is a Prometheus, Grafana, Loki, Promtail and Uptime Kuma skeleton
that nothing starts. Prometheus scrapes a target that does not exist, every image is `:latest`, and
Promtail reads files ADR-0068 removed. Nothing watches the staging disk (`ISSUES.md`, 2026-09-12).

## User flow

The user is the operator.

1. A host is created and pointed at by DNS. The operator follows `docs/runbook/monitoring.md`: log
   retention, copy `infra/monitoring/`, fill `.env`, run `up.sh`.
2. They install the host check on staging with one piped command.
3. A check fails three times in a row: one email, a reminder every 6 hours, one more when it
   recovers.
4. A host's disk or memory crosses its limit, or a heartbeat goes quiet: the same.
5. The monitoring host itself dies: an hourly GitHub Actions run goes red, and GitHub emails.

Error cases. A required value is missing: `up.sh` names it and starts nothing. The mail values are
absent: it starts and says `alert email: not configured`. They are partly set: it refuses and names
the missing ones. The monitor is unreachable: a job that sends a heartbeat still succeeds.

## Design

### The tool: Gatus

Gatus replaces the skeleton's Uptime Kuma. Kuma keeps its checks and mail settings in a database
filled in by hand; Gatus reads YAML files, so the host can be rebuilt from the repository. One
container does the checks, the heartbeats, the mail and the status page. Tried on 2026-12-23 with
the real image (v5.38.0) and a local mail catcher:

| Behaviour the design depends on | Measured |
| --- | --- |
| Memory, 2 checks | 14 MiB |
| Mail unset | starts; one log line says the email provider is ignored |
| Heartbeat token unset | exits at start |
| Sign-in for the status page unset | exits at start |
| Push with a wrong token | 401 |
| Heartbeat quiet, then back | "triggered" mail, then "resolved" mail |
| Text sent with a failed push | **not in the mail** |
| Readable without signing in | `/health`, the empty dashboard page, `/api/v1/config`, and each check's uptime, response-time figures (with history and chart) and badges |
| Refused without signing in (401) | the list of checks, and each check's results and reasons |

Because the mail does not carry the pushed text, disk and memory are separate heartbeats, so the
subject line alone says which. The check names are public (they are in this repository), so anyone
who reaches the monitor can read those figures and whether a check is up. In the responses tried
they held no host name, address or personal data. Results, reasons and the list of checks need the
sign-in.

### Monitoring host: `infra/monitoring/`

- `docker-compose.monitoring.yml` (same path, new content): `traefik` (TLS; the only published
  ports are 80 and 443) and `gatus`. Pinned by version and digest, memory-limited, logging to the
  journal like production. The project lives in `/opt/kaleem-monitoring`.
- `gatus/base.yaml`: storage, sign-in, mail, alert defaults. `gatus/staging.yaml`: staging's checks.
  `gatus/monitor.yaml`: this host's own disk and memory. Gatus merges the directory, so production
  is one more file (`lb-prod-ops-apply`).
- `up.sh`: checks `.env`, starts the stack, waits for `/health` over HTTPS. Prints names, never
  values. It also refuses a value holding a single quote, which would break the YAML.
- `.env.example`: names only.

Staging checks, every 60 s through the public names, alert after 3 failures:

| Check | Passes when |
| --- | --- |
| `staging_api` | `/health/ready/` is 200 and `status` is `ok` (reaches the database) |
| `staging_dashboard` | `/login` is 200 |
| `staging_marketing` | `/` is 200 |
| `staging_signaling` | `/health/live/` is 200 and `status` is `healthy` |
| `staging_turn` | TCP 3478 accepts a connection |

The four HTTPS checks also fail when the certificate they are served has under 14 days left. Behind
the edge provider that is the edge's certificate, not the origin's. Three failures at 60 s should
ride out the container recreations of a deploy; the acceptance steps check it.

### Watched host: `infra/monitoring/host/`

- `host-check.sh`, run every 5 minutes by a systemd timer, sends two heartbeats: `<env>_disk` and
  `<env>_memory`.
  - Disk fails when `/` or `/var/lib/docker` is 80% used, has under 15 GiB free (the programme's
    pause line; `ship.sh` refuses at 5), or has 90% of its inodes used.
  - Memory fails when `MemAvailable` is under 768 MiB; it alerts after 3 failures in a row, so a
    memory heartbeat that goes quiet mails only after about three intervals. The disk heartbeat,
    sent by the same timer, reports a quiet host first.
  - The limits can be overridden per host. The monitoring host uses 5 GiB free and 384 MiB.
- `heartbeat.sh`: the interface below. It sends its token only over HTTPS (or to the machine
  itself).
- `install.sh`: puts both in `/usr/local/lib/kaleem/`, installs and starts the timer. Run by hand
  from the conductor's machine, as `host-log-retention.sh` is. The deploy does not carry these files.
- Settings are in `/etc/kaleem/heartbeat.env` (root, 600), **not** `.env.production`: editing that
  file recreates `signaling` and `postgres`.

It pushes out. No metrics port is opened on the watched host.

### The interface for later units

**A heartbeat (something must keep saying it is alive):**

```
/usr/local/lib/kaleem/heartbeat.sh <key> ok|fail [short reason]
```

or, without the script, `POST ${MONITOR_URL}/api/v1/endpoints/<key>/external?success=true|false`
with `Authorization: Bearer ${HEARTBEAT_TOKEN}`. To add one, add a block to the environment's YAML
with its `heartbeat.interval` and `failure-threshold: 1` (the mail default of 3 would report a quiet job
only after three intervals). It alerts on `fail`, and between one and two intervals after the last
push. "Not configured", "unreachable" and "refused" are printed and exit 0, so they never fail the
backup that called it; only a malformed key or state exits non-zero. One token per watched host, so
a new heartbeat needs no new value. The reason must carry no personal data and no secret.

**A page to poll (the job already has an endpoint):** add a check to the same YAML.

`rch-backup-automation` uses the first (`staging_backup`, 26 h). `ntf-beat-liveness` can use the
second on its `/api/v1/` endpoint, which keeps the token out of the app. Each adds its block in its
own PR; this unit adds none, because a heartbeat nobody sends is a standing false alarm.

### Who watches the monitor

`.github/workflows/monitor-watch.yml` runs hourly, asks the monitor for `/health` three times a
minute apart, and goes red if none answers, so GitHub emails, as `dependency-watch.yml` relies on
already. The address is the repository secret `MONITOR_HEALTH_URL`; unset, the run is green and says
"not configured". The log prints a status code only. GitHub is already in use, so this is no new
vendor, and it also covers a hosting provider outage that takes both machines.

Limits: GitHub can delay or drop a scheduled run, and disables schedules after 60 days without
activity in the repository. `/health` does not prove mail works; the runbook's monthly forced alert
does.

## Variables

| Variable | Where | If missing |
| --- | --- | --- |
| `MONITOR_DOMAIN`, `ACME_EMAIL` | monitor `.env` | `up.sh` refuses |
| `MONITOR_UI_USER`, `MONITOR_UI_PASSWORD_BCRYPT_B64` | monitor `.env` | `up.sh` refuses |
| `STAGING_API_HOST`, `STAGING_DASHBOARD_HOST`, `STAGING_MARKETING_HOST`, `STAGING_WS_HOST`, `STAGING_TURN_HOST` | monitor `.env` | `up.sh` refuses |
| `STAGING_HEARTBEAT_TOKEN`, `MONITOR_HEARTBEAT_TOKEN` | monitor `.env` | `up.sh` refuses |
| `ALERT_SMTP_HOST`, `ALERT_SMTP_USERNAME`, `ALERT_SMTP_PASSWORD`, `ALERT_FROM`, `ALERT_TO` | monitor `.env` | all unset: "not configured"; some unset: refuses |
| `ALERT_SMTP_PORT` | monitor `.env` | 587 |
| `MONITOR_URL`, `HEARTBEAT_TOKEN`, `HOST_CHECK_ENV` | each watched host, `/etc/kaleem/heartbeat.env` | "not configured", exit 0 |
| `MONITOR_HEALTH_URL` | GitHub repository secret | workflow green, "not configured" |

`.env.production` gains nothing.

## Deploy impact (hg-shipsh-review)

- `docker-compose.production.yml`: **no change.** `ship.sh`: **no change.** The deploy's sync list
  in `ci.yml`: **no change.**
- `ci.yml`: one new step in the `security` job (tests below). New file: `monitor-watch.yml`.
- This change recreates **none** of `signaling`, `postgres` or `traefik` on staging. The meta merge
  is an ordinary deploy, which recreates what a new SHA always does.
- By hand on staging, later: `install.sh`. It touches no container.

## The ADR-0006 amendment

Added to ADR-0006 as a dated section, in ADR-0019's form. It decides:

1. **Tools and place.**

   | Tool | Where | Unit |
   | --- | --- | --- |
   | Gatus: uptime, heartbeats, alert mail | monitoring host | this one |
   | GlitchTip: error tracking | monitoring host | `lb-error-tracking` |
   | Host check: disk, memory | every host, as a timer | this one |

   GlitchTip accepts the Sentry SDK the backend already ships, stores source maps, and has the CSP
   report endpoint `CSP_REPORT_URI` waits for. Self-hosted Sentry asks for 4 CPUs and 16 GB of RAM
   plus 16 GB of swap, so it is out. Prometheus, Grafana, Loki and Promtail are dropped for v1:
   nothing exports metrics, logs live in the journal (ADR-0068), and the alarms need two numbers per
   host. If metric history is needed, that is a new amendment. It also replaces the tool list in
   roadmap section 1.6.
2. **Size of the monitoring host. 2 CPUs, 4 GB of memory and 40 GB of disk are enough for the uptime
   checks plus the error tracker; the numbers stand.**

   | On the monitoring host | Memory limit | Disk |
   | --- | --- | --- |
   | System and Docker | about 500 MB | 6 GB |
   | Traefik | 128 MB | small |
   | Gatus | 128 MB (14 MiB measured) | under 100 MB |
   | GlitchTip, all in one process | 1024 MB (its docs recommend at least 512 MB) | source maps, 2 GB |
   | PostgreSQL for GlitchTip | 768 MB | events, 15 GB |
   | Valkey, if used | 128 MB | none |
   | Images (current and previous), journal | | 7 GB |
   | **Total** | **about 2.7 GB of 4** | **about 30 GB of 40** |

   Only the Gatus figure is measured. The rest are estimates and limits to set; `lb-error-tracking`
   measures its own rows. Disk is the tighter one: GlitchTip's guide is 30 GB per million events a
   month, so 15 GB holds roughly 500,000. An error storm trips this host's own disk alarm. The size
   does not cover performance tracing or a metrics stack.

   Staging, measured 2026-12-23: 4 CPUs, 5604 of 7757 MB of memory available, 67 GB of disk free.
   Monitoring adds a short script every 5 minutes and no container. Production is the same.
3. **Location.** EU, in another location than what it watches. From `lb-error-tracking` on it holds
   personal data (error events), so its provider is a hosting processor like staging's.
4. **Backup and rebuild.** Nothing from this unit is backed up: configuration is in git, history is
   disposable, and `.env` belongs in the operator's password manager. So `rch-backup-automation`
   copies nothing from here yet. A later monitoring service with state adds itself; `lb-error-tracking`
   adds GlitchTip's database (projects and keys; events may be lost). Rebuild: new host, DNS, the
   runbook.
5. **Retention.** Gatus keeps 500 results and 50 events per check, with no personal data. Container
   logs: 28 days through `host-log-retention.sh`. Error events: **30 days**, the bound ADR-0068 sets
   for an error tracker. Source maps may stay 90, so the live release can still be read.
6. **Versions.** Pinned by version and digest. A monthly upgrade check, and within 7 days for a
   security release: change the pin by PR, CI runs the tests against the new image, then `up.sh`.
   Rollback is the previous pin. The conductor puts the monthly check to the owner.
7. **A dead monitor** is noticed by `monitor-watch.yml`, normally within about an hour; dead mail by
   the monthly forced alert.
8. **OpenTelemetry: not in v1.** One backend and two small relays do not need cross-service traces,
   and no store for them is planned. `lb-error-tracking` sets the SDK's trace and profile rates to 0.

## Data model delta, API delta, Frontend

None. No migration, no endpoint, no screen.

**Personal data (ADR-0023):** none about users. The checks hold host names, status codes and
timings; heartbeats hold percentages. `ALERT_TO` is the operator's address, in a file on the host
only.

## Module boundaries

`infra/monitoring/` only; no Django module. ntf-core's email channel is deliberately not used: it
runs on the machine being watched.

## Out of scope

- Creating the host, its DNS record and any value (`hg-monitoring-host`, `hg-vps-env`).
- Error tracking (`lb-error-tracking`), beat liveness (`ntf-beat-liveness`), backups
  (`rch-backup-automation`), production's checks (`lb-prod-ops-apply`).
- The chat relay's health: no public path, and chats poll without it.
- Whether TURN relays media; the check only proves the port answers.
- A public status page, SMS or phone alerts, metric history.

## Test plan

`infra/monitoring/test-monitoring.sh` runs the committed configuration in the real pinned Gatus with
a mail catcher, and the scripts against stubs. `.github/scripts/test-monitor-watch.sh` covers the
workflow's script. Both run in `ci.yml`. Cases are in the plan.

Playwright: none. There is no user-facing behaviour, so the D3 row says "by design".

**Proved only once a host exists (conductor, runbook):** a forced alert reaches a real inbox; a
forced down is seen from the other machine; the monitor stopped turns `monitor-watch` red; staging's
edge lets the checks through.

## Open questions

None. The owner chose self-hosting and has been asked to arrange the host. This unit adds no vendor
or paid service beyond that server.
