---
title: Data protection impact assessment (draft)
status: draft
date: 2026-12-16
decided-by: drafted by an agent under dec-legal-texts; counsel approves, the owner commits
supersedes: null
superseded-by: null
---

> **Draft, not legal advice, pending counsel review.** Not approved and not published.
> Text in `[[DOUBLE_BRACKETS]]` is a placeholder; text in `[single brackets]` is a note to
> the reader and is not part of the document.

[note: GDPR Art. 35. Placeholders and the tag key are in `2026-12-16-legal-drafts-index.md`.
Part 1 is the screening, Part 2 the assessment of the core product. Chat, attachments and
leaderboards are the `msg-privacy-docs` addendum and are marked where they belong.
Likelihood and severity are the drafter's judgement, marked as proposed, for counsel to
adjust. Every risk is written with the control that answers it; a control that is not yet
built names the unit that owes it.]

# Part 1: screening

## The product being assessed

kaleem is a learning platform. Students, who may be children, take lessons in Quran,
Tafsir and Arabic from teachers by live video. Parents pay a monthly subscription and
follow their child's schedule, reports and progress. Staff run matching, quality checks,
support and payouts.
[D:dec-legal-texts] [C:backend/kaleem/scheduling/models.py]

## The nine criteria

The European Data Protection Board's guidelines (WP248) list nine criteria; a processing
that meets two or more usually needs an assessment. [P:the guideline's own rule of thumb]

| # | Criterion | Applies (proposed) | Reasoning |
| --- | --- | --- | --- |
| 1 | Evaluation or scoring | partly | a teacher writes a report on each lesson and may rate the student; the student or a linked parent may rate the lesson; a student earns points, levels, streaks and badges for lessons held, course lessons marked done and weeks in a row. They count what was done, not how well [C:backend/kaleem/assessment/models.py] [C:backend/kaleem/engagement/models.py] [C:backend/kaleem/engagement/badges.py] |
| 2 | Automated decision with legal or similar effect | no | an offer is computed, but a teacher accepts it or staff assign by hand; no decision about a person is taken by the system alone [C:backend/kaleem/scheduling/matching.py] |
| 3 | Systematic monitoring | no | no analytics tracker, no advertising and no recording of lessons; call diagnostics are failure codes and connection statistics, kept 90 days [D:dec-cookies] [C:backend/kaleem/scheduling/diagnostics.py] [A:ADR-0034] |
| 4 | Sensitive or highly personal data | possibly | the subjects a student asks for (Quran, Tafsir, Arabic) may reveal religious belief; a lesson's video shows a child's face and home; this is a question for counsel (question 2) [C:backend/kaleem/curriculum/models.py] |
| 5 | Large scale | not yet | the number of families is small at launch and is not recorded here; the criterion is re-read when the numbers are known [P:the owner supplies the launch size] |
| 6 | Matching or combining datasets | no | each module keeps its own tables and others reach them only through services; nothing is joined with an outside dataset [C:backend/pyproject.toml] |
| 7 | Vulnerable data subjects | yes | children, and registration has no minimum age (`rch-d-minors`); a teacher and a child are also in an unequal position [C:backend/kaleem/identity/api/serializers.py] [D:rch-d-minors] |
| 8 | Innovative technology | no | standard browser video (WebRTC) between two peers, with a relay only when a direct path fails [A:ADR-0034] |
| 9 | Prevents a person using a right or service | no | a person can export and delete their data themselves, without writing to anyone [C:backend/kaleem/platform/personal_data.py] [A:ADR-0048] |

## Result

Criteria 7 and 1 apply, and 4 may. That is two or more, so an assessment is done, and
Part 2 is it. [P:the conservative reading; counsel may disagree in either direction]

# Part 2: assessment of the core product

## 1. What is processed and why

The activities are listed one by one in `2026-12-16-ropa-draft.md`. In short: [P:a pointer to the record of processing]

- **Accounts and families:** email, name, birthdate, a hashed password, language and time
  zone, and the link between a parent and a child. [C:backend/kaleem/identity/models.py]
- **Teaching:** what a student asks to study and when they and a teacher are free, who they
  are paired with, each lesson's time and status, the live lesson itself, the teacher's
  report on it, ratings, and any change staff make to a rating or report.
  [C:backend/kaleem/scheduling/models.py] [C:backend/kaleem/assessment/models.py]
- **Progress:** a student's points, level, weekly streak and badges. [C:backend/kaleem/engagement/models.py]
- **Money:** the plan and its status at the payment provider, and what a teacher earns.
  [C:backend/kaleem/billing/models.py]
- **Files and messages:** a teacher's resources and a person's photo; chat is the addendum.
  [C:backend/kaleem/content/models.py]
- **Running it:** notices and email, logs, a staff-read audit trail and backups.
  [C:backend/kaleem/notifications/models.py] [A:ADR-0069]

The purposes are to deliver and charge for lessons, to keep children safe, to keep the
service working, and to meet accounting duties. [D:dec-legal-texts]

## 2. Necessary and proportionate

- **Minimum data.** A report records a passage as a surah and ayah range, with no text and
  no recitation. [C:backend/kaleem/assessment/content.py] Email to a person carries the
  least it can and names no one else's address. [A:ADR-0023]
- **No recording of lessons.** The video and audio go between the two browsers and are not
  stored by kaleem. [C:backend/signaling/app.py] [A:ADR-0034]
- **No card data.** Payment is taken on the provider's hosted page; kaleem keeps only
  identifiers and status. [C:backend/kaleem/billing/providers/stripe_provider.py]
- **No tracking.** There is no analytics or advertising on any surface. [D:dec-cookies]
- **Storage limits** are set per data set and enforced by purge jobs where they exist.
  [D:lb-dec-retention] [C:backend/kaleem/identity/retention.py]
- **Rights are self-service.** A signed-in person can download their data and delete their
  account, which anonymizes it in place. [C:backend/kaleem/platform/personal_data.py] [D:lb-dec-erasure-semantics]
- **Open point.** Whether religious belief is revealed by enrolment, and so whether
  Art. 9 conditions are needed, is for counsel. [P:question 2 in the index]

## 3. Risks and their controls

Likelihood and severity are proposed: low, medium or high. "Residual" is what remains after
the controls that exist today. [P:the drafter's scale, for counsel to adjust]

| # | Risk to the person | Likelihood and severity | Controls in place | Residual and what is owed |
| --- | --- | --- | --- | --- |
| 1 | A child opens an account with no age check and no parent involved | high, medium [P:proposed] | a parent can create and link a child's account, and a child under a leaderboard stint needs a parent's recorded approval [C:backend/kaleem/identity/models.py] [C:backend/kaleem/engagement/models.py] | open until counsel decides (question 1); an age gate is the parked unit `rch-legal-age-gate` [D:rch-d-minors] |
| 2 | One family's data is shown to another account | low, high [P:proposed] | a module cannot read another's tables, only its services, and CI fails on a breach; a person's export names the other person in a lesson by id and role only [C:backend/pyproject.toml] [C:backend/kaleem/scheduling/personal_data.py] | low |
| 3 | A stranger joins a child's live lesson, or the call is intercepted | low, high [P:proposed] | a room holds two participants, each admitted by a short-lived signed token that travels as a protocol and not in the address; media is encrypted between peers; the relay's credentials are ephemeral [C:backend/signaling/app.py] [C:infra/coturn/turnserver.conf] [A:ADR-0035] | low |
| 4 | An adult teacher contacts a child outside what the lesson needs | low, high [P:proposed] | a teacher account is created only by staff, either directly or on approving an application, and a teacher receives offers only once staff place them in the matching pool; chat is in the product, can be reported, and staff may read a reported chat (detail in the addendum) [C:backend/kaleem/identity/services.py] [C:backend/kaleem/curriculum/applications.py] [C:backend/kaleem/identity/models.py] [C:backend/kaleem/scheduling/models.py] [owed: msg-privacy-docs] | the safeguarding policy itself is the owner's and counsel's, outside data protection |
| 5 | Data kept longer than it is needed | medium, medium [P:proposed] | a schedule with a purge for each data set that has one [D:lb-dec-retention] [C:backend/kaleem/billing/retention.py] | the upload purge and the backup rotation are owed (`cur-content-retention`, the backup units) |
| 6 | Someone takes over an account | medium, high [P:proposed] | email must be verified; passwords need ten characters and common ones are refused; the session cookie is `HttpOnly`, `Secure` and `SameSite=Lax`; requests that change data need a CSRF token; credential links keep the secret out of the address the server sees; adding an email alerts the old one without naming the new one [C:backend/config/settings/base.py] [C:backend/config/settings/production.py] [A:ADR-0053] [A:ADR-0023] | low |
| 7 | Payment details are exposed | low, high [P:proposed] | kaleem holds no card data; checkout is the provider's hosted page; a webhook's signature is checked first [C:backend/kaleem/billing/providers/stripe_provider.py] | low |
| 8 | Staff read more than they need | low, medium [P:proposed] | staff endpoints refuse anyone not staff, and staff reads are written to one shared log kept 12 months; staff read reports and ratings only through pages that log it [C:backend/kaleem/platform/permissions.py] [A:ADR-0069] [C:backend/kaleem/assessment/api/staff_views.py] | low to medium: the log does not cover every staff view yet, and the separate admin site records changes, not reads (index, "Gaps") [A:ADR-0069] |
| 9 | A hostile or personal file is uploaded and served | medium, medium [P:proposed] | the file type is read from its bytes, there are size caps, images are re-encoded with their metadata removed, the bucket is private and a file is read by a five-minute signed address [C:backend/kaleem/content/services.py] [A:ADR-0062] | low |
| 10 | A saved copy of a schedule on a shared device | medium, low [P:proposed] | the copy holds named fields only, for 14 days, deleted on sign-out and when the session ends, and nothing the server says is cached by the helper [A:ADR-0065] | the device's own protection applies |
| 11 | Logs and diagnostics hold addresses and user agents | medium, low [P:proposed] | the applications' access logs hold no query string or cookie; host logs live in the journal for 28 days; call diagnostics are purged at 90 days [A:ADR-0053] [A:ADR-0068] [C:backend/kaleem/scheduling/diagnostics.py] | low |
| 12 | Personal data leaks through an error report or an email | medium, medium [P:proposed] | an email carries the least data; the tracker is self-hosted and not yet configured [A:ADR-0023] [D:lb-dec-monitoring-services] | scrubbing reports before the tracker is switched on is owed (`ISSUES.md`) |
| 13 | Data goes to a processor outside the EU without a lawful mechanism | medium, medium [P:proposed] | each processor is named and its agreement is "to sign"; hosting, storage and backups are decided to be in the EU [D:lb-dec-prod-hosting] [D:dec-cur-storage-provider] [D:dec-backup-policy] | the mechanism for Stripe, AWS and Cloudflare is for counsel (question 4) |
| 14 | Deleting an account leaves personal data behind | medium, medium [P:proposed] | erasure anonymizes in place and removes the person's rows through a hook in every module, and a test fails if a model has none [C:backend/kaleem/identity/personal_data.py] [A:ADR-0048] | backups, once built, will hold a copy for up to 30 days; erasure is refused while a subscription is live [C:backend/kaleem/billing/personal_data.py] [D:dec-backup-policy] |
| 15 | Enrolment in these subjects reveals a person's religion | medium, high [P:proposed] | the account records the subjects a person asks for and no belief field; the export and erase hooks cover them [C:backend/kaleem/curriculum/personal_data.py] | counsel decides whether Art. 9 applies and the condition (question 2) |
| 16 | A child is judged by a score, a report or a rating | low, medium [P:proposed] | points and badges count lessons held, course lessons marked done and weekly streaks, not results; only the student and a linked parent see them; a report is read by the family, the lesson's teacher, for 90 days the student's current teacher in the same subject, and staff; a teacher's rating of a student is deleted after 12 months [C:backend/kaleem/engagement/badges.py] [C:backend/kaleem/engagement/api/views.py] [C:backend/kaleem/assessment/services.py] | the family is not shown a teacher's rating of the student: counsel question 10 [C:backend/kaleem/assessment/personal_data.py] |
| 17 | A teacher learns which family gave a low rating | medium, medium [P:proposed] | the teacher sees only an average, and only once three different students have rated them; a child and a parent count as one; comments go to staff only, and a teacher's own export leaves out who rated and the comment [C:backend/kaleem/assessment/services.py] [C:backend/kaleem/assessment/personal_data.py] | low to medium: a small group of students is harder to keep anonymous [P:the drafter's judgement] |
| 18 | A staff change alters what a family or teacher wrote, or is misused | low, medium [P:proposed] | only staff can hide a rating or correct a report; each change needs a reason and records who and when; the earlier text of a report is kept; readers see that a report was corrected and when [C:backend/kaleem/assessment/services.py] [C:backend/kaleem/assessment/models.py] | nobody is told when a rating is hidden, though the person who gave it finds the change and the reason in their export; how long changes are kept is counsel question 11 [C:backend/kaleem/assessment/personal_data.py] |
| 19 | A parent keeps seeing a grown child's reports and progress | medium, medium [P:proposed] | access needs a recorded parent link [C:backend/kaleem/identity/services.py] | the link does not end or narrow at 18: counsel question 9 [C:backend/kaleem/identity/services.py] |

## 4. Not covered here

- Chat, chat attachments and the leaderboard: the data, who sees it, how long it is kept
  and the risks of children being shown to each other under an alias.
  [owed: msg-privacy-docs]
- Anything built after the commits the index names. [owed: lb-privacy-notice-final]

## 5. Who was consulted

No family or teacher has been consulted yet; the staging preview is where they are.
[D:dec-preview-mode] Counsel has not reviewed this assessment. Whether a data-protection
officer is required is counsel's question 7. [P:nothing is recorded as consulted]

## 6. Sign-off

[note: left blank on purpose. Counsel's opinion, the owner's decision on each residual risk
and the date go here when the draft is reviewed. The DPIA is revisited when chat and
leaderboards are added, when the age position changes, and at each material change.]

| Item | Name | Date |
| --- | --- | --- |
| Counsel's opinion [P:blank until reviewed] | | |
| The owner's decision on the residual risks [P:blank until decided] | | |
