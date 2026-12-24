# Deploy Runbook

## How deployment works

Deploys are triggered automatically when code is merged to `master`:

1. CI runs (lint, test, build)
2. If all pass, the `deploy-staging` job builds the three images with `docker buildx` (a registry
   build cache at `ghcr.io/kaleem-lms/<image>:buildcache`, written only by this master-only job),
   pushes them to GHCR, syncs the infra config to the VPS and runs `scripts/ship.sh` there. The
   sync and the remote run use the runner's own OpenSSH (`tar | ssh`, then `ssh`) against a
   **pinned host key**; nothing is downloaded at deploy time.
3. On the VPS, `scripts/ship.sh` runs a blue-green swap
4. The `deploy-outcome` job runs after it on every master push, whatever happened, and goes red
   with "master is not on staging" unless staging has the commit (see below)

The synced files are `docker-compose.production.yml`, `scripts/ship.sh`, `scripts/deploy-lib.sh`
(sourced by `ship.sh`, so the two always travel together) and `coturn/turnserver.conf`. Traefik's
configuration is the `traefik` service's `command:` in the compose file; there is no
`traefik/traefik.yml` any more (an old copy left on the VPS is unused and harmless). `.env.production` is never synced.

## Manual deploy (if CI is down or you need to deploy a specific SHA)

```bash
ssh deploy@<staging-ip>
cd /opt/kaleem
echo "<ghcr-pat>" | docker login ghcr.io -u <username> --password-stdin
export DEPLOY_SHA=<git-sha-short>
bash scripts/ship.sh $DEPLOY_SHA
```

## One-off commands after a release

| Release | Command | What to expect |
| --- | --- | --- |
| `cur-ended-teacher-freeze` (ADR-0086) | `python manage.py freeze_ended_teaching`, in the running backend container, once the new colour serves; then run it again | The first run prints how many ended teaching links it checked and what it froze; the second reports zero frozen. It prints counts only. It also covers a link the previous colour ended during the switch. Run it again after rolling forward from any rollback past this release. |

## Rollback

The host keeps the images of the last `KEEP_DEPLOYS` (default 5) deploys, and `ship.sh` records
each successful deploy's SHA in `/opt/kaleem/.deploy-history` (newest last). A rollback is a
deploy of an older SHA, and it needs no re-pull:

```bash
ssh deploy@<staging-ip>
cd /opt/kaleem
tail -5 .deploy-history          # newest last; the last line is what is live
bash scripts/ship.sh <previous-sha>
```

A rolled-back SHA moves to the end of the history. A SHA older than the last five may have been
removed from the host; `ship.sh` then pulls it from GHCR, which keeps every SHA tag.

**Signaling in a rollback.** The shared `signaling` service does not follow `DEPLOY_SHA`. `ship.sh`
step 3b sets `SIGNALING_SHA` to the SHA the relay is already running when its fingerprint matches
the incoming image's, and to the deploy SHA otherwise, and the compose file reads
`${SIGNALING_SHA:-${DEPLOY_SHA:-latest}}`. So a rollback to an older SHA leaves a running relay
alone when that older image carries the same relay (its log line says `signaling unchanged`), and
recreates it on the older SHA when it does not. If a deploy aborts at the signaling health gate,
`restore_signaling` puts back the image that was running, through `SIGNALING_SHA`. A manual
`docker compose up -d signaling` must set `SIGNALING_SHA` (see "Pinning or rolling back signaling
by hand" in `docs/runbook/signaling.md`), or it moves the relay onto `DEPLOY_SHA`'s image or
`:latest`.

## Request size limit

The proxy refuses an API request over 90 MiB with 413, through a `buffering` middleware
named per colour (`django-blue-body`, `django-green-body`) in the compose file's labels. The
value sits above the largest request the API accepts (a teacher application, 85 MiB), so the
API's own readable refusals answer first; raise it together with the API's cap, never below
it. The payment webhook has its own router with no middleware, and the signaling, chat and
Flower routers have none. Bodies over 1 MiB are held on the proxy's disk while they arrive,
and Traefik's buffering also buffers responses. `check-request-limit.sh` tests it in CI. The
limit comes and goes with the compose file; Traefik itself is not recreated by a change to it.

## The backend image runs unprivileged

The production stage ends as user `app` (uid and gid 10001). The code, collected static
files and compiled catalogs are root-owned and read-only to it; it writes only to its home
directory and `/tmp`. Nothing on any service that runs this image mounts a volume, and beat
keeps its schedule in the database. A new feature that needs to write a file on the
container's disk has to use one of those two places. To check a running container:
`docker inspect -f '{{.Config.User}}' kaleem-signaling-1` (prints `app`).

## Image retention (what keeps the disk bounded)

`ship.sh` removes every `ghcr.io/kaleem-lms/*` image whose tag is a commit SHA unless that SHA is
one of the last `KEEP_DEPLOYS` recorded deploys, the SHA being deployed, or an image any container
(running or stopped) uses. It never touches another repository's image (traefik, postgres, redis,
coturn), an untagged image, or the `latest` and `buildcache` tags beyond dangling layers
(`docker image prune -f`, never `-a`). It runs at the **start** of every deploy as well as the end,
so a run of failed deploys cannot fill the disk. A removal that fails (an image in use, a race) is
logged and skipped, never fatal.

