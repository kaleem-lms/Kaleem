# Runbook: monitoring

Uptime checks, heartbeats and alert mail by Gatus on a separate monitoring host, and a disk and
memory check on every host (ADR-0006, amendment 2026-12-23). The files are in `infra/monitoring/`.
The deploy carries none of them: everything here is done by hand, from a checkout on the
operator's machine. `<monitor>` and `<staging>` below are the SSH names of the two hosts. No host
name, address or value belongs in this repository. The monitoring host can also run the error
tracker (GlitchTip): see "The error tracker".

Until a monitoring host exists, nothing is monitored and the deploy behaves as before.

## What is watched

| Alert subject | What it means | First thing to do |
| --- | --- | --- |
| `staging/api` | `/health/ready/` is not 200 with `status: ok` (API or database), or its certificate has under 14 days left | open the address; on the host, `docker ps` and `journalctl -t kaleem-django-<colour>-1 --since -30m` |
| `staging/background` | `/api/v1/health/background/` does not answer `alive`: the ten-minute event sweep has not finished for 25 minutes: beat, the workers, the broker or the database stopped, the sweep itself keeps failing or the queue is over 25 minutes long; or the API is down. The mail arrives about 17 to 28 minutes after the stop | if `staging/api` mailed too, start there. Otherwise `docker ps`, `journalctl -t kaleem-celery-beat-<colour>-1 --since -1h`, `journalctl -t kaleem-celery-worker-<colour>-1 --since -1h`, then the broker, `journalctl -t kaleem-redis-1 --since -1h` |
| `staging/dashboard` | `/login` is not 200, or the certificate | `docker ps`, `journalctl -t kaleem-traefik-1 --since -30m` |
| `staging/marketing` | `/` is not 200, or the certificate | as above |
| `staging/signaling` | `/health/live/` is not `healthy`, or the certificate | `journalctl -t kaleem-signaling-1 --since -30m` |
| `staging/turn` | TCP 3478 does not accept a connection (this says nothing about media relaying) | `docker ps`, `journalctl -t kaleem-coturn-1 --since -30m` |
| `monitor/tracker` | the error tracker's `/_health/full/` is not 200 with `status: ok`, or its certificate (only where a tracker is configured) | `docker compose ... logs glitchtip tracker-db` ("The error tracker") |
| `<env>/disk` | `/` or `/var/lib/docker` is 80% used, has under 15 GiB free or 90% of its inodes used (the monitoring host: 5 GiB), **or** the host stopped reporting | the status page says which; `df -h`, `df -i`, `docker system df`, `journalctl --disk-usage` |
| `<env>/memory` | under 768 MiB of memory available three times in a row (the monitoring host: 384), or quiet for about three intervals (45 minutes) | `free -h`, `docker stats --no-stream` |
| `<env>/backup` | last night's offsite backup failed, **or** none has reported for 26 hours (also until it is set up) | the status page names the step; `journalctl -u kaleem-backup --since -2d`; `backup-restore.md` |
| a red "Monitor watch" run (mail from GitHub) | the monitoring host or its monitor does not answer | the sections "Looking at the monitor" and "Rebuild" below |

A check mails after three failures in a row (about three minutes), reminds every 6 hours while it
stays down, and mails once when it recovers. A disk heartbeat mails on the first `fail`, or between
one and two intervals after the last push. A memory heartbeat takes three failures, so a quiet one
mails only after about three intervals: a host that stops reporting shows first as `<env>/disk`.

**The mail never carries the reason.** It is on the status page: `https://<monitor domain>/`,
signed in with the UI user. A quiet heartbeat says `heartbeat: no update received`: check
`systemctl status kaleem-host-check.timer` and `journalctl -u kaleem-host-check --since -1h` on
that host, and that it can reach the monitor.

Three failures a minute apart should ride out the container recreations of a deploy. If a deploy
does mail, look at the deploy first (`deploy.md`). A rollback to a release from before the
background check has no such page, so `staging/background` mails until a newer release is back.

