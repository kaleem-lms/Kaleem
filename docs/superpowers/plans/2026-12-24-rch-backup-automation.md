---
spec: docs/superpowers/specs/2026-12-24-rch-backup-automation-design.md
status: draft
---

Size M. Repos: `infra` (worktree `kaleem-worktrees/infra-rch-backup-automation`, branch
`feat/rch-backup-automation`, runbook section 1) and meta (this worktree). No Django migration, no
backend change, no coverage floor, no `.env.production` value. Infra has no gate tool: its gate is
its shell tests plus `shellcheck`.

Do not touch `docker-compose.production.yml` or the deploy's sync list. If a step seems to need it,
stop and escalate. Contact no real host: every server in the tests is local.

## Steps

1. [x] **`backup.sh nightly`, test first (red).** `infra/backup/test-backup.sh`, in the style of
   `scripts/test-deploy-lib.sh` (named cases, a table, non-zero exit if any fails). Real `age` and
   `rclone`; throwaway keys made in the test; `docker`, `heartbeat.sh` and the clock (`BACKUP_NOW`)
   stubbed; settings, folders and paths under a fixture `ROOT`.
   - `nightly_without_settings_says_so_and_exits_0` (no dump, no heartbeat)
   - `nightly_with_some_settings_names_the_missing_and_fails`
   - `nightly_without_public_keys_fails_when_storage_is_set`; `one_public_key_is_a_warning`
   - `nightly_uploads_the_database_and_the_env_file` (each opens with **either** key and matches)
   - `the_store_never_holds_plain_data` (a sentinel in the dump and in the env file is in no
     uploaded byte)
   - `a_failed_dump_uploads_nothing` (the stub writes half a dump, then exits 1)
   - `a_failed_upload_fails_and_says_which_step`; `the_temporary_folder_is_empty_after_every_run`
   - `deletes_copies_from_day_28_and_keeps_day_27`
   - `a_copy_of_29_days_left_behind_fails_the_run` (`BACKUP_DELETE_OLD=no`)
   - `delete_old_no_deletes_nothing`; `never_deletes_the_last_copy`
   - `ignores_names_that_are_not_ours`; `keep_days_over_28_is_refused`
   - `ok_is_sent_only_after_both_uploads_and_the_age_check`; `fail_names_the_step_only`
   - `no_setting_value_is_ever_printed` (sentinels absent from the output and from every argv)
   - `a_second_run_at_once_is_refused` (`flock`)
   - added at review: `a_clock_far_ahead_deletes_nothing_and_fails`,
     `a_copy_dated_in_the_future_fails_the_run`, `a_callers_rclone_variables_are_ignored`
2. [x] **`backup.sh nightly` (green).** `set -euo pipefail`, `umask 077`. `backup.env` is parsed,
   never sourced; only `BACKUP_*` and `RCLONE_CONFIG_OFFSITE_*` names are read; `RCLONE_CONFIG` is
   `/dev/null` so no other remote is picked up. Dump with
   `pg_dump -Fc --lock-wait-timeout=60s` through `docker exec` (container from
   `BACKUP_PG_CONTAINER`, default `kaleem-postgres-1`; user and database from the container's own
   environment). Upload with `rclone copyto`. Names: `kaleem-<UTC stamp>.dump.age`,
   `env-<UTC stamp>.age`. One date function serves both deletions. Also `check`: the same age check,
   read-only, plus the newest copy's age; exits 1 over 26 h.
   Commit `feat(backup): nightly encrypted offsite copy`.
3. [x] **The two kinds of storage, test first.** The same upload, list and delete over real
   protocols: `rclone serve s3` and `rclone serve sftp` from the `rclone/rclone` image pinned by
   version and digest, published on 127.0.0.1 only. The client is the host's `rclone`.
   - `works_over_s3`; `a_wrong_s3_secret_fails`
   - `works_over_sftp`; `sftp_with_another_server_key_fails`; `sftp_without_a_pinned_key_is_refused`
4. [x] **`backup.sh pre-migration <sha>`, test first.**
   - `pre_migration_without_public_keys_says_so_and_exits_0`
   - `pre_migration_writes_one_encrypted_file` (mode 600, name holds the SHA, opens with a key)
   - `pre_migration_keeps_the_newest_five`; `nightly_removes_local_dumps_from_day_28` (with **no**
     storage configured)
   - `a_failed_pre_migration_dump_exits_1_and_leaves_no_partial_file`
   - `pre_migration_refuses_a_bad_sha`; it never reads `backup.env` (the deploy user cannot)
