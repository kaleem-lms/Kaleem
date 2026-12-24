---
name: rch-backup-automation
phase: v1 (wave 2, ops stream)
modules: [infra/backup, infra/scripts/ship.sh]
status: draft
created: 2026-12-24
closed: null
---

## Goal

Every night, put an encrypted copy of the database and of `.env.production` in a store at another
provider in the EU, delete copies on time, and say so when either fails. Before every migration,
keep an encrypted dump on the host. Prove on every PR that a dump can be restored.

Decisions this builds on: `dec-backup-policy` (encrypted, EU, offsite, 30-day rolling, RPO 24 h,
RTO 4 h) and `lb-dec-retention`. This unit owns the ADR "backup strategy".

Everything ships **not configured**. No storage and no key exist yet (`hg-offsite-storage`). Until
the operator installs the host files, a staging deploy does what it does today plus one log line.

**Today.** `docs/runbook/backup-restore.md` describes a cron job that is in no repository, and the
legal drafts list the 30-day rolling backup as owed by this unit.

## User flow

The user is the operator.

1. Once, on their own computer: make two key pairs, keep the private halves, put the two public
   halves in one file.
2. Install the host files with one piped command and send the public file. From then on a deploy
   that has migrations takes an encrypted dump first.
3. When the storage exists and its processor agreement is signed (`hg-vendor-dpa`), write
   `/etc/kaleem/backup.env`. From then on the nightly copy runs.
4. To restore: decrypt on their own computer and pipe the result to the server. The private key
   never goes there.

Error cases. No settings: the job says `not configured` and succeeds. Some settings: it names the
missing ones and fails. Dump, encryption, upload or deletion fails: the run fails, its journal says
which, and the heartbeat turns red. Pre-migration dump fails: the deploy stops (below).

## Design

### Tools

| Need | Tool | Why |
| --- | --- | --- |
| Dump | the `pg_dump` inside the running `postgres` container | always the server's own version; no password on a command line |
| Encrypt | `age`, to public keys | the server can write a backup and cannot open one |
| Store | `rclone`, S3-compatible or SFTP | one tool, either kind of provider, set by variables |

Restic, Borg and rclone's own encryption need the opening secret on the server, so they are out.
`age` and `rclone` are ordinary Ubuntu packages, installed by hand.

Tried on 2026-12-24 with Ubuntu 24.04's packages (age 1.1.1, rclone 1.60.1), `postgres:18-alpine`,
and the backend's `main` migrated and seeded:

| Behaviour the design depends on | Measured |
| --- | --- |
| 15 MB database, 91 tables | dump 0.2 s, 371 KB; restore into an empty server 0.3 s |
| Restored rows and sequences | same content; `pg_restore` changes the physical row order, so a comparison must sort |
| Two public keys | either private key opens the file |
| Truncated encrypted file; truncated dump; empty key file | each exits 1 |
| Upload, list, download, open, delete over S3 (a local test server) | all work; a wrong secret exits 1 |
| SFTP | **not tried**; the plan's tests cover it |

### Files: `infra/backup/`

Installed by hand on the host, like the host check. The deploy does not carry them.

| File | Installed as | What it does |
| --- | --- | --- |
| `host/backup.sh` | `/usr/local/lib/kaleem/backup.sh` | `nightly`, `pre-migration <sha>`, `check` (also exits 1 when nothing is configured) |
| `host/restore-db.sh` | `/usr/local/lib/kaleem/restore-db.sh` | restores a dump from stdin into an **empty** database |
| `host/kaleem-backup.service`, `.timer` | `/etc/systemd/system/` | nightly at 06:00 UTC, after the purge jobs (02:43 to 05:37); runs late if the host was off |
| `host/install.sh` | not installed | puts the above in place, idempotent; names a missing `age` or `rclone` |
| `backup.env.example` | not installed | variable names only |

**`nightly`** (root):

1. Delete local pre-migration dumps past their limit. This happens even when nothing else is
   configured.
2. Dump, encrypt, write to a root-only temporary folder. The unencrypted dump is only ever in a
   pipe, never on disk. A failure anywhere in the pipe fails the step, and nothing partial is sent.
3. Encrypt `.env.production` the same way.
4. Upload both under `<env>/db/` and `<env>/env/`, with a UTC time stamp in the name.
5. Delete old copies, then list what is left and check its age.
6. Send `heartbeat.sh <env>_backup ok`, or `fail` with the name of the step. `ok` means both copies
   are in the store and nothing there is too old.

