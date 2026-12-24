---
number: 0083
title: Backup strategy
status: accepted
date: 2026-12-24
approval: spec approval by the conductor (dec-spec-approval)
related: ADR-0006 (amendment 2026-12-23, monitoring), ADR-0062 (storage), ADR-0068 (log retention), and the decisions `dec-backup-policy` and `lb-dec-retention`
---

## Context

`dec-backup-policy` asks for encrypted backups, offsite in the EU, on a 30-day rolling window, with
at most 24 hours of data lost and service back within 4 hours. The runbook described a cron job that
existed in no repository. The database holds children's records, and the legal drafts promise that
an erased record leaves the backups within 30 days. No storage provider has been chosen.

## Decision

1. **A nightly logical dump**, taken by the `pg_dump` inside the running database container, plus a
   copy of `.env.production`. A systemd timer on the host runs it. Point-in-time recovery is not
   needed for a 24-hour target.
2. **Encryption on the host to public keys** (`age`). The server can write a backup and cannot open
   one. The operator keeps two private keys, away from the server and from each other.
3. **Any S3-compatible or SFTP store** (`rclone`), set by variables. No vendor is named in the code.
4. **28 days**, not 30. A nightly deletion runs up to a day late and one run can be missed, and 30
   days is what is promised. A copy still there on day 29 fails the run. The store's own expiry rule
   is a second limit.
5. **An encrypted dump on the host before a migration**, and the deploy stops if it fails. The
   migration is the one step of a deploy that running the previous version does not undo. An operator
   can skip the dump by hand, and the log says so.
6. **The restore is tested on every pull request**: a real dump of a migrated, seeded database is
   encrypted, stored, fetched, restored into an empty server and compared table by table.
7. **Nothing is configured until the operator does it.** The files are installed by hand, not by the
   deploy, and the settings stay outside `.env.production`, whose edits recreate containers.

## Alternatives considered

- **Restic, Borg, or rclone's own encryption.** Each needs the secret that opens the backup on the
  server that makes it.
- **The provider's server snapshots.** At the same provider, with its own encryption and retention,
  and nothing a test can restore.
- **WAL archiving or a replica.** More moving parts than a 24-hour target needs.
- **A warning instead of stopping the deploy.** Nobody reads the log of a green deploy, and what
  makes a dump fail is also a reason not to migrate.
- **Backups in the deploy's file sync.** The job runs as root; installing it stays a deliberate act,
  as for the host checks.

## Consequences

- Losing both private keys loses every backup. The key steps make the operator read each one back.
- A restore brings back people erased since the dump; erasing them again is a step before the site
  reopens. Erasures made after the last copy of a lost server are lost with that day's data.
- Host files can drift from the repository; the installer is re-run by hand.
- A broken database can block a deploy that carries a migration.
- The dump and restore are single-threaded from a pipe. At 15 MB both take under a second; the
  4-hour target is mostly the rebuild of the host, to be timed by `rch-restore-drill`.
- Uploaded files are not covered (`cur-media-backup`), nor production's host settings
  (`lb-prod-ops-apply`), nor the error tracker's database on the monitoring host
  (`lb-error-tracking`): it is dumped by hand (`monitoring.md`) until a job is scheduled there
  (`ISSUES.md`).
