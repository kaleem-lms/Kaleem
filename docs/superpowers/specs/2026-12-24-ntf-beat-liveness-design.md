---
name: ntf-beat-liveness
phase: v1 (wave 2, ntf stream)
modules: [platform, infra/monitoring]
status: draft
created: 2026-12-24
closed: null
---

## Goal

Tell the operator by email when Celery beat or the Celery workers stop. Today `/health/ready/`
checks the database only, so account mail, notices, session generation and the billing reconcile
can all stop while every check is green.

Ships **not configured**: no monitoring host exists, so nothing polls the new endpoint yet, and a
staging deploy behaves as today.

## User flow

The user is the operator.

1. Beat or every worker stops. No scheduled job finishes any more.
2. 25 minutes after the last one finished, `GET /api/v1/health/background/` answers `stale`.
3. Gatus sees three failures a minute apart and mails `staging/background`. From the stop to the
   mail: about 17 to 28 minutes.
4. The runbook row says what to look at. When a job finishes again, a "resolved" mail follows.

Error cases:

- API or database down: this check fails as well as `staging/api`. The runbook says to start with
  `staging/api`.
- A deploy: no alarm (see "Blue-green").

## Design

**One stamp, written at the end of a job that beat scheduled and a worker ran.** That single fact
needs beat, the broker, a worker and the database, so one alarm covers all of them. It does not say
which one stopped; the runbook does.

**Where it is written.** At the end of the existing `platform.tasks.sweep_pending_events`
(`crontab(minute="*/10")`), after the sweep. No entry in `CELERY_BEAT_SCHEDULE` runs more often. No
new task name and no new beat slot, so the blue-green rule (a task name ships one release before its
entry) does not apply and the unit lands in one release. A sweep that keeps failing also leaves no
stamp, which is wanted: scheduled work is then not getting done.

**Threshold: 25 minutes**, twice the 10-minute period plus 5. One lost run is tolerated, two are not.
A test derives the period from `CELERY_BEAT_SCHEDULE`, so changing the sweep's schedule, or adding a
more frequent job, fails CI until the threshold is looked at again.

**Polled, not pushed.** A heartbeat sent from the worker would need the monitor's address and token
in `.env.production`, and editing that file recreates `signaling` and `postgres`. Polling needs no
new value anywhere.

**Stored in Postgres.** Alternatives rejected:

| Alternative | Why not |
| --- | --- |
| The Django cache | It has no persistence, and a deploy that pulls a newer `redis:8-alpine` recreates it. The lost stamp would alarm during a normal deploy. |
| `django_celery_beat`'s `last_run_at` | It says beat dispatched, not that a worker ran anything. |

**Blue-green.** Both colours share the database and so the row; both beats and workers may stamp it,
and the later stamp wins. `ship.sh` starts the new colour's beat and worker (step 5) before it stops
the old ones (step 8), so there is no gap, and a run lost in the changeover is within the threshold.
If the new colour's beat or worker is broken, the old colour's stamps end at step 8 and the alarm
follows. While both run, a healthy colour hides a broken one: jobs are still being done.

**Not readiness.** `/health/live/` and `/health/ready/` do not change. A stopped beat must not fail a
deploy or take the site out of rotation.

## Data model delta

One table in `platform`, migration `0004`, additive:

```
Heartbeat
  name        CharField(50), unique    "background"
  beaten_at   DateTimeField
```

One row, updated in place, so no retention job. **No personal data**: it is listed in `NOT_PERSONAL`
with that reason.

Expand/contract: the new colour runs for a short while before `migrate` (step 7). A sweep that a new
worker picks up in that window does its work, then fails on the missing table and is logged once.
The endpoint answers 500 in the same window and `stale` until the first stamp, at most about 10
minutes. This happens on the first deploy only, and nothing polls it then.

## API delta

`GET /api/v1/health/background/`, public:

| State | Answer |
| --- | --- |
| last stamp at most 25 minutes old | 200 `{"status": "alive"}` |
| older, or no stamp yet | 503 `{"status": "stale"}` |

- Nothing else is in the body: no time, colour, version or job name.
- `Cache-Control: no-store`, so no proxy can keep answering `alive`. JSON only, GET and HEAD only.
- No authentication, and no session is read. No throttle: a refusal would read as an outage, and the
  request costs one read of a one-row table, no more than `/health/ready/`.
- One line in `PUBLIC` in `tests/test_api_access_surface.py`: "The monitor polls it signed out; it
  says alive or stale and nothing else."
- Under `/api/v1/`, so the closed allowlist of ADR-0029 does not change.
- While stale, Django logs one error line per poll (its rule for any 5xx).

## Monitoring

`infra/monitoring/gatus/staging.yaml` gains one polled check, `background`: every 60 s, status 200
and `[BODY].status == alive`, mail by the default rule (three failures). No certificate condition:
`staging/api` already watches that host's. No new variable, token or image.

**Compose, `ship.sh`, `.env.production`, `ci.yml`: no change.** The deploy does not carry
`infra/monitoring/`. This unit gives a deploy no reason to recreate `signaling` (its fingerprint
covers the relay package and the installed dependencies, neither touched), `postgres` or Traefik
(definitions unchanged).

## Frontend

None.

## Module boundaries

`platform` owns all of it. No other module is called, no event is added and no import contract
changes.

## Out of scope

- Which half stopped, a check per colour, queue depth, or whether one named nightly job ran.
- Container health checks or automatic restarts for beat and workers.
- The production check: `lb-prod-ops-apply` adds production's file.

## Test plan

- The sweep task stamps; a second run moves the same row; a failing sweep does not stamp.
- Alive at exactly 25 minutes, stale one second later, stale with no row.
- The endpoint: both answers with the exact body, `no-store`, signed out, one query.
- `/health/ready/` stays 200 while the stamp is stale.
- The threshold against the real schedule.
- The Gatus configuration in the real image: a healthy site passes six checks, a stale answer mails
  `staging/background` and nothing else, a down site sends six mails.
- **e2e: none** (programme entry): no user-facing behaviour, and the CI stack runs no beat. Not
  covered by CI: a real beat reaching a real worker. That is the staging check in the plan.

## Open questions

None. No owner decision is open. The spec touches no children's data, money, legal text or product
behaviour, so the conductor approves it (`dec-spec-approval`).