The log shows `Keeping: <shas>`, `Removed <n> superseded images` and, unchanged, the
`Disk now: <free> free (<n>% used)` line. Disk use is bounded by `KEEP_DEPLOYS`, not by how often
you merge. To keep more or fewer for one run: `KEEP_DEPLOYS=3 bash scripts/ship.sh <sha>`.

On a host with no `.deploy-history`, the first deploy records the image the live colour runs
before it prunes, so a rollback target survives.

## Log retention

Every container logs to the host's systemd journal (the compose file's `x-logging` anchor), and the
journal keeps at most 30 days (ADR-0068). `docker logs <name>` still works. The host must be
configured with `infra/scripts/host-log-retention.sh apply` **before** a compose change that
carries the anchor reaches it; see `docs/runbook/log-retention.md`. The first deploy after that
change recreates every shared service and the frontends, so deploy it at a quiet hour.

## Which deploys did not happen: `deploy-outcome`

`deploy-staging` skips, without a signal, when any gate is red (a grey job among green ones). The
`deploy-outcome` job runs after it on every master push (`.github/scripts/deploy-outcome.sh`):

- staging deployed: green;
- a documentation-only push (`triage` reports `code=false`): green, with a notice that no deploy
  was expected;
- otherwise (a red gate, a failed deploy, a cancelled one, a failed `triage`, or a Dependabot push
  whose gates skip): **red, "master is not on staging"**, with each gate's result in the log and in
  the step summary.

A red `deploy-outcome` is not noise: master is not what staging runs. Fix the gate, or re-run the
workflow once it is green.

## The staging host key

The deploy trusts exactly one host key, committed in `.github/deploy/staging_known_hosts` as
`kaleem-staging ssh-ed25519 <key>` (the alias, never the address) and used with
`StrictHostKeyChecking=yes`. `.github/scripts/check-staging-host-key.sh` verifies the file's shape
on every PR. A mismatch fails the deploy at its first connection, before anything is synced.

If the VPS is rebuilt (or its host key regenerated) every deploy fails there until the file is
updated:

```bash
# On the VPS: the public key, and its fingerprint.
cat /etc/ssh/ssh_host_ed25519_key.pub
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
# Locally: confirm the fingerprint against one you already trust (your own known_hosts entry
# for the host from before the rebuild is NOT it; use the provider console or the rebuild log).
# Then replace the file's one line with:  kaleem-staging <type> <base64>   and open a PR.
```

## The deploy script's service lists

`ship.sh` names its shared services (step 4) and static frontends (step 10) once, as arrays at the
top; `bash scripts/ship.sh --list-services` prints them and touches nothing. Every compose service
outside a colour profile must be in that union, or it is never started and nothing says so (coturn
once went unstarted with every health check green). Checked twice: the `security` job fails a PR
that adds a service without adding it (`.github/scripts/check-shipsh-services.sh`), and `ship.sh`
refuses to start, before pulling, if the host's compose file disagrees.

## First-time VPS setup

Rebuilding a lost host from its backups has its own steps: `backup-restore.md`, "Full rebuild".

Before the first deploy, the VPS needs:

1. Docker + Docker Compose installed
2. `/opt/kaleem/` directory with `docker-compose.production.yml`, `scripts/`, `.env.production`
3. GHCR login credentials
4. Firewall: ports 80, 443 open; 8080 (Traefik dashboard) restricted

```bash
mkdir -p /opt/kaleem/scripts
# Copy files from infra/ submodule to /opt/kaleem/
# Create .env.production from .env.production.example
# Start shared services first:
docker compose -f docker-compose.production.yml up -d traefik postgres redis redis-cache
```

### `.env.production` is hand-managed, and a missing variable rolls the deploy back

