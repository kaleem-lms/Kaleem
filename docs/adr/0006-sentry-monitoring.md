---
number: "0006"
title: Sentry for error tracking, OpenTelemetry for instrumentation
status: accepted
date: 2026-04-12
---

## Context
Need error tracking and observability from Phase 0.

## Decision
Sentry (free tier or self-hosted) for error tracking in Django and React. OpenTelemetry SDK for vendor-neutral instrumentation. Prometheus + Grafana + Loki for metrics and logs. Uptime Kuma for external health checks.

## Alternatives considered
- **No monitoring**: rejected — can't debug what you can't see.
- **Full ELK stack**: overkill for solo, more ops burden.

## Consequences
- Errors visible immediately in Sentry dashboard.
- Structured JSON logs ingested by Loki.
- Grafana dashboards for metrics.
- Small ops burden for the monitoring stack itself.

## Amendment 2026-12-23: self-hosted monitoring, what runs where

Part of `lb-uptime-host-alerts` (owner decision `lb-dec-monitoring-services`: self-hosted). It
replaces the tool list above (Uptime Kuma, Prometheus, Grafana, Loki) and the one in roadmap
section 1.6. Operating it: `docs/runbook/monitoring.md`.

1. **Tools and place.**

   | Tool | Where | Unit |
   | --- | --- | --- |
   | Gatus: uptime checks, heartbeats, alert mail | monitoring host | `lb-uptime-host-alerts` |
   | GlitchTip: error tracking | monitoring host | `lb-error-tracking` |
   | Host check: disk, memory | every host, as a systemd timer | `lb-uptime-host-alerts` |

   Gatus reads YAML, so the host is rebuilt from the repository; Uptime Kuma keeps its checks in a
   database filled in by hand. GlitchTip accepts the Sentry SDK the backend already ships and stores
   source maps. It also has a CSP report endpoint, which is **not used**: the browser writes those
   reports, so they cannot go through the applications' allowlist, and `CSP_REPORT_URI` stays empty. Self-hosted Sentry asks
   for 4 CPUs and 16 GB of RAM plus 16 GB of swap, so it is out. Prometheus, Grafana, Loki and
   Promtail are dropped for v1: nothing exports metrics, logs live in the journal (ADR-0068), and the
   alarms need two numbers per host. Metric history, if needed, is a new amendment.
2. **Size of the monitoring host: 2 CPUs, 4 GB of memory and 40 GB of disk** are enough for the
   uptime checks plus the error tracker.

   | On the monitoring host | Memory limit | Disk |
   | --- | --- | --- |
   | System and Docker | about 500 MB | 6 GB |
   | Traefik | 128 MB | small |
   | Gatus | 128 MB (14 MiB measured) | under 100 MB |
   | GlitchTip, all in one process | 1024 MB (168 MiB idle, 305 MiB peak measured) | source maps, 5 GB |
   | PostgreSQL for GlitchTip | 768 MB (95 MiB idle, 577 MiB peak measured) | events, 15 GB |
   | Images (current and previous), journal | | 7 GB |
   | **Total** | **about 2.6 GB of 4** | **about 33 GB of 40** |

   There is no Valkey: GlitchTip uses its database for the cache and the queue.

   Measured 2026-12-24 (`lb-error-tracking`) with the pinned images, those limits and 2 CPUs, on a
   development machine: 31,000 events of 16 KB at 5 and 60 a second, then 10,000 at 645 a second,
   all accepted. An event takes about 6 KB of disk, so 500,000 are 3 GB plus up to 1 GB of
   write-ahead log; the 15 GB row stays as room. A release's source maps are 11 to 12 MB, and 97
   merges in 30 days make about 3.5 GB in the 90 days they are kept. At the rate limit's ceiling
   (432,000 events a day) disk grows by about 2.5 GB a day, so the disk alarm mails days before the
   host is full. Not measured: a rented server's slower disk, and 30 days of real use. The size
   does not cover performance tracing or a metrics stack.

   Staging, measured 2026-12-23: 4 CPUs, 5604 of 7757 MB of memory available, 67 GB of disk free.
   Monitoring adds a short script every 5 minutes there and no container. Production is the same.
3. **Location.** EU, in another location than what it watches. From `lb-error-tracking` on it holds
   personal data (error events), so its provider is then a hosting processor like staging's.
4. **Backup and rebuild.** Nothing from the uptime stack is backed up: configuration is in git,
   history is disposable, and `.env` belongs in the operator's password manager. A later monitoring
   service with state adds itself. GlitchTip adds one item: a `pg_dump` of its database, and
   nothing else (source maps are uploaded again by the next release, `TRACKER_SECRET_KEY` is in
   `.env`). The nightly backup of ADR-0083 runs on the application host and does not reach it, so
   the dump is taken by hand until a job is scheduled on the monitoring host (`ISSUES.md`). Without
   a dump a rebuild is `up.sh` and `tracker-setup.sh`; only history and the DSNs are lost. Rebuild:
   new host, DNS, the runbook.
5. **Retention.** Gatus keeps 500 results and 50 events per check, with no personal data. Container
   logs: 28 days through `host-log-retention.sh`. Error events: **30 days**, the bound ADR-0068 sets
   for an error tracker. Source maps may stay 90, so the live release can still be read.
6. **Versions.** Pinned by version and digest. A monthly upgrade check, and within 7 days for a
   security release: change the pin by PR, CI runs the tests against the new image, then `up.sh`.
   Rollback is the previous pin.
7. **A dead monitor** is noticed by `.github/workflows/monitor-watch.yml`, asked hourly, but GitHub
   drops many scheduled runs (measured: 2 in the first 17 hours), so within hours (GitHub mails; already a vendor of ours, and outside the hosting provider). Dead
   alert mail is noticed by the monthly forced alert.
8. **OpenTelemetry: not in v1.** One backend and two small relays do not need cross-service traces,
   and no store for them is planned. `lb-error-tracking` turns the SDKs' tracing, profiling,
   sessions, logs, metrics and client reports off: only error reports are sent, and each is built
   from an allowlist (`kaleem/platform/error_events.py`, `dashboard/src/lib/errors/tracker.ts`).
