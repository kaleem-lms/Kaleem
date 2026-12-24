# Runbook: backup and restore

Decisions: `dec-backup-policy` (encrypted, EU, offsite, 30-day rolling, RPO 24 h, RTO 4 h),
`lb-dec-retention`, ADR-0083. The files are in `infra/backup/`. **The deploy carries none of them:**
they are installed by hand, from a checkout on the operator's computer. `<staging>` is the SSH name
of the host. No host name, address, key or credential belongs in this repository.

Until the public keys and the settings are on the host, nothing is backed up. A deploy then logs
`pre-migration dump: not configured` and behaves as before.

## What is kept

| Copy | When | Where | How long |
| --- | --- | --- | --- |
| The database and `.env.production`, each encrypted | every night at 06:00 UTC | the offsite store, under `<env>/db/` and `<env>/env/` | 28 days |
| The database, encrypted | before a deploy that has migrations | `/var/backups/kaleem/pre-migration/` on the host | the newest five, none older than 28 days |

30 days is the most a copy may live (the privacy text's promise). Copies are deleted from day 28,
so that a late or missed run stays inside it, and a copy still there on day 29 fails the run.

Copies are encrypted with `age` to **public** keys. The server can write a backup and cannot open
one. The private keys stay with the operator and never go to the server.

Not backed up: uploaded files (`cur-media-backup`), Redis (queued tasks and counters; a restore
starts with an empty one), the monitoring host (`monitoring.md`). That includes the error tracker's
database, which is dumped by hand there ("The error tracker", "Backup").

## One-time key steps

On the operator's own computer, never on the server:

1. Install `age`.
2. `age-keygen -o kaleem-backup-1.key`, then the same for `kaleem-backup-2.key`.
3. Put key 1 in the password manager. Put key 2 somewhere that does not depend on it (printed, or a
   USB stick in a safe place). **If both are lost, no backup can ever be opened.**
4. `age-keygen -y kaleem-backup-1.key >backup-recipients.txt`, then
   `age-keygen -y kaleem-backup-2.key >>backup-recipients.txt`. This file is public.
5. Test each stored key, reading it back from where it was stored:
   `echo test | age -R backup-recipients.txt | age -d -i <the key read back>` prints `test`.
6. Send the public file to the host:
   `ssh <staging> 'sudo install -D -m 644 /dev/stdin /etc/kaleem/backup-recipients.txt' < backup-recipients.txt`
7. Delete the two `.key` files from the computer.

## Install on the host

The host needs `age` and `rclone` (`sudo apt-get install age rclone`). It touches no container.

```bash
tar -C infra/backup -cz host |
  ssh <staging> 'd=$(mktemp -d) && tar -xz -C "$d" && sudo bash "$d/host/install.sh"; rc=$?; rm -rf "$d"; exit $rc'
```

It installs `backup.sh` and `restore-db.sh` in `/usr/local/lib/kaleem/`, enables
`kaleem-backup.timer` and makes the folders under `/var/backups/kaleem/`. Running it again changes
nothing. With the public keys on the host (key step 6), the next deploy that has migrations takes a
dump first. The files do not travel with the deploy: after they change, run the command again.

The heartbeat needs the host check (`monitoring.md`), which installs `heartbeat.sh` and its
settings. Without it the job runs and says that the heartbeat was not sent.

## The offsite store

Set up once, with an S3-compatible or SFTP provider **in the EU** that is not the server's host.
**Sign its processor agreement first** (`hg-vendor-dpa`).

- A private bucket or folder, used for nothing else.
- A key or account limited to that bucket or folder.
- An expiry rule of 28 days on the store's side, where it has one. It still works if the server is
  gone.
- Object versioning off, or old versions expiring after 1 day.
- If the store's own rule does the deleting, set it to 27 days and put `BACKUP_DELETE_OLD=no` in the
  settings. The server's key then needs no permission to delete.

For SFTP, make a key pair for the store account and give the provider the public half. Put the
private half on the host as `/etc/kaleem/backup-store.key` (root, mode 600), and the store's host
keys in `/etc/kaleem/backup-store.known_hosts`: every line `ssh-keyscan -p <port> <store host>`
prints, after comparing the fingerprints with the ones the provider publishes. Without pinned keys
the script refuses to connect.

## Settings

Write them in a file outside the repository, starting from `infra/backup/backup.env.example`. Keep a
copy in the password manager (it is needed to reach the store when the server is lost), and send it:

```bash
ssh <staging> 'sudo install -D -m 600 /dev/stdin /etc/kaleem/backup.env' < backup.env
```

**Never in `.env.production`:** editing that file recreates `signaling` and `postgres`.

| Variable | Value | If missing |
| --- | --- | --- |
| `BACKUP_ENV` | `staging` or `production`; names the folder and the heartbeat | with the next two also unset: `not configured`, nothing is sent. Only some of the three: the run fails and names the rest |
| `BACKUP_REMOTE_PATH` | the bucket and an optional folder, or the SFTP folder | as above |
| `RCLONE_CONFIG_OFFSITE_TYPE` | `s3` or `sftp` | as above |
| `BACKUP_KEEP_DAYS` | 1 to 28 | 28 |
| `BACKUP_DELETE_OLD` | `yes` or `no` | `yes` |
| `RCLONE_CONFIG_OFFSITE_ACCESS_KEY_ID`, `..._SECRET_ACCESS_KEY` | s3: from the provider | required for s3 |
| `RCLONE_CONFIG_OFFSITE_PROVIDER`, `..._ENDPOINT`, `..._REGION` | s3: from the provider (`Other` if rclone does not know it) | depends on the provider |
| `RCLONE_CONFIG_OFFSITE_HOST`, `..._USER` | sftp: the account | required for sftp |
| `RCLONE_CONFIG_OFFSITE_KEY_FILE`, `..._KNOWN_HOSTS_FILE` | sftp: the two files above | required for sftp |
| `RCLONE_CONFIG_OFFSITE_PORT` | sftp: the port | 22 |

A `NAME=` line with no value counts as missing.

Then run it once by hand, and check:

```bash
ssh <staging> 'sudo systemctl start kaleem-backup.service; journalctl -u kaleem-backup -n 20 --no-pager'
ssh <staging> 'sudo /usr/local/lib/kaleem/backup.sh check'
ssh <staging> 'systemctl list-timers kaleem-backup.timer'
```

`check` changes nothing. It exits 1 when a copy is missing, the newest is over 26 hours old, or one
should have been deleted. Delete the local `backup.env` afterwards.

## When `staging_backup` is red

The alert means last night's offsite copy failed, or nothing has reported for 26 hours. The status
page names the step; the reason is in `journalctl -u kaleem-backup --since -2d` on the host.

| Step | What to do first |
| --- | --- |
| `settings`, `recipients` | the journal names the variable or the file; fix it |
| `dump` | `docker ps`, `journalctl -t kaleem-postgres-1 --since -1d`, `df -h` |
| `env-file` | `/opt/kaleem/.env.production` must be there and readable by root |
| `upload-db`, `upload-env`, `list` | the store: is it up, is the key still valid, is it full |
| `delete-old` | **the host's clock first** (`timedatectl`). If it is wrong, run `sudo systemctl stop kaleem-backup.timer` before the next 06:00: a second run on the same wrong date deletes the older copies. Then the key's permission to delete. Or the copies stopped a month ago or more: the next night's run then deletes by itself |
| `age` | a copy should be gone and is not: delete it by hand, then find out why. Or a copy is dated in the future: the clock was wrong when it was made, or is now. Check `timedatectl`, make sure a rightly dated copy exists (run the service once), then delete that copy by hand |
| no update received | `systemctl list-timers kaleem-backup.timer`; is the host check still sending |

Then run the service once by hand (above). If a monitoring host exists before the backups are set
up, this alert is red, which is true.

## The dump before a migration

`ship.sh` step 6d takes it when the new colour has a migration to apply. **If the dump fails, the
deploy stops** and rolls back as for a failed health check: nothing has been migrated. Fix the cause
(usually disk space or the database) and deploy again. For a fix that cannot wait, on the host:

```bash
SKIP_PRE_MIGRATION_DUMP=1 bash scripts/ship.sh <sha>
```

The log says in capitals that the dump was skipped. CI never sets it.

## Restore after a bad migration

Use the dump taken just before the migration. Everything written since is lost. Commands run on the
host in `/opt/kaleem` unless a step says otherwise.

1. Stop the backup timer, so that a night that falls in the middle cannot upload a half-restored
   database. Then stop both colours' API, worker and scheduler. The site is down from here:

   ```bash
   sudo systemctl stop kaleem-backup.timer
   docker ps --format '{{.Names}}' |
     grep -E '^kaleem-(django|celery-worker|celery-beat)-(blue|green)-1$' | xargs -r docker stop
   ```

2. Keep the damaged database under another name, and make an empty one:

   ```bash
   docker exec kaleem-postgres-1 sh -c 'db="${POSTGRES_DB:-$POSTGRES_USER}"
     psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d postgres \
       -c "alter database \"$db\" rename to damaged" -c "create database \"$db\""'
   ```

3. On the operator's computer: decrypt the dump and send it straight back. The private key stays on
   the computer. `sudo` on the host must not ask for a password here (or log in as root).

   ```bash
   ssh <staging> 'ls -l /var/backups/kaleem/pre-migration/'
   ssh <staging> 'sudo cat /var/backups/kaleem/pre-migration/<file>' |
     age -d -i kaleem-backup-1.key |
     ssh <staging> 'sudo /usr/local/lib/kaleem/restore-db.sh'
   ```

   It ends with `restore-db.sh: restored`, or nothing was changed.

4. **A restore brings back people who have since been erased.** List them from the damaged database.
   The time is the one in the dump's file name, in UTC:

   ```bash
   docker exec kaleem-postgres-1 sh -c 'psql -At -U "$POSTGRES_USER" -d damaged \
     -c "select id from identity_user where erased_at > timestamptz '\''<YYYY-MM-DD HH:MM:SS>+00'\'' order by id"'
   ```

5. Erase each of them again in the restored database, **before the site reopens**:

   ```bash
   DEPLOY_SHA=<previous sha> docker compose -f docker-compose.production.yml --env-file .env.production \
     --profile green run --rm django-green python manage.py shell -c '
   from django.contrib.auth import get_user_model
   from kaleem.platform.personal_data import erase_user
   for user in get_user_model().objects.filter(pk__in=[<ids>]):
       erase_user(user)
       print("erased", user.pk)
   '
   ```

   If it refuses for one (a subscription that is live in the older data), do step 7 first and run it
   again.

6. `bash scripts/ship.sh <previous sha>` (the last lines of `.deploy-history`).
7. Resend, from the payment provider's dashboard, the webhook events since the dump.
8. Check the site. Start the timer again and take one copy by hand:

   ```bash
   sudo systemctl start kaleem-backup.timer
   sudo systemctl start kaleem-backup.service; journalctl -u kaleem-backup -n 20 --no-pager
   ```

9. Drop the damaged database. It holds the same personal data, so this must happen within 28 days:

   ```bash
   docker exec kaleem-postgres-1 sh -c 'psql -U "$POSTGRES_USER" -d postgres -c "drop database damaged"'
   ```

If the damaged database can still be read, step 4 finds every erasure since the dump. If the server
is lost, deletions made since the last copy, at most about a day, are lost with the rest of that
day's data and have to be asked for again.

## Full rebuild

A new host, from the newest offsite copies. Note the time you start: the target is 4 hours.

1. Create the host. Install Docker with compose, `age` and `rclone`.
2. Bound the logs first (`log-retention.md`).
3. Make `/opt/kaleem`, owned by the deploy user, and copy in `docker-compose.production.yml`,
   `scripts/` and `coturn/turnserver.conf` from `infra/`.
4. On the operator's computer, with the store settings from the password manager:

   ```bash
   set -a; . <(grep -E '^(BACKUP|RCLONE_CONFIG_OFFSITE)_[A-Z_]+=.' backup.env); set +a
   export RCLONE_CONFIG=/dev/null
   # sftp: first point RCLONE_CONFIG_OFFSITE_KEY_FILE and ..._KNOWN_HOSTS_FILE at local copies.
   rclone lsf "offsite:$BACKUP_REMOTE_PATH/$BACKUP_ENV/env" | sort | tail -n 1
   rclone lsf "offsite:$BACKUP_REMOTE_PATH/$BACKUP_ENV/db" | sort | tail -n 1
   ```

5. Put `.env.production` back (decrypted on your computer, sent on stdin):

   ```bash
   rclone cat "offsite:$BACKUP_REMOTE_PATH/$BACKUP_ENV/env/<newest>" |
     age -d -i kaleem-backup-1.key |
     ssh <new host> 'sudo install -m 600 -o <deploy user> /dev/stdin /opt/kaleem/.env.production'
   ```

6. Install the backup scripts (above), without `backup.env` yet.
7. Start the database alone:
   `docker compose -f docker-compose.production.yml --env-file .env.production up -d postgres`
8. Restore the newest dump:

   ```bash
   rclone cat "offsite:$BACKUP_REMOTE_PATH/$BACKUP_ENV/db/<newest>" |
     age -d -i kaleem-backup-1.key |
     ssh <new host> 'sudo /usr/local/lib/kaleem/restore-db.sh'
   ```

9. Log in to the image registry and `bash scripts/ship.sh <latest sha>` (`deploy.md`).
10. Install the host check (`monitoring.md`), then `backup.env` and the public keys, and run the
    backup once by hand.
11. Point DNS at the new host. Update the `STAGING_HOST` secret and the pinned host key
    (`deploy.md`, "The staging host key").
12. Record the time taken in the drill log.

## Replacing a lost or leaked key

- **A private key is lost, or someone else may have seen it:** make a new pair (key steps 2 to 5),
  replace its line in `backup-recipients.txt` and send the file. Copies made from then on open with
  the new pair. Older ones open with the other key and are gone within 28 days. If the key was
  exposed, run a backup, check it, then delete the older offsite copies and the local dumps by hand.
- **The store's key may have been seen:** replace it at the provider, then in `backup.env`.

## Removing the backup job

`sudo systemctl disable --now kaleem-backup.timer`, delete `/etc/systemd/system/kaleem-backup.*`,
and `backup.sh` and `restore-db.sh` in `/usr/local/lib/kaleem/`, then `sudo systemctl daemon-reload`.
`ship.sh` then says `not configured`. **Delete `/var/backups/kaleem/` by hand:** nothing ages the
dumps out any more.

## Drill

`infra/backup/test-roundtrip.sh` restores a real dump of a migrated, seeded database on every pull
request. That proves the scripts, not the copies in the store. Every 2 months, open a real copy with
a stored key, restore it into a scratch database and check it (`rch-restore-drill` covers the first).

### Drill log

(none yet: the first drill is after the first real copy)