There is no `.env.production` in git. It is created by hand on this VPS and
edited by hand thereafter, so **a variable added to
`infra/.env.production.example` does not reach the server until someone copies
it across**. `ship.sh` health-gates the new colour and rolls back *all* of it
— including a perfectly healthy Django — if any one service fails to come up,
so a forgotten variable presents as "the whole deploy failed" rather than as
"one feature is off".

Before deploying a change that adds an environment variable, diff the two:

```bash
# On the VPS. Lists variable names present in the template but not in the
# live file — the ones that will take the next deploy down.
comm -23 \
  <(grep -oP '^[A-Z_]+(?==)' /opt/kaleem/.env.production.example | sort) \
  <(grep -oP '^[A-Z_]+(?==)' /opt/kaleem/.env.production | sort)
```

Variables added in Phase C3b (signaling / WebRTC) — all four are required, see
`docs/runbook/signaling.md`:

| Variable | Read by | Missing means |
| --- | --- | --- |
| `WS_DOMAIN` | `docker-compose.production.yml` | `${WS_DOMAIN:?WS_DOMAIN is required}` fails interpolation before anything starts; **deploy aborts immediately**, not a routing failure caught later by a health check |
| `DJANGO_SIGNALING_SECRET` | both `django-*` and `signaling-*` | signaling's health check 503s; **deploy rolls back** |
| `DJANGO_SIGNALING_URL` | `django-*` | `SignalingProvider` refuses to construct (`ImproperlyConfigured`) |
| `DJANGO_VIDEO_PROVIDER` | `django-*` | falls back to `FakeVideoProvider` — deploy succeeds, signaling is healthy, and **no lesson can reach it** |

### Per-environment values (`lb-prod-env-parametrization`)

One set of images runs in every environment; everything that differs is in `.env.production`
(ADR-0019 amendment). `infra/.env.production.example` shows the staging value of each host
variable with its production value in a `# production:` comment beside it.

| Variable | Read by | Missing means |
| --- | --- | --- |
| `DJANGO_SESSION_COOKIE_NAME`, `DJANGO_CSRF_COOKIE_NAME` | `django-*`; the CSRF name also feeds the `dashboard` container | production settings refuse to import, so the new colour never becomes healthy and the deploy rolls back; a missing CSRF name also fails compose resolution (`:?`). Staging: `sessionid` / `csrftoken`. Production: `kaleem_sessionid` / `kaleem_csrftoken` |
| `DJANGO_COOKIE_DOMAIN`, `CORS_ALLOWED_ORIGINS`, `CSRF_TRUSTED_ORIGINS` | `django-*` | no default in production: the process refuses to start (the deploy rolls back), instead of serving an API the dashboard cannot use |
| `DJANGO_FRONTEND_URL` | `django-*` | as above (it was already required) |
| `ACME_EMAIL` | `traefik` | `${ACME_EMAIL:?}` fails compose resolution **before any container changes**. Changing it makes Traefik register a new ACME account; certificates are kept |
| `API_DOMAIN` | `django-*` router and the `dashboard` container (`KALEEM_API_URL=https://${API_DOMAIN}/api/v1/`) | compose resolution fails |
| `UPLOADS_ORIGIN` (optional) | the `dashboard` container (`KALEEM_UPLOADS_ORIGIN`), added to the policy's `img-src` | nothing fails; photos stored in the uploads bucket do not draw once the policy is enforced. The value is the bucket's origin, `https://<bucket>.s3.<region>.amazonaws.com`, with no path, trailing slash or wildcard; a malformed one stops the `dashboard` container at start. Set it in the same edit as the four `DJANGO_UPLOADS_*` values, with no lesson in progress: an edit to `.env.production` also recreates `signaling` |

`DJANGO_CACHE_URL` is **not** an `.env.production` variable. The compose file sets it
(`redis://redis-cache:6379/0`, the `redis-cache` service of that environment's own compose
project, ADR-0067) on every service that loads production settings, so it deploys with the
service it names. Do not add it to the host's env file ahead of a deploy: running code already
reads it, and a host with no `redis-cache` yet would answer 500 on every throttled endpoint
with nothing to roll back.

**Step 6c of `ship.sh`** runs `manage.py check --deploy --tag security --fail-level WARNING`
inside the new colour, after the health checks and before migrations, against the real
environment. A finding rolls the colour back like a failed health check and the log shows
the check ids (never values). The only silenced check is `security.W021`.

**Step 6d of `ship.sh`** keeps an encrypted dump of the database on the host before migrating
(`backup-restore.md`). It logs `pre-migration dump: not configured` until the backup scripts and
public keys are installed, and takes none when no migration is waiting. **A dump that fails stops
the deploy** with the same rollback: nothing has been migrated. For a fix that cannot wait, on the
host, `SKIP_PRE_MIGRATION_DUMP=1 bash scripts/ship.sh <sha>`; the log says so in capitals.