## Build the monitoring host

Size: 2 CPUs, 4 GB of memory, 40 GB of disk, in the EU, in another location than what it watches
(the amendment has the budget). A current Ubuntu or Debian with Docker and compose.

1. Create the host. In the provider's firewall open only 22, 80 and 443 inbound. (Ports that Docker
   publishes pass a host firewall such as ufw, so do not rely on one.)
2. Point a DNS name at it. It must resolve before step 6, or no certificate can be issued.
3. Bound the logs first, as on any host (`log-retention.md`): run
   `infra/scripts/host-log-retention.sh` with `apply` on `<monitor>`.
4. Copy the files. `.env` stays on the host and is never copied from the checkout.

   ```bash
   tar -C infra/monitoring --exclude=.env -cz . |
     ssh <monitor> 'sudo mkdir -p /opt/kaleem-monitoring && sudo rm -f /opt/kaleem-monitoring/gatus/*.yaml && sudo tar -xz --no-same-owner -C /opt/kaleem-monitoring'
   ```

5. On the host, in `/opt/kaleem-monitoring`: `sudo install -m 600 .env.example .env`, then fill it
   (next section). Keep a copy in the password manager: it is the only thing on this host that is
   not in git.
6. `sudo ./up.sh`. It names anything missing and starts nothing; otherwise it starts the stack and
   waits for `/health` over HTTPS, with the certificate checked. It ends with
   `alert email: configured` or `not configured`.
7. Install the host check on the monitoring host and on staging (below) straight away. Until a host
   reports, its disk and memory heartbeats are quiet and will mail.
8. Set the repository secret `MONITOR_HEALTH_URL` to `https://<monitor domain>/health`
   (meta repository, Settings, Secrets and variables, Actions), then run the "Monitor watch"
   workflow once by hand: green, and the log shows `status 200`.

### The values

| Name | What to put |
| --- | --- |
| `MONITOR_DOMAIN` | the DNS name of this host |
| `ACME_EMAIL` | the contact address for the certificate authority |
| `MONITOR_UI_USER` | the sign-in name of the status page |
| `MONITOR_UI_PASSWORD_BCRYPT_B64` | the bcrypt hash of a long random password, base64 encoded (command below) |
| `STAGING_API_HOST`, `STAGING_DASHBOARD_HOST`, `STAGING_MARKETING_HOST`, `STAGING_WS_HOST`, `STAGING_TURN_HOST` | staging's host names, without `https://` |
| `STAGING_HEARTBEAT_TOKEN`, `MONITOR_HEARTBEAT_TOKEN` | two different outputs of `openssl rand -hex 32` |
| `ALERT_SMTP_HOST`, `ALERT_SMTP_USERNAME`, `ALERT_SMTP_PASSWORD`, `ALERT_FROM`, `ALERT_TO` | the mail account and the operator's address. All five, or none |
| `ALERT_SMTP_PORT` | leave empty for 587 (STARTTLS) |
| `TRACKER_DOMAIN`, `TRACKER_SECRET_KEY`, `TRACKER_DB_PASSWORD` | the error tracker: all three, or none ("The error tracker") |

```bash
# in bash: type the password at the silent prompt
read -rs pw; printf '%s' "$pw" |
  docker run --rm -i httpd:2.4-alpine htpasswd -niBC 10 x | cut -d: -f2 | tr -d '\n' | base64 -w0; echo
unset pw
```

Single-quote a value that holds `$` or `#`. No value may hold a single quote (`up.sh` says so).
The mail values come with the mail credentials. Until then the checks run and the status page shows
them, but **nothing is mailed**.

## Install the host check on a watched host

It touches no container. From the checkout:

```bash
tar -C infra/monitoring/host -cz . |
  ssh <staging> 'd=$(mktemp -d) && tar -xz -C "$d" && sudo bash "$d/install.sh"; rc=$?; rm -rf "$d"; exit $rc'
```