5. [x] **`ship.sh` step 6d, test first**, in `scripts/test-deploy-lib.sh`. `pre_migration_dump
   CONTAINER SHA` in `deploy-lib.sh`, docker and `backup.sh` stubbed.
   - `dump_not_installed_is_a_message_and_runs_nothing` (no docker call, status 0)
   - `no_pending_migration_takes_no_dump`
   - `a_pending_migration_takes_a_dump`; `an_unreadable_migration_state_takes_a_dump`
   - `a_failed_dump_returns_1`; `a_hung_dump_is_cut_off` (`timeout`, 600 s, shorter in the test)
   - `skip_is_honoured_and_loud`
   - `ship_dumps_between_6c_and_7_and_rolls_back` (the pattern of
     `ship_runs_check_deploy_between_6b_and_7_and_rolls_back`: stop, `rm -f`, `restore_signaling`,
     `exit 1`)

   Then the function and the step. The diff of `ship.sh` is that one block.
   Commit `feat(deploy): dump the database before a migration`.
6. [x] **`restore-db.sh` and the round trip, test first.** `infra/backup/test-roundtrip.sh
   <source postgres container>`: start an empty `postgres:18-alpine`, run the real `backup.sh
   nightly` against the source into a local folder, fetch the copy, decrypt it, pipe it to
   `restore-db.sh`.
   - `restored_content_is_identical`: per table, row count plus a hash of the rows **sorted**, and
     every sequence value
   - `the_comparison_can_fail` (change one row in the copy; the check must go red)
   - `the_source_is_not_empty` (at least one user and 50 tables, or the test proves nothing)
   - `the_env_copy_is_identical`
   - `restore_refuses_a_database_with_tables`; `a_truncated_dump_restores_nothing`
   - Printed: size and time of the dump and of the restore

   Commit `feat(backup): restore into an empty database, tested by a round trip`.
7. [x] **`install.sh` and the systemd units, test first** (`ROOT=` fixture, `systemctl` stub, the
   pattern of `monitoring/host/install.sh`): installs both scripts and enables the timer; a second
   run changes nothing; names a missing `age` or `rclone` and installs nothing; refuses when not
   root; creates `/var/backups/kaleem/pre-migration` (700, owned by the owner of `/opt/kaleem`) and
   `/var/backups/kaleem/outgoing` (700, root); never creates or prints `backup.env`; warns if others
   can read it. The timer is `*-*-* 06:00:00 UTC`, `Persistent=true`. `systemd-analyze verify` where
   it exists. Add `backup.env.example`, and a `no_host_or_address_is_committed` case for
   `infra/backup/`. Commit `feat(backup): host installer and nightly timer`.
8. [x] **Heartbeat block.** Append `backup` to `monitoring/gatus/staging.yaml` (26 h,
   `failure-threshold: 1`). In `monitoring/test-monitoring.sh` add one case,
   `a_failed_backup_push_alerts_at_once`. The existing cases must stay green unchanged.
   Commit `feat(monitoring): backup heartbeat`.
9. [x] **CI** (meta, `ci.yml`).
   - `security` job, after "The monitoring stack and its scripts": install `age` and `rclone` with
     `apt-get`, then `infra/backup/test-backup.sh`. Keep it under a minute; the job's limit is 10.
   - `e2e-shard`, right after "Migrate and seed", `if: matrix.shard == 1`: install the two packages,
     run `test-roundtrip.sh "${{ job.services.postgres.id }}"`, then `python manage.py migrate
     --check` with `DATABASE_URL` pointing at the copy. It runs before the API starts, so nothing
     writes in between. No new job, so no `needs:` list changes.

   Commit `ci: test the backup scripts and restore a real dump on every PR`.
10. [x] **Mutation checks.** Break, see the named case red, restore: drop `pipefail`; encrypt to one
    key; upload the plain file; delete from day 29 instead of 28; remove the "last copy" guard; send
    `ok` before the age check; accept SFTP without the pinned key; make 6d ignore the dump's status;
    treat an unreadable migration state as "none"; drop the empty-database refusal; drop the sort in
    the comparison. Record each in the hand-back.
11. [x] **Docs** (meta).
    - `docs/runbook/backup-restore.md`, rewritten: the one-time key steps below; storage setup
      (private, EU, expiry rule, versioning off, a key limited to that bucket, agreement signed
      first); install; the settings; what a red `staging_backup` means and the first thing to do;
      restore after a bad migration; full rebuild; replacing a lost or leaked key; the drill log
      (kept).
    - `docs/runbook/deploy.md`: step 6d, what stops the deploy, the skip command, and a pointer to
      the full rebuild from "First-time VPS setup".
    - `docs/runbook/monitoring.md`: one table row and nothing else. `infra/CLAUDE.md`: one line.
    - ADR "Backup strategy" from the spec: public-key encryption on the host, 28 days, stop the
      deploy on a failed dump, the tools rejected. The conductor allocates the number at landing:
      0083 is provisional, and unlanded branches also use 0083 and 0084.
    - To the conductor, not committed here: the D3 row ("by design", with what the round trip proves
      and what it does not), a journal line, the privacy-draft sentence from "Out of scope", and that
      the schedule row "Backups" stays "owed" until the first real copy.
12. [ ] **Hand-back** (runbook section 3): merge `origin/main` in infra and `origin/master` in meta,
    re-run the gates, `gitleaks-range.sh` on both, clean trees.
    `needs: infra/ship.sh (hg-shipsh-review); nothing on the host before the merge`.