**`restore-db.sh`** refuses a database that already has tables. It restores in one transaction and
stops at the first error, so the result is all or nothing. The CI test and the runbook use this same
script.

### Retention: the number is 28 days

The privacy draft says a removed file can stay in backups "for up to 30 days", the DPIA draft says
the same of an erased account, and the schedule says "30-day rolling". So **30 days is the most a
copy may live, and the setting has to be lower**: a nightly deletion runs up to a day late, and one
run can be missed.

- Copies made on day D are deleted by the run on day D+28. 28 nightly copies exist at a time.
- A missed night makes that 29. Any copy of 29 days or more left after the deletion fails the run,
  so the alarm comes before the promise is broken.
- `BACKUP_KEEP_DAYS` accepts 1 to 28 and refuses more.
- A deletion that would leave no copy at all deletes nothing and fails the run. That covers a month
  of failed dumps.
- A run also deletes nothing, and fails, when the newest copy before its own is 29 days old or more.
  A clock far ahead looks like that: its own copy carries the wrong date and passes for a newer one.
  A real gap of that length is cleared by the next night's run.
- Deletion is by the date in the file name, and only names in our own format are touched. It trusts
  the host's clock: the guard above gives one red night's warning of a clock 28 days or more ahead.
  The runbook has the operator check the clock before the next run.
- A copy dated in the future fails the run and `check`, because it would outlive the limit.
- **Second limit:** the store's own expiry rule at 28 days, where it has one. It still works if the
  server is gone. Object versioning stays off, or old versions expire after 1 day.
- **`BACKUP_DELETE_OLD=no`** is for a store whose own rule deletes (then set to 27 days). The
  server's key then needs no permission to delete. The age check still runs.

Pre-migration dumps hold the same data and follow the same limit: the newest five, none older than
28 days.

**A restore brings back people who have since been erased.** The runbook makes re-erasing them a
step before the site reopens. If the damaged database can still be read, it lists them
(`erased_at` after the dump) and the registry's `erase_user` runs for each. If the server is lost,
deletions made since the last copy, at most about a day, are lost like all other data from that day
and have to be asked for again.

### The dump before a migration

`ship.sh` gains step 6d, after `check --deploy` (6c) and before `migrate` (7):

- `backup.sh` or the public keys are not on the host: print `pre-migration dump: not configured`,
  carry on. **This is staging until the operator installs it.**
- No unapplied migration (`migrate --check` exits 0): no dump. Several deploys can land in an hour,
  and dumps with no migration behind them would push the useful one out of the five.
- Anything else: dump, encrypt, write to `/var/backups/kaleem/pre-migration/` (deploy user only),
  keep five. This is outside `/var/lib/docker`, so nothing Docker cleans up can take it.

**If that dump fails, the deploy stops**, with the rollback step 6c already uses: the new colour is
removed, signaling restored, the old colour stays live, nothing has been migrated.

- The migration is the one step of a deploy that running the previous SHA does not undo. Waiting
  costs minutes; a bad migration without a dump can cost a day of data.
- A warning would be missed: nobody reads the log of a green deploy.
- What makes a dump fail (full disk, unhealthy database) is also a reason not to migrate.
- For an urgent fix, an operator on the host can run
  `SKIP_PRE_MIGRATION_DUMP=1 bash scripts/ship.sh <sha>`. The log says so in capitals. CI never sets
  it.

The dump does not include anything written between it and the end of the migration (seconds).

## Variables

None goes in `.env.production`: editing that file recreates `signaling` and `postgres`.

`/etc/kaleem/backup.env` (root, 600), parsed and never sourced. A `NAME=` line with no value counts
as missing. rclone's own messages are shown with every setting's value replaced by its name, and its
retries are bounded, so that an unreachable store fails the run in seconds:

| Variable | Value | If missing |
| --- | --- | --- |
| `BACKUP_ENV` | `staging` or `production`; names the folder and the heartbeat | with the next two also unset: "not configured", exit 0. Only some set: fails and names the rest |
| `BACKUP_REMOTE_PATH` | bucket and optional folder, or the SFTP folder | as above |
| `RCLONE_CONFIG_OFFSITE_TYPE` | `s3` or `sftp` | as above; any other value is refused |
| `BACKUP_KEEP_DAYS` | 1 to 28 | 28 |
| `BACKUP_DELETE_OLD` | `yes` or `no` | `yes` |
| For `s3`: `RCLONE_CONFIG_OFFSITE_PROVIDER`, `_ENDPOINT`, `_REGION`, `_ACCESS_KEY_ID`, `_SECRET_ACCESS_KEY` | from the provider (`Other` if rclone does not know it) | the two keys are required; the rest depend on the provider |
| For `s3`: `RCLONE_CONFIG_OFFSITE_NO_CHECK_BUCKET` | `true`, so the key needs no right to create buckets | set by the script |
| For `sftp`: `RCLONE_CONFIG_OFFSITE_HOST`, `_USER`, `_KEY_FILE`, `_KNOWN_HOSTS_FILE` | the account, a private key file, the server's pinned key | required. Without the pinned key rclone accepts any server, so the script refuses |
| For `sftp`: `RCLONE_CONFIG_OFFSITE_PORT` | number | 22 |

`/etc/kaleem/backup-recipients.txt` (644): the public keys, one per line. Not a secret. The script
warns when it holds only one, because losing that private key loses every backup.

The heartbeat uses `/etc/kaleem/heartbeat.env`, which already exists for the host check.

## Deploy impact (hg-shipsh-review)

| File | Change |
| --- | --- |
| `docker-compose.production.yml` | none |
| `scripts/ship.sh` | step 6d: one call to `pre_migration_dump`, and the rollback block step 6c uses. No other line |
| `scripts/deploy-lib.sh` | one new function, `pre_migration_dump` |
| The deploy's sync list in `ci.yml` | none; both files are already in it |
| `ci.yml` | one step in `security`, one step in the first `e2e` shard |

**This change makes the deploy recreate none of `signaling`, `postgres` or Traefik.** Their
definitions, `.env.production` and the backend image's relay code are untouched. The merge is an
ordinary deploy. The hand installation touches no container.

`infra/monitoring/gatus/staging.yaml` gains one heartbeat block, `backup`: interval 26 h,
`failure-threshold: 1`. If a monitoring host is built before the backups are configured, that alert
is red, which is true. `ntf-beat-liveness` adds a block in the same file; both only append.

## Data model delta, API delta, Frontend

None. No migration, endpoint or screen.

**Personal data (ADR-0023).** What: a full copy of the database, children's records included, and
the server's secrets. Why: recovery from loss. How long: at most 30 days. Who: the operator holding
a private key; the storage provider holds files it cannot open. Nothing is sent until the
provider's agreement is signed (`hg-vendor-dpa`).

## Module boundaries

`infra/backup/` and `infra/scripts/`. No Django module and no backend change.

## Out of scope

- Choosing or paying for a provider, and creating the bucket, account or keys.
- Uploaded files (`cur-media-backup`), a timed drill from a real copy (`rch-restore-drill`),
  production (`lb-prod-ops-apply`), the error tracker's database (`lb-error-tracking`).
- Point-in-time recovery. A nightly copy meets an RPO of 24 h, plus the minutes a run takes.
- Redis: queued tasks and counters are not backed up; a restore starts with an empty one.
- Provider object locks: they differ by provider, so that is settled when one is chosen.
- **The privacy draft.** Its deletion paragraph mentions backups for files only and says name and
  email are removed "at once". It needs a sentence saying the backup copy of the account also lasts
  up to 30 days. Legal text is the owner's and counsel's: handed to `lb-privacy-notice-final`.

## Test plan

- `infra/backup/test-backup.sh`: the scripts with real `age` and real `rclone` against local S3 and
  SFTP servers, with stubs for `docker`, `systemctl` and the clock. In the `security` job.
- `infra/backup/test-roundtrip.sh`: in the first `e2e` shard, right after migrate and seed. A real
  dump, encrypted, uploaded, downloaded, opened and restored into an empty Postgres, then compared
  table by table, and Django's `migrate --check` run against the copy.
- `infra/scripts/test-deploy-lib.sh`: the new function and its place in `ship.sh`.

Playwright: none. There is no user-facing behaviour, so the D3 row says "by design".

**Proved only on a real host (conductor, runbook):** the timer fires, a real provider accepts the
copy, the heartbeat arrives, the operator's own key opens a real copy, and the 4-hour target
(`rch-restore-drill`).

## Open questions

None that blocks the build. Before the first real copy, the owner provides the key pairs, the
storage and the signed agreement.