Then write its settings in a local file outside the repository, `heartbeat.env`:

```ini
MONITOR_URL=https://<monitor domain>
HEARTBEAT_TOKEN=<that environment's token>
HOST_CHECK_ENV=staging
```

Send it on stdin, so the token is on no command line, and run the check once:

```bash
ssh <staging> 'sudo install -D -m 600 /dev/stdin /etc/kaleem/heartbeat.env' < heartbeat.env
ssh <staging> 'sudo systemctl start kaleem-host-check.service && journalctl -u kaleem-host-check -n 5 --no-pager'
```

The journal shows `heartbeat: staging_disk ok sent` and the same for memory. Delete the local file.

On the monitoring host itself: `HOST_CHECK_ENV=monitor`, `MONITOR_HEARTBEAT_TOKEN`, and add
`DISK_MIN_FREE_GB=5` and `MEM_MIN_AVAILABLE_MB=384`. The other two limits that can be overridden
are `DISK_MAX_USED_PERCENT` and `INODE_MAX_USED_PERCENT`.

**Do not put these settings in `.env.production`:** editing that file recreates `signaling` and
`postgres` at the next deploy.

The files do not travel with the deploy: after they change, run the install command again (it
changes nothing when nothing changed).

## The error tracker

GlitchTip and its PostgreSQL run on the monitoring host (`docker-compose.tracker.yml`). `up.sh`
starts them only when the three `TRACKER_*` values are in `.env`; without them nothing changes
anywhere, and no application sends a report. Below, `compose` means
`sudo docker compose -f docker-compose.monitoring.yml -f docker-compose.tracker.yml` in
`/opt/kaleem-monitoring`.

**Set it up.**

1. Point a second DNS name at the monitoring host. It must resolve before `up.sh`.
2. In `.env`: `TRACKER_DOMAIN` (that name, without `https://`), and `TRACKER_SECRET_KEY` and
   `TRACKER_DB_PASSWORD`, each from `openssl rand -hex 32`. Put both in the password manager.
   The database password is set when the database is first made: editing `.env` later does not
   change it. The tracker sends mail with the `ALERT_SMTP_*` values, over STARTTLS only.
3. `sudo ./up.sh`. It ends with `error tracker: configured`. Sign-up is closed from the start.
4. `sudo ./tracker-setup.sh` (it mails `ALERT_TO`; an address as the argument overrides it). It
   makes the organisation, the projects `staging-api` and `staging-dashboard`, the mail alert and
   a token for CI, and prints both DSNs and, once, the token. A second run changes nothing.
5. Give the operator a password: `compose exec glitchtip ./manage.py changepassword <address>`.
   Sign in at `https://<tracker domain>/`.
6. Repository secrets (meta repository, Actions): `TRACKER_URL` (`https://<tracker domain>`) and
   `TRACKER_UPLOAD_TOKEN` (the token). The next deploy uploads the dashboard's source maps.
7. Give the applications their DSNs. On staging, in `.env.production`: `SENTRY_DSN` (the
   `staging-api` DSN) and `DASHBOARD_ERROR_DSN` (the `staging-dashboard` one). **Editing that file
   recreates `signaling` and `postgres` at the next deploy**: do it once, with the other setup
   values, with no lesson in progress.

**Send one test event per surface**, then check the two issues and the two mails. The backend,
on staging:

```bash
docker exec -i kaleem-django-<colour>-1 python manage.py shell <<'EOF'
import sentry_sdk
try:
    raise RuntimeError("tracker test")
except RuntimeError:
    sentry_sdk.capture_exception()
sentry_sdk.flush()
EOF
```

The dashboard: on its sign-in page, run this in the browser's console, press the theme button,
and reload. The issue shows the dashboard's own file and line, which proves the source maps.

```js
Storage.prototype.setItem = () => { throw new Error("tracker test"); };
```

An error typed wholly into the console is not sent: a report needs a line of our own code.

