---
title: Retention schedule (draft)
status: draft
date: 2026-12-16
decided-by: drafted by an agent under dec-legal-texts; counsel approves, the owner commits
supersedes: null
superseded-by: null
---

> **Draft, not legal advice, pending counsel review.** Not approved and not published.
> Text in `[[DOUBLE_BRACKETS]]` is a placeholder; text in `[single brackets]` is a note to
> the reader and is not part of the document.

[note: placeholders and the tag key are defined in `2026-12-16-legal-drafts-index.md`.
The "Enforced by" column is what the code does at the trunk commits named there; anything
not yet enforced names the unit that owes it.]

## Principle

Personal data is kept only as long as the purpose needs it, and a purge runs on a schedule
rather than by hand. [D:lb-dec-retention] [A:ADR-0023]

Deleting an account anonymizes it in place: the name, address, birthdate and credentials go,
and an empty row stays because other people's lessons, chats and reports point at it.
[D:lb-dec-erasure-semantics] [C:backend/kaleem/identity/personal_data.py]

## Schedule

| Data | Kept for | Decision | Enforced by |
| --- | --- | --- | --- |
| Account and profiles after deletion | anonymized in place at once; empty anchor rows stay | [D:lb-dec-erasure-semantics] | the identity erase hook [C:backend/kaleem/identity/personal_data.py] |
| Billing customer, subscriptions, incidents, and the customer at the payment provider | 12 months after the account is deleted | [D:lb-dec-retention] | `RETENTION` of 365 days and `purge_erased_customers`, nightly [C:backend/kaleem/billing/retention.py] |
| Earnings and payouts | `[[EARNINGS_RETENTION_PERIOD]]` | [D:dec-retention-new-domains] | no purge job: the erase hook keeps every row, so they outlive the person [C:backend/kaleem/billing/personal_data.py] |
| Login sessions | until they expire (Django's two-week default, not overridden); expired rows are deleted nightly | [D:lb-dec-retention] | `identity.tasks.apply_retention` [C:backend/kaleem/identity/retention.py] |
| Admin action log | 30 days | [D:lb-dec-retention] | `ADMIN_LOG_RETENTION`, the same nightly job [C:backend/kaleem/identity/retention.py] |
| Server and container logs | under 30 days (the journal keeps 28) | [D:lb-dec-retention] | journald and logrotate settings, with a check script [A:ADR-0068] [C:infra/scripts/host-log-retention.sh] |
| Error reports (the self-hosted error tracker, once it is set up) | 30 days; the source maps used to read them, which hold no personal data, 90 days | [D:lb-dec-retention] | the tracker's retention settings [A:ADR-0006] [C:infra/monitoring/docker-compose.tracker.yml] |
| Call diagnostics | 90 days | [D:lb-dec-retention] | `RETENTION` and a nightly purge [C:backend/kaleem/scheduling/diagnostics.py] |
| Domain event log | 90 days | [A:ADR-0063] | `RETENTION` and a nightly purge [C:backend/kaleem/platform/events.py] |
| Notification log (the in-app feed and its delivery records) | 90 days, read or not | [D:dec-retention-new-domains] | `purge_expired`, nightly [C:backend/kaleem/notifications/retention.py] |
| Staff-read audit log (who in staff read whom) | 12 months | [A:ADR-0069] | `RETENTION` and a nightly purge [C:backend/kaleem/platform/staff_reads.py] |
| Session reports | the lifetime of the lesson record; deleted if the student is erased, authorship cleared if the author is; a staff correction does not restart or extend this | [D:asm-d-retention] | the assessment erase hook [C:backend/kaleem/assessment/personal_data.py] |
| Ratings and their comments | 12 months: a teacher's rating of a student is then deleted whole; a family's rating keeps its stars and loses its comment. A rating is deleted at once if the student, the person who gave it or the person it is about is erased | [D:asm-d-retention] | `RATING_RETENTION` and `purge_expired`, nightly [C:backend/kaleem/assessment/services.py] [C:backend/config/settings/base.py]; the assessment erase hook [C:backend/kaleem/assessment/personal_data.py] |
| Staff changes to ratings and reports (who, when, the reason, and a corrected report's earlier text) | as long as the rating or report they changed; if the staff member is erased the row stays with no name | no separate clock was decided: counsel question 11 [P:for counsel and the owner] | deleted with the rating or report [C:backend/kaleem/assessment/models.py]; the assessment erase hook [C:backend/kaleem/assessment/personal_data.py] |
| Chats and their messages | the chat is deleted, with its messages and files, 12 months after the latest of its last message, its creation and the end of the teaching link; an open report, or one closed in the last 12 months, holds it; erasing an account blanks that person's messages at once | [D:dec-msg-retention] | `CHAT_RETENTION` and `purge_expired_chats`, nightly [C:backend/kaleem/messaging/services.py]; the messaging erase hook [C:backend/kaleem/messaging/personal_data.py] |
| Files in messages (a photo or PDF) | as long as the message; after an unsend, as the "Unsent messages: text and file" row says; deleted at once when the author erases their account; an older object version goes as the "Uploads" row says | [D:dec-msg-attachments] | the unsent and chat purge delete paths [C:backend/kaleem/messaging/services.py]; the erase hooks [C:backend/kaleem/messaging/personal_data.py] [C:backend/kaleem/content/personal_data.py] |
| Unsent messages: text and file | hidden from the chat at once; both deleted 30 days after the unsend, or later while the chat has an open report; erasing the account removes them at once | the messaging moderation and unsent-file units [C:backend/kaleem/messaging/services.py] | `UNSENT_BODY_RETENTION` and `blank_unsent_messages`, nightly [C:backend/kaleem/messaging/services.py] |
| Moderation reports and suspensions | a report: 12 months after it is closed, with any copy of a message it holds; a suspension: 12 months after it ends; an open report and a running suspension are kept | the messaging moderation unit [C:backend/kaleem/messaging/services.py] | `MODERATION_RETENTION` and `purge_moderation_records`, nightly [C:backend/kaleem/messaging/services.py] |
| Uploads (a teacher's resources and profile photos) | deleted at once from the database and the store; an older object version expires within 30 days under the bucket's lifecycle; the 30-day purge and the sweep of orphan objects are owed | [D:dec-cur-retention] | the delete path [C:backend/kaleem/content/services.py]; the purge, the version expiry and the offsite copy are [owed: cur-content-retention] |
| What a student keeps after their teacher stops teaching them (copies of lessons and resources as they were, and how far a former group member may read) | until the student's or the teacher's account is erased, or the teacher gives the same item again; chat messages keep their own clock | the owner's answer of 2026-12-24 [A:ADR-0086] | the curriculum, content and messaging erase hooks [C:backend/kaleem/curriculum/personal_data.py] [C:backend/kaleem/content/personal_data.py] [C:backend/kaleem/messaging/personal_data.py] |
| Resource reports (who reported a shared resource and why) | 12 months after the report is resolved; an open report is kept. While the resource stays removed, every resolved report on it is kept, so staff can still restore it; after a restore a report goes 12 months after it was resolved or after the last restore, whichever is later. Once the resource is deleted, only the date the report was resolved counts again. A reported file its teacher deletes is kept for staff until the report is resolved | the resource moderation unit [C:backend/kaleem/content/moderation.py] | `MODERATION_RETENTION` and `purge_moderation_records` [C:backend/kaleem/content/moderation.py], nightly [C:backend/config/settings/base.py] |
| Resource takedowns (what staff removed and why), and the rights wording confirmed for a file | a takedown: 12 months after the restore, or 12 months after the removal once the resource is gone; kept while the resource stays removed. The confirmed wording: as long as the resource | the resource moderation unit [C:backend/kaleem/content/moderation.py] | the same job, nightly [C:backend/config/settings/base.py] |
| Teacher applications, with their answers and attached files | rejected: 6 months after the decision; pending: 12 months after submission; a withdrawn one is erased by staff on request; an approved application belongs to the teacher's account and goes with it | the teacher-application unit [C:backend/kaleem/curriculum/applications.py] | `REJECTED_RETENTION` and `PENDING_RETENTION`, nightly purge [C:backend/kaleem/curriculum/applications.py] |
| Points, streaks and badges | the lifetime of the account | [D:dec-retention-new-domains] | the engagement erase hooks [C:backend/kaleem/engagement/personal_data.py] |
| Leaderboard memberships (each time a student joined, when they left, and the parent's approval) | the lifetime of the account, ended ones included, as the record of consent; deleted on erasure; erasing the approving parent's account removes their name from the child's record | [D:dec-retention-new-domains] [D:dec-eng-leaderboard] | the engagement erase hooks [C:backend/kaleem/engagement/personal_data.py] |
| Analytics caches | none held: analytics read live from the database; the shared cache is used for rate-limit counters | [D:dec-retention-new-domains] | no analytics cache exists [C:backend/kaleem/analytics/services.py] |
| Offline copy of the schedule on a device | upcoming lessons within 14 days of the last save; deleted on sign-out | [A:ADR-0065] | the dashboard's offline module [A:ADR-0065] |
| Language cookie on the marketing site | one year, set only when the visitor picks a language | [D:dec-cookies] | cookie `Max-Age` [C:marketing/src/lib/locale.ts] |
| Backups | 30-day rolling, encrypted, in the EU | [D:dec-backup-policy] | [owed: the backup units] |
| Trial-lesson requests | not collected: there is no trial lesson | [D:D-trl-exists] | n/a |

## Not on this schedule

- Data a processor keeps on its own clock. The processors are named in the processors
  draft, and their own retention is read from their documents when the DPAs are signed.
  [P:no retention is stated for a processor until its terms have been read]
- The account email address and display name of a person who has been anonymized: they
  are gone at once, so they have no clock. [C:backend/kaleem/identity/personal_data.py]

## Points counsel should see

- The 12-month moderation clock and the hold it puts on a chat are in the questions for
  counsel (number 5). [D:lb-dec-erasure-semantics]
- Ended leaderboard memberships are kept for the account's lifetime as the record of consent
  (question 17). [C:backend/kaleem/engagement/personal_data.py]
- Lesson records (matching requests, weekly times, lessons and call rooms) have no clock of
  their own: they stay with the account, and on erasure the person's own fields are
  anonymized at once while the rows remain for the other people in them. A fixed period is a
  decision for counsel and the owner. [D:lb-dec-erasure-semantics] [C:backend/kaleem/identity/personal_data.py]
- A staff change has no clock of its own, so its reason can outlast the 12-month limit on the
  rating comment it is about, and a corrected report's earlier text is kept as long as the
  report (question 11). [C:backend/kaleem/assessment/models.py]
- `[[EARNINGS_RETENTION_PERIOD]]` is the accountant's to give; the schedule cannot be
  published with the token still in it. [D:dec-retention-new-domains]