## As built

- Test keys for the SFTP servers are RSA pairs made with `openssl`; the server runs with
  `--no-auth`, so what is tested on that side is the pinned host key.
- Steps 3 and 4 passed on their first run, because `backup.sh` was written whole in step 2. Their
  proof is step 10.
- The round trip's store is `rclone serve sftp` on the host's own rclone, over a temporary folder.
- Two checks could not fail as first written and were changed: the cut-off dump now loses only its
  last bytes, and a case with rows in another physical order was added.

## Text the runbook must contain

**One-time key steps, on the operator's own computer, never on the server:**

1. Install `age`.
2. `age-keygen -o kaleem-backup-1.key`, then the same for `kaleem-backup-2.key`.
3. Put key 1 in the password manager. Put key 2 somewhere that does not depend on it (printed, or a
   USB stick in a safe place). **If both are lost, no backup can ever be opened.**
4. `age-keygen -y` on each file, both lines into `backup-recipients.txt`. This file is public.
5. Test: encrypt any file to `backup-recipients.txt` and open it with each stored key, reading the
   key back from where it was stored.
6. Send `backup-recipients.txt` to the host as `/etc/kaleem/backup-recipients.txt`.
7. Delete the two `.key` files from the computer.

**Restore after a bad migration:** stop the backup timer (start it again at the end, with one run
by hand); stop both colours' `django`, `celery-worker` and `celery-beat`;
rename the damaged database (do not drop it) and create an empty one; decrypt the pre-migration dump
on the operator's computer and pipe it to `restore-db.sh`; list who was erased after the dump from
the damaged database and run `erase_user` for each on the restored one; run `ship.sh <previous
sha>`; resend missed events from the payment provider; drop the damaged database once verified,
within 28 days.

**Full rebuild:** new host, Docker, `age`, `rclone`; log retention first; copy the infra files;
decrypt the newest `.env.production` copy into place; start `postgres` alone; restore the newest
dump; `ship.sh <latest sha>`; host check, monitoring and backup installs; DNS, `STAGING_HOST` and
the pinned host key. Record the time against the 4-hour target.

## Acceptance on staging (conductor, after the merge)

1. The merge's own deploy: green, the log says `pre-migration dump: not configured`, and
   `docker inspect -f '{{.Name}} {{.State.StartedAt}}'` for `signaling`, `postgres` and `traefik` is
   the same before and after, unless the deploy log or a newer upstream image explains it.
2. After the owner makes the keys: install. The next deploy with a migration leaves one file in
   `/var/backups/kaleem/pre-migration/`; the owner opens it with their key.
3. After the storage exists: write `backup.env`, start the service once by hand, `backup.sh check`
   passes, the heartbeat arrives, the owner opens a real copy. Next morning the timer has run.

Until step 3 the unit is merged, not closed. The timed drill is `rch-restore-drill`.

## Risks

- **Both private keys lost.** Every backup is useless. Hence two keys, the read-back test in step 5
  of the key steps, and the script's warning for a single key.
- **A dump blocks a deploy** that did not need it. The skip command, and no dump without a pending
  migration.
- **A green job that backs up nothing useful.** `ok` needs both uploads and the age check; the round
  trip runs on every PR; `rch-restore-drill` opens a real copy.
- **Host files drift**, since the deploy does not carry them. The monthly check re-runs the
  installer. `ship.sh` relies only on `pre-migration <sha>` and its exit status.
- **The nightly dump and a migration at the same moment.** The dump gives up waiting for a lock after
  60 s; a migration waits for a running dump, which took 0.2 s on 15 MB.
- **SFTP and a real S3 provider** were not tried while writing the spec. Step 3 covers the protocols;
  acceptance step 3 covers the provider.
- **CI:** two more packages and one more image. A registry or mirror outage turns a job red; re-run.
- **Shared files:** `ntf-beat-liveness` and `lb-error-tracking` also append to `staging.yaml` and
  `monitoring.md`. Expect a trivial merge.
- **Rollback.** Revert. On the host: `systemctl disable --now kaleem-backup.timer` and remove
  `/usr/local/lib/kaleem/backup.sh`; `ship.sh` then says "not configured". Local dumps must then be
  deleted by hand, because nothing ages them out any more.

## Verification

Each step: its cases red, then green. Whole: `bash infra/backup/test-backup.sh`,
`bash infra/scripts/test-deploy-lib.sh`, `bash infra/monitoring/test-monitoring.sh`, `shellcheck` on
every new or changed script, and `test-roundtrip.sh` against a local throwaway Postgres migrated and
seeded from the backend's `main`. `git diff --stat origin/main` in infra shows only `backup/`,
`scripts/{ship,deploy-lib,test-deploy-lib}.sh`, `monitoring/gatus/staging.yaml`,
`monitoring/test-monitoring.sh` and `CLAUDE.md`. Backend and dashboard gates: not touched. e2e: no
new flow (no user-facing behaviour); the existing suite stays green.