**Reading a report.** It holds the type, file, line, source, release and route, and never the
message. For the backend the message is in staging's journal at the event's time:
`journalctl -t kaleem-django-<colour>-1 -t kaleem-celery-worker-<colour>-1 --since "<time>" | grep <Type>`.
For the dashboard it is nowhere, on purpose. GlitchTip mails once per issue: one that comes back
after being resolved shows only in the list.

**Upgrade.** Take a dump first (below): a new version migrates the database, and going back may
need it. Change the version **and** digest in `docker-compose.tracker.yml` by PR (CI runs the
tracker tests against them), copy the files, `sudo ./up.sh`. Within 7 days for a security
release. Rolling back is the previous pin, and the dump if the database had changed.

**Backup.** By hand for now (`ISSUES.md`): the nightly job of `backup-restore.md` runs on the
application host and does not reach this database. Take a dump before each upgrade and at the
monthly check, from the operator's computer, encrypted to the public keys of `backup-restore.md`
("One-time key steps"). Keep a dump at most 28 days. `sudo` on the monitoring host must not ask for
a password here (or log in as root).

```bash
ssh <monitor> 'cd /opt/kaleem-monitoring && sudo docker compose -f docker-compose.monitoring.yml \
  -f docker-compose.tracker.yml exec -T tracker-db pg_dump -U glitchtip -Fc glitchtip' |
  age -R backup-recipients.txt >glitchtip-<date>.dump.age
```

**Restore.** With the same `.env`, after `up.sh` (not `tracker-setup.sh`). On the monitoring host:

```bash
compose stop glitchtip
compose exec -T tracker-db dropdb -U glitchtip glitchtip
compose exec -T tracker-db createdb -U glitchtip glitchtip
```

On the operator's computer:

```bash
age -d -i kaleem-backup-1.key glitchtip-<date>.dump.age |
  ssh <monitor> 'cd /opt/kaleem-monitoring && sudo docker compose -f docker-compose.monitoring.yml \
    -f docker-compose.tracker.yml exec -T tracker-db pg_restore -U glitchtip -d glitchtip --exit-on-error'
```

Then `compose start glitchtip`. The DSNs and the CI token are the old ones.

Source maps are not backed up. If the `tracker_uploads` volume was lost too, the database still
lists the files, and the tracker does not store a file it already lists: clear the list, so that the
next release uploads all of its maps.

```bash
compose exec -T glitchtip ./manage.py shell -c 'from apps.files.models import FileBlob; FileBlob.objects.all().delete()'
```

Without a dump, `up.sh` and `tracker-setup.sh` rebuild the tracker; history is lost and the DSNs
and token change.

**A lost or leaked CI token:** delete it
(`compose exec glitchtip ./manage.py shell -c 'from apps.api_tokens.models import APIToken; APIToken.objects.filter(label="ci-source-maps").delete()'`),
run `tracker-setup.sh` again and replace the repository secret.

## Add a check or a heartbeat

**A heartbeat** (a job must keep saying it is alive: backups, a scheduler). On the watched host:

```bash
/usr/local/lib/kaleem/heartbeat.sh <key> ok|fail [short reason]
```

or, without the script,
`POST <monitor>/api/v1/endpoints/<key>/external?success=true|false` with
`Authorization: Bearer <token>`. Declare it under `external-endpoints` in that environment's file in
`infra/monitoring/gatus/`, in the same change as the job that sends it:

```yaml
  - name: backup          # the key is <group>_<name>: staging_backup
    group: staging
    token: '${STAGING_HEARTBEAT_TOKEN}'
    heartbeat:
      interval: 26h       # longer than the job's own period
    alerts:
      - type: email
        failure-threshold: 1   # without it, a quiet job is reported after three intervals
```

The script never fails its caller: "not configured", "unreachable" and "refused" are printed and
exit 0; only a malformed key or state exits 2. The reason is shown on the status page: no personal
data, no secret.

**A page to poll** (the job already answers HTTP): add it under `endpoints` in the same file, with
`conditions` and `alerts: [{type: email}]`.