**The dashboard's runtime config.** The container writes `/env.js` at start. After a deploy:

```bash
curl -s https://<DASHBOARD_DOMAIN>/env.js
# window.__KALEEM_CONFIG__ = {"apiUrl":"https://<API_DOMAIN>/api/v1/","csrfCookieName":"<name>"};
```

A missing or malformed value stops the container at start (it logs `kaleem-runtime-config:`
and the variable name). `ship.sh` does not health-gate the static frontends, so this `curl`
is the check; a crash-looping `dashboard` container is what a bad value looks like.

## Trusted proxies

Decision: `docs/adr/0080-rate-limiting.md`. The API counts per-address limits against the client's
own address. The gateway believes a forwarded address only from the networks listed here.

| Variable | Read by | Missing means |
| --- | --- | --- |
| `TRUSTED_PROXY_IPS` | `traefik` | nothing fails: no peer is trusted and the connecting address is the client's |

Comma-separated networks with no spaces: the edge provider's published IPv4 and IPv6 ranges. IPv4
is `a.b.c.d/8` to `/32`, IPv6 is written `<groups>::/n` with n from 16 to 128. `ship.sh` step 0b
refuses any other value before anything is pulled or stopped, and names only the position of the
entry. The ranges are never committed.

**Set, refresh, remove.** Edit `TRUSTED_PROXY_IPS` in `.env.production`, then run
`bash scripts/ship.sh <the live SHA>`. Refresh it each quarter, and when the provider announces a
change. To remove it, delete the line or leave the value empty, and run `ship.sh` the same way.

**Order.** Set it only once the live release has `NUM_PROXIES` (ADR-0080). Unset it before rolling
back to a release without it.

**What is recreated.** Editing `.env.production` makes compose recreate every service that reads
the file, `signaling` and `postgres` among them, and a changed value recreates `traefik`. Do it
with no lesson in progress.

### Live probe

Record pass or fail. Never paste an address, a key or a header into a PR, the journal or a public
log. `<API>` is the environment's `API_DOMAIN`.

**A. After the release that introduces this lands, variable unset**

1. Before the merge, on the host:
   `docker inspect -f '{{.Name}} {{.Created}}' kaleem-traefik-1 kaleem-signaling-1`. Repeat after
   the deploy: Traefik's time has changed, and `signaling`'s matches the deploy log's line.
2. `curl -s -o /dev/null -w '%{http_code}\n'` for `https://<API>/health/live/`, the dashboard's
   `/login` and the marketing home: 200 each. Signing in works, and a chat still updates.
3. On the host, in the live colour:
   `docker exec kaleem-django-$(cat /opt/kaleem/.active-color)-1 python -c "import django; django.setup(); from rest_framework.settings import api_settings; print(api_settings.NUM_PROXIES)"`
   prints `2`.

**B. After the variable is set**

1. With no lesson in progress and A passed, add `TRUSTED_PROXY_IPS` to `.env.production` from the
   provider's published IPv4 and IPv6 lists (commas, no spaces), then run `ship.sh <the live SHA>`.
   A refusal at step 0b names the bad entry's position and changes nothing.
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

### The per-address limits

`DJANGO_ADDRESS_LIMITS_ENABLED` (read by `django`; missing means off, "not configured") turns on
the limits that count by client address (ADR-0080): sign-ins and sign-ups per network. Every
other limit works without it.

- **On:** only after probe B has passed, or on a host that needs no trusted-proxy list because
  nothing stands in front of the gateway. Add `DJANGO_ADDRESS_LIMITS_ENABLED=true` to
  `.env.production` and run `ship.sh <the live SHA>`.
- **Off:** delete the line and run `ship.sh` the same way. Do this **before** unsetting
  `TRUSTED_PROXY_IPS`.

## Checking deploy status

```bash
ssh deploy@<staging-ip>
cat /opt/kaleem/.active-color
docker ps --format 'table {{.Names}}\t{{.Status}}'
curl http://localhost:8000/health/ready/
```

## Secrets (stored in GitHub repo settings)

| Secret | Purpose |
| --- | --- |
| `GHCR_PAT` | Push/pull Docker images |
| `STAGING_HOST` | VPS IP address |
| `STAGING_SSH_KEY` | SSH private key (written to a mode-600 file in `$RUNNER_TEMP` for the deploy step only) |
| `STAGING_USER` | SSH username |
