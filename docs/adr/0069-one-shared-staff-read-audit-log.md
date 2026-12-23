---
number: 0069
title: One shared staff-read audit log in platform
status: accepted
date: 2026-11-22
---

## Context

ADR-0057 moves day-to-day staff work into the dashboard under `/staff`. The first of
those tools, `adm-families-and-subscriptions`, shows staff the names and email addresses
of parents and children and a family's subscription state. Three more staff units will
read people's data the same way: `msg-moderation` (conversations), `asm-admin-oversight`
(assessment results) and `pay-payout-runs` (teacher earnings).

Staff access to a person's data has to be accountable: who looked at whose data, and when.
Two things are easy to get wrong if each unit does it for itself: the log lives in several
tables with several shapes, and a read that is "audited" in a log call can still succeed
when the log write fails. A log nobody can query, or that is not written in the same
transaction as the read, is not an audit trail.

## Decision

1. **One table, in `platform`.** `platform.StaffRead` holds `actor_id` (the staff user),
   `action` (`"<app_label>.<name>"`, for example `identity.staff_family_viewed`),
   `subject_user_ids` (the people whose data was returned; a GIN index) and `occurred_at`.
   There are no user foreign keys, as on `DomainEvent`: platform holds ids and imports no
   business module.
2. **One writer.** A staff endpoint calls `platform.staff_reads.record(actor_id, action,
   subject_user_ids)` before it answers. It runs in the request's transaction
   (`ATOMIC_REQUESTS`), so if the write fails the request fails and no data is returned.
   `record` refuses an action that is not `<app_label>.<name>` and an empty subject list. A
   read that returns nobody's data has no subject, so it writes no row.
3. **Ids, an action and a time only.** The row never holds a name, an email address or the
   text a staff user searched for. The log is no wider than the data it records access to.
4. **Twelve months, then deleted.** `purge_expired_staff_reads` deletes rows older than
   `staff_reads.RETENTION` (365 days) in batches and is idempotent. The task ships in the
   release that adds the table; its beat entry (04:23 daily) follows in a later release,
   per the blue-green rule that a new task name is deployed one release before anything
   enqueues it.
5. **Part of the personal-data registry** (ADR-0048) as `platform.staff_reads`. A person's
   export lists the reads that named them as an action and a time, and does not name the
   staff member. Erasing a person deletes every row that names them, as subject or as
   actor, following the `platform.events` precedent.
6. **Nobody reads it in the app yet.** There is no endpoint and no screen. The owner reads
   it through the Django shell on request; a later unit can add a screen.
7. **A unit that adds a staff read adds an action name**, a test that the row is written
   with the right subjects, and a test that a failed write fails the request. It does not
   add a table.

## Alternatives considered

- **One audit table per module.** Each unit keeps its own. Rejected: four shapes, four
  retention jobs and four export hooks, and no single place to ask "who has looked at this
  family?".
- **Log lines only.** Cheap, and already how requests are recorded. Rejected: logs rotate,
  cannot be queried by person, and a read succeeds whether or not its log line was written.
- **Django admin's `LogEntry`.** Rejected: it records admin changes, not reads, and ADR-0057
  makes Django admin break-glass only.
- **Keep a person's rows on erasure** for accountability. Rejected by the owner (Q2): the
  data that was read is gone once the person is erased, so the row has nothing left to
  account for.
- **Write the row after the response, asynchronously.** Rejected: a read could succeed with
  no row. Failing the request is the point.

## Consequences

Good:

- One place to answer who looked at a person's data, with the same shape for every staff
  tool.
- A failed audit write never leaks data: no row, no response body.
- Export, erase and retention are done once.

Bad / costs:

- Every staff GET writes a row, so a staff read is a write. At staff volumes this is
  negligible. If the table is unavailable every staff read returns 500, which is
  deliberate.
- Staff list views that return many people (a search) write one row naming all of them, so
  the row says who was shown, not which of them the staff member then opened.
- The daily purge only starts once its beat entry lands in the follow-up release.
- No screen reads the log in v1.

## Note 2026-12-15: the purge is scheduled

The follow-up release has landed (meta #366): `platform-purge-staff-reads` is in
`CELERY_BEAT_SCHEDULE` at 04:23 UTC daily, so the purge in decision 4 now runs. The decision
itself is unchanged.

## Note 2026-12-22: CI checks the rule

The rule that every staff endpoint returning a person's data records the read is now checked
in CI (`plat-staff-read-coverage`): a backend test walks the URL patterns and fails on a staff
`GET` that writes no row and is not on a short allowlist of routes that return nobody's data.
The decision itself is unchanged.

## Amendment 2026-12-06: reads of people with no account

`adm-teacher-application` has staff read an applicant's CV, answers and email before any user
exists, so decision 1 (a read names user ids) cannot name them, and a second audit table is
what this ADR rejected. `StaffRead` gains `subject_refs`, an array of
`"<app_label>.<model>:<id>"` strings (additive migration, GIN index, default empty).

- `record(actor_id, action, subject_user_ids, *, subject_refs=())` requires at least one of
  the two, so a read that names nobody still writes no row, and refuses a malformed ref.
- `forget_refs(refs)` deletes every row naming one of them. Erasing a person deletes the rows
  that name them (decision 5); for someone with no account that is the consumer's erase path,
  not the user-keyed registry. The 12-month purge already covers these rows.
- Rows still hold ids, an action and a time only: a ref names a record, never a person.
- Once an applicant becomes a user, the staff read names the user id as well, so the person's
  own export and erasure (decision 5) find it.
