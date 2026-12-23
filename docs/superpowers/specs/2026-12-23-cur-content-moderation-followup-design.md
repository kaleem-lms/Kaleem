---
name: cur-content-moderation-followup
phase: v1 (wave 5, content stream)
modules: [content]
status: approved (retention rule confirmed by the owner 2026-12-23)
created: 2026-12-23
closed: null
---

## Goal

The contract step of `cur-content-moderation` (meta #409, live on staging). Three changes, in
this order:

1. **A removed resource stays restorable.** Staff reach Restore only from a report's review page,
   and today the purge deletes a report 12 months after it is resolved even while its resource is
   still removed. The purge must keep the report while the removal stands. This settles the
   `ISSUES.md` entry "A standing takedown can outlive every report that leads to it".
2. **The purge runs nightly.** `kaleem.content.tasks.purge_moderation_records` gets its beat
   entry. Its name deployed one release ago, as the blue-green rule asks.
3. **`rights_version` is required on a file upload.** The live dashboard already sends it.

This amends the retention and expand/contract parts of
`2026-12-23-cur-content-moderation-design.md`; everything else there stands.

## The retention rule

A **finished** matter keeps the 12-month rule (`policy.MODERATION_RETENTION`, 365 days). A matter
is not finished while the resource is removed.

| Report | Deleted |
| --- | --- |
| open | never (unchanged) |
| resolved, its resource never removed | 12 months after it was resolved (unchanged) |
| resolved, its resource **still removed** | kept |
| resolved, its resource **restored** | 12 months after it was resolved or after the last restore, whichever is later |
| resolved, its resource **deleted** | 12 months after it was resolved (unchanged) |

- **The rule covers every resolved report on the resource**, dismissed ones too: each opens the
  same review page while the resource is removed.
- **After a restore** a report resolved before the restore leaves on the
  same night as the takedown, because both count from
  `restored_at`.
- **After a deletion** there is nothing to restore, so the ordinary clock applies again. It counts
  from the report's resolution, not from the deletion: no deletion date is stored, and the
  takedown of a deleted resource already counts from the removal. If the 12 months have already
  passed, both rows go on the next night. Counting from the deletion would need a new column and
  would keep a family's report longer for no use.
- **Takedowns:** no change.

Restore is then always reachable: only resolving a report creates a takedown, and account erasure
keeps the user row, so it does not remove a person's reports. The Closed tab already lists
any report whose resource is still removed, however old, so no screen changes.

**Personal data (ADR-0023).** The same fields are kept, for longer in one case: a report, whose
reporter may be a child, stays as long as the resource stays removed. The purpose is unchanged
(staff can see why it was removed and can undo it). Who sees it, export and erasure are unchanged.

## User flow

Staff can open and restore a removed resource however long ago it was removed. Nobody else sees a
difference. A teacher whose tab still runs a dashboard from before the rights box gets a 400 on
upload whose message tells them to reload the page.

## Data model delta

None. No migration.

## API delta

`POST /api/v1/content/resources/files/`: a missing `rights_version` is a 400 on that field, with
the message an unknown or blank one already gets ("Reload the page and confirm your right to
share again.", already in the Arabic catalogue). Nothing is stored. The 403 for a caller with no
teacher profile still comes first. `content.services.create_file_resource` takes it as a required
keyword, so no other caller can skip it.

Resources uploaded before keep `rights_version = ""`, as do links; the column does not change.

## Schedule

`content-purge-moderation-records`, daily at **03:41 UTC** (the conductor's slot; nothing else
fires then). The task is idempotent, so both colours' beats dispatching it is harmless.

## Frontend

None: the dashboard already sends the version (`src/features/resources/api.ts`) and its picker is
off until the box is ticked.

## Module boundaries

Inside `content`, plus one settings entry. No new call, event or import-linter change.

## Documents

- `docs/decisions/2026-12-16-retention-schedule-draft.md`: the "Resource reports" row states the
  rule above; both resource rows name the nightly entry in place of "owed".
- `docs/decisions/2026-12-16-privacy-notice-draft.md`: "reports are kept 12 months" becomes 12
  months after the matter is closed, or longer while the resource stays removed.
- `docs/architecture/content.md`: retention, the beat entry, and the upload route's row.
- `ISSUES.md`: the entry is removed.

The drafts stay drafts, for `hg-counsel-review`.

## Out of scope

- A staff list of standing removals, or any new screen.
- Purging or versioning uploads (`cur-content-retention`).
- Asking teachers to confirm rights for files uploaded before the box existed.
- Chat reports (`messaging`), which have their own rule.

## Test plan

Backend only:

- A resolved report, `removed` or `dismissed`, on a still-removed resource survives any age.
- After a restore: kept the day before 12 months, gone on the day, together with its takedown.
- A report resolved long after an old restore still runs its own full 12 months.
- Once the resource is deleted, the report follows its own clock again.
- A takedown whose resource is gone holds back no other report.
- Through the API: remove, age 400 days, purge, then the review opens and Restore works.
- The beat entry names a registered task, at 03:41, once, colliding with nothing.
- An upload with no version is a 400 on that field, in English and Arabic, and stores nothing.

**e2e: none new.** The purge has no user-facing flow and needs a 12-month clock. The existing
upload flows (`resource-moderation`, `resources`, `resource-assignment`, `curriculum-resources`,
`phase-exit-curriculum`) run against the stricter endpoint, so they prove the real dashboard sends
the version. The D3 row for this area stays accurate.

## Open questions

None.