Then copy the files (step 4 above) and on the host
`sudo ./up.sh && sudo docker compose -f docker-compose.monitoring.yml restart gatus`.
A new watched environment is one more file in `gatus/`, its host variables in the compose file,
`.env.example` and `up.sh`, and its own token.

## Looking at the monitor

In `/opt/kaleem-monitoring`: `sudo docker compose -f docker-compose.monitoring.yml ps` and
`... logs --since 30m gatus` (or `journalctl -t kaleem-monitoring-gatus-1`). A mail that could not
be sent is logged as `Failed to send an alert` and tried again at the next failure.
An unusable mail setting is not an error to Gatus: it logs `ignoredProviders=[... email ...]` at
start and sends nothing.

## Monthly check

1. Newer releases of Gatus and Traefik? Change the version **and** digest in
   `docker-compose.monitoring.yml` by PR (CI runs the tests against the new images), copy the files,
   `sudo ./up.sh`. Within 7 days for a security release. Rolling back is the previous pin.
2. Force one alert, which proves that mail still works: on staging,
   `sudo /usr/local/lib/kaleem/heartbeat.sh staging_disk fail test`. The mail arrives; the next
   timer run (within 5 minutes) resolves it, with a second mail.
3. Run the install command again on each watched host.
4. With the error tracker: read its issue list, take a dump ("The error tracker", "Backup"), and
   look for newer GlitchTip and PostgreSQL releases ("Upgrade").

The watcher has two limits: GitHub delays and drops scheduled runs (the hourly one
ran twice in its first 17 hours, so a dead monitor is noticed within hours, not one), and it disables schedules
after 60 days without activity in the repository.

## Rebuild after a loss

The uptime stack is not backed up: configuration is in git, history is disposable, `.env` is in
the password manager. New host, DNS, then "Build the monitoring host" from step 1. The tokens stay
the same, so the watched hosts need no change. The error tracker has one thing to restore, its
database ("The error tracker", "Backup").

## Remove

- From a watched host: `sudo systemctl disable --now kaleem-host-check.timer`, then delete
  `/etc/systemd/system/kaleem-host-check.*`, `host-check.sh` and `heartbeat.sh` in
  `/usr/local/lib/kaleem/`, and `/etc/kaleem/heartbeat.env`, and run `sudo systemctl daemon-reload`.
- The monitor: `sudo docker compose -f docker-compose.monitoring.yml down` (`-v` also deletes the
  history and certificates), and remove the `MONITOR_HEALTH_URL` secret. With the error tracker,
  name both compose files (`down -v` then deletes its events and source maps), take the DSNs out
  of `.env.production` and remove the `TRACKER_URL` and `TRACKER_UPLOAD_TOKEN` secrets.

Neither touches a container of the application.

## Acceptance (once, when the host exists)

1. Build it by this runbook alone. A gap in the runbook is a defect.
2. `up.sh` succeeds; the six staging checks stay green for an hour, across one deploy. If the edge
   provider refuses the checks, allow the monitor's address there.
3. On staging, `docker inspect -f '{{.Name}} {{.State.StartedAt}}'` for `signaling`, `postgres` and
   `traefik` before and after the install: identical. Both heartbeats arrive.
4. A forced alert (monthly check, step 2): the mail reaches a real inbox and resolves.
5. A forced down, seen from the other machine: set `STAGING_MARKETING_HOST` to a name that does not
   resolve, `up.sh`; a mail within 5 minutes; restore. Staging itself stays up.
6. With `MONITOR_HEALTH_URL` set, run "Monitor watch": green. Stop Gatus
   (`docker compose -f docker-compose.monitoring.yml stop gatus`), run it again: red, and GitHub
   mails. Start it.
7. With the error tracker: a sign-up on its address is refused, one test event per surface arrives
   readable with its mail, the stored events show no client address, and the disk figure after a
   week fits the size in the amendment.
