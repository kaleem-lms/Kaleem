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
Part 1 is the screening, Part 2 the assessment of the core product, and Part 3 the assessment
of chat, its attachments and the leaderboard.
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
| 1 | Evaluation or scoring | partly | a teacher writes a report on each lesson and may rate the student; the student or a linked parent may rate the lesson; a student earns points, levels, streaks and badges for lessons held, course lessons marked done and weeks in a row. They count what was done, not how well; a student who opts into the leaderboard is also ranked against other members by the month's points for lessons held [C:backend/kaleem/assessment/models.py] [C:backend/kaleem/engagement/models.py] [C:backend/kaleem/engagement/badges.py] [C:backend/kaleem/engagement/leaderboard.py] |
| 2 | Automated decision with legal or similar effect | no | an offer is computed, but a teacher accepts it or staff assign by hand; no decision about a person is taken by the system alone [C:backend/kaleem/scheduling/matching.py] |
| 3 | Systematic monitoring | possibly | no analytics tracker, no advertising and no recording of lessons; call diagnostics are failure codes and connection statistics, kept 90 days; chat messages are not scanned, but a linked parent can read the chats of a student under 18, and staff read a reported chat (question 12) [D:dec-cookies] [C:backend/kaleem/scheduling/diagnostics.py] [A:ADR-0034] [D:dec-msg-moderation] [C:backend/kaleem/messaging/policy.py] |
| 4 | Sensitive or highly personal data | possibly | the subjects a student asks for (Quran, Tafsir, Arabic) may reveal religious belief; a lesson's video shows a child's face and home; chat messages and photos are free input and may reveal more; this is a question for counsel (question 2) [C:backend/kaleem/curriculum/models.py] [C:backend/kaleem/messaging/models.py] |
| 5 | Large scale | not yet | the number of families is small at launch and is not recorded here; the criterion is re-read when the numbers are known [P:the owner supplies the launch size] |
| 6 | Matching or combining datasets | no | each module keeps its own tables and others reach them only through services; nothing is joined with an outside dataset [C:backend/pyproject.toml] |
| 7 | Vulnerable data subjects | yes | children, and registration has no minimum age (`rch-d-minors`); a teacher and a child are also in an unequal position; children use chat, groups included, and may appear on the leaderboard under an alias [C:backend/kaleem/identity/api/serializers.py] [D:rch-d-minors] [C:backend/kaleem/messaging/policy.py] [C:backend/kaleem/engagement/leaderboard.py] |
| 8 | Innovative technology | no | standard browser video (WebRTC) between two peers, with a relay only when a direct path fails [A:ADR-0034] |
| 9 | Prevents a person using a right or service | no | a person can export and delete their data themselves, without writing to anyone [C:backend/kaleem/platform/personal_data.py] [A:ADR-0048] |

## Result

Criteria 7 and 1 apply, and 3 and 4 may. That is two or more, so an assessment is done, and
Parts 2 and 3 are it. [P:the conservative reading; counsel may disagree in either direction]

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
- **Files and messages:** a teacher's resources and a person's photo; chat is Part 3.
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
| 4 | An adult teacher contacts a child outside what the lesson needs | low, high [P:proposed] | a teacher account is created only by staff, either directly or on approving an application, and a teacher receives offers only once staff place them in the matching pool; chat is in the product, can be reported, and staff may read a reported chat (Part 3, risk 20) [C:backend/kaleem/identity/services.py] [C:backend/kaleem/curriculum/applications.py] [C:backend/kaleem/identity/models.py] [C:backend/kaleem/scheduling/models.py] | the safeguarding policy itself is the owner's and counsel's, outside data protection |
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
| 16 | A child is judged by a score, a report or a rating | low, medium [P:proposed] | points and badges count lessons held, course lessons marked done and weekly streaks, not results; only the student and a linked parent see them, except that other leaderboard members see a month's lesson points under an alias (Part 3); a report is read by the family, the lesson's teacher, for 90 days the student's current teacher in the same subject, and staff; a teacher's rating of a student is deleted after 12 months [C:backend/kaleem/engagement/badges.py] [C:backend/kaleem/engagement/api/views.py] [C:backend/kaleem/assessment/services.py] [C:backend/kaleem/engagement/leaderboard.py] | the family is not shown a teacher's rating of the student: counsel question 10 [C:backend/kaleem/assessment/personal_data.py] |
| 17 | A teacher learns which family gave a low rating | medium, medium [P:proposed] | the teacher sees only an average, and only once three different students have rated them; a child and a parent count as one; comments go to staff only, and a teacher's own export leaves out who rated and the comment [C:backend/kaleem/assessment/services.py] [C:backend/kaleem/assessment/personal_data.py] | low to medium: a small group of students is harder to keep anonymous [P:the drafter's judgement] |
| 18 | A staff change alters what a family or teacher wrote, or is misused | low, medium [P:proposed] | only staff can hide a rating or correct a report; each change needs a reason and records who and when; the earlier text of a report is kept; readers see that a report was corrected and when [C:backend/kaleem/assessment/services.py] [C:backend/kaleem/assessment/models.py] | nobody is told when a rating is hidden, though the person who gave it finds the change and the reason in their export; how long changes are kept is counsel question 11 [C:backend/kaleem/assessment/personal_data.py] |
| 19 | A parent keeps seeing a grown child's reports and progress | medium, medium [P:proposed] | access needs a recorded parent link; an adult student can end it themselves; the parent stops managing the student's sign-in at 18 [C:backend/kaleem/identity/services.py] | the link does not end or narrow by itself at 18: counsel question 9 [C:backend/kaleem/identity/services.py] |

## 4. Not covered here

- Chat, chat attachments and the leaderboard are assessed in Part 3. [P:a pointer within this document]
- Anything built after the commits the index names. [owed: lb-privacy-notice-final]

## 5. Who was consulted

No family or teacher has been consulted yet; the staging preview is where they are.
[D:dec-preview-mode] Counsel has not reviewed this assessment. Whether a data-protection
officer is required is counsel's question 7. [P:nothing is recorded as consulted]

## 6. Sign-off

[note: left blank on purpose. Counsel's opinion, the owner's decision on each residual risk
and the date go here when the draft is reviewed. Part 3 has its own sign-off. The DPIA is
revisited when the age position changes, when the real-time chat signal is switched on, and at
each material change.]

| Item | Name | Date |
| --- | --- | --- |
| Counsel's opinion [P:blank until reviewed] | | |
| The owner's decision on the residual risks [P:blank until decided] | | |

# Part 3: chat and the leaderboard

[note: added by unit `msg-privacy-docs`. Chat and the leaderboard are built and merged; no real
family uses them yet. The product rules below are decided; whether they are lawful and enough
is for counsel (questions 12 to 17). Likelihood and severity are proposed.]

## 1. What is processed and why

- **Direct chats** between a teacher and a student they teach, or between a teacher and that
  student's parent, so that they can talk about lessons. [C:backend/kaleem/messaging/policy.py] [D:dec-msg-visibility]
- **Group chats** a teacher makes with 1 to 20 of the students they teach. Members see each
  other's full names and messages, including what was written before they joined. [C:backend/kaleem/messaging/services.py] [A:ADR-0072]
- **A linked parent** of a student under 18 reads that student's chats with teachers and cannot
  write in them; in a group, the parent of any member under 18 reads the whole group.
  "Under 18" follows the birthdate on the account, and an account with no birthdate counts as
  under 18. [C:backend/kaleem/messaging/policy.py]
- **Files:** one photo or PDF per message, in direct chats only, so that study material and
  work can be shared. [C:backend/kaleem/messaging/services.py] [D:dec-msg-attachments]
- **Reports and suspensions:** anyone who can read a chat can report it or one of its messages;
  staff review it, and can stop a person from sending. This is how children are protected from
  what is written. [C:backend/kaleem/messaging/services.py] [D:dec-msg-moderation]
- **Notices:** a new message raises a notice in the app and by email that carries no text and
  no name. [C:backend/kaleem/messaging/notices.py]
- **A real-time signal**, built and not switched on: our server would tell our own relay a
  chat id and the member ids; the relay would pass only the chat id to those members' open
  browsers, and stores nothing. [C:backend/inbox/app.py] [C:backend/kaleem/messaging/realtime.py] [A:ADR-0050]
- **The leaderboard:** a student who opts in is listed under a generated alias with a rank and
  the month's points from lessons held, to encourage them. [C:backend/kaleem/engagement/leaderboard.py] [D:dec-eng-leaderboard]

## 2. Necessary and proportionate

- **Only along a teaching relationship.** No two students and no two families can open a chat
  with each other; they meet only in a group their teacher makes. Writing stops when the
  teaching link ends. [C:backend/kaleem/messaging/policy.py]
- **Minimum data.** Notices and the real-time signal carry no words; a photo loses its
  metadata; a row shown on a board holds no name, email or id. [C:backend/kaleem/messaging/notices.py] [C:backend/kaleem/messaging/realtime.py] [C:backend/kaleem/content/services.py] [C:backend/kaleem/engagement/leaderboard.py]
- **No scanning.** Messages are not scanned, and staff read a chat only when someone reports
  it: the decision was moderation on report. [D:dec-msg-moderation] [C:backend/kaleem/messaging/services.py]
- **Choice.** The leaderboard is off until a student asks to join, and a minor also needs a
  linked parent's approval. [C:backend/kaleem/engagement/leaderboard.py]
- **Storage limits.** A chat and its files, an unsent message's text and file, reports and
  suspensions each have a clock and a nightly purge; leaderboard memberships are kept for the account's lifetime. [C:backend/kaleem/messaging/tasks.py] [C:backend/kaleem/engagement/personal_data.py]
- **Rights.** A person's download holds the messages they wrote and the reports they filed, not
  other people's words; deleting the account blanks their messages and removes their files. [C:backend/kaleem/messaging/personal_data.py] [C:backend/kaleem/messaging/personal_data_reports.py]
- **Open points** are questions 12 to 17 in the index. [P:for counsel]

## 3. Risks and their controls

The numbering continues from Part 2. [P:the drafter's scale, for counsel to adjust]

| # | Risk to the person | Likelihood and severity | Controls in place | Residual and what is owed |
| --- | --- | --- | --- | --- |
| 20 | An adult uses chat to contact a child outside what lessons need, or to move them elsewhere | low, high [P:proposed] | a chat exists only between a teacher and a student they teach or that student's parent, or in the teacher's own group; teacher accounts are created by staff; a student under 18 can write only with a linked parent, who can read the chats, and the thread says so; anyone who can read can report, and asking to talk outside kaleem is one of the reasons; staff can suspend; writing stops when the teaching link ends [C:backend/kaleem/messaging/policy.py] [C:backend/kaleem/messaging/models.py] [C:backend/kaleem/identity/services.py] [C:dashboard/src/features/messaging/components/ParentVisibleNotice.tsx] | messages are not scanned, so it rests on a parent reading or a report; where the age on an account is the one it states, see question 1 [D:dec-msg-moderation] |
| 21 | A photo that shows a child is sent, kept or passed on | low, high [P:proposed] | a student under 18 cannot send a photo; files go only in direct chats; a photo is re-encoded without metadata; files are private and open through a five-minute signed address, for those who may read the chat; unsending hides a file from everyone in the chat at once, and it is deleted 30 days later, or once no report on the chat is open if that is later; erasure and the chat purge delete it [C:backend/kaleem/messaging/policy.py] [C:backend/kaleem/messaging/services.py] [C:backend/kaleem/content/services.py] | a teacher or a parent can send a photo that shows a child, and a saved copy cannot be recalled [C:backend/kaleem/messaging/services.py] |
| 22 | A parent reads other families' children in a group | high, medium [P:proposed] | such a parent only reads; the thread tells members; only a teacher makes a group, of students they teach; students under 18 and adults are not added to the same group; a removed student and their parent lose the group [C:backend/kaleem/messaging/policy.py] [C:backend/kaleem/messaging/services.py] [C:dashboard/src/features/messaging/components/ParentVisibleNotice.tsx] | by decision, that parent sees the other members' full names and messages, including what was written before their own child joined; what other families must be told is question 13 [D:dec-msg-visibility] |
| 23 | A child's own privacy, when a parent reads their chat | high, medium [P:proposed] | the parent cannot write; the thread tells the child; for an account with a birthdate the parent's access ends on the 18th birthday, history included; a parent who is not linked to the child reads nothing [C:backend/kaleem/messaging/policy.py] [C:dashboard/src/features/messaging/components/ParentVisibleNotice.tsx] | a child has no chat a linked parent cannot read; the parent reads the whole history, from before the link too; what a parent and teacher write about a child is in a chat the child cannot read; a parent gives the birthdate when adding a child and is asked for a missing one; until then the account counts as under 18 and the access has no automatic end (question 12) [C:backend/kaleem/messaging/policy.py] [C:backend/kaleem/identity/services.py] |
| 24 | Staff read more than a report needs | low, medium [P:proposed] | staff have no standing access and read a chat only while it has an open report; each read of the queue, a report, a thread or a file is logged with the people named, and the log is kept 12 months [C:backend/kaleem/messaging/services.py] [C:backend/kaleem/messaging/api/staff_views.py] [A:ADR-0069] | staff see the whole chat, in a group every member's messages, not only the reported one, and unsent text and files not yet cleared; a closed report stays listed for 90 days with names and reason, without message text [C:backend/kaleem/messaging/services.py] |
| 25 | Text or files outlive their purpose: unsent text, report copies, held chats | medium, medium [P:proposed] | unsent text and its file are cleared together after 30 days, or once no report on the chat is open if that is later; a chat is purged 12 months after the latest of its last message, its creation and the end of teaching, a report 12 months after it is closed, a suspension 12 months after it ends; erasure blanks the person's messages [C:backend/kaleem/messaging/services.py] [C:backend/kaleem/messaging/tasks.py] [C:backend/kaleem/messaging/personal_data.py] | an open report, or one closed in the last 12 months, holds the whole chat; a copy of a message inside another person's report stays as long as that report; an erased or deleted file's older version and, once built, backups expire on their own clocks [C:backend/kaleem/messaging/personal_data_reports.py] [D:dec-cur-retention] [D:dec-backup-policy] |
| 26 | A mistaken or hostile report, and a reported person who is not told | low, medium [P:proposed] | a report does not by itself stop anyone writing: a suspension is a staff decision with a reason, for a time or until lifted; a suspended person is told, and until when; the reporter sees only open or closed; reporting is rate-limited [C:backend/kaleem/messaging/services.py] [C:backend/kaleem/messaging/api/views.py] | while open, a report lets staff read the chat, holds it and blocks deletion of the reported person's account; the person is not told of the report, it is not in their export, the refusal gives no reason, and the product offers no form to contest a suspension (question 14) [C:backend/kaleem/messaging/personal_data_reports.py] |
| 27 | Free text reveals belief, health or family matters | high, medium [P:proposed] | read by the members, a linked parent where the rules above allow, and staff on an open report; a message's words go into no notice, email or real-time signal; the chat's retention limit applies [C:backend/kaleem/messaging/policy.py] [C:backend/kaleem/messaging/notices.py] [C:backend/kaleem/messaging/realtime.py] | what a person types is not restricted; question 2 |
| 28 | A leaderboard alias is traced back to a child | low, medium [P:proposed] | the alias is a word from a closed list and a number, never typed; only active members see a board; fewer than five counted members shows no rows; at most 10 rows are listed, plus the reader's own rank; no name, email or id is shown [C:backend/kaleem/engagement/leaderboard.py] | members who know each other may guess from the points, which show how many lessons a member had that month; a board for one level also shows who shares the reader's level [C:backend/kaleem/engagement/leaderboard.py] [C:backend/kaleem/engagement/points.py] |
| 29 | Ranking puts pressure on a child, or shows how many lessons a family takes | medium, medium [P:proposed] | opt-in; a student can leave at any time and a parent can decline or remove; only lessons held move the board, not work a student marks done; others see an alias [C:backend/kaleem/engagement/leaderboard.py] | a month's points tell other members how many lessons the alias had [C:backend/kaleem/engagement/leaderboard.py] |
| 30 | A parent's approval for the leaderboard is missing, lapsed or outgrown | low, medium [P:proposed] | a student under 18, or with no birthdate, needs their own request and a linked parent's approval; with no linked parent they cannot join; approval stops counting when that parent's link ends or their account is erased [C:backend/kaleem/engagement/leaderboard.py] [C:backend/kaleem/engagement/personal_data.py] | whether approval is needed is fixed when the student asks, so at 18 nothing is asked again (question 17); where the age on an account is the one it states, see question 1 [C:backend/kaleem/engagement/leaderboard.py] |
| 31 | The real-time signal, once it is switched on | low, low [P:proposed] | it sends a chat id to current members only, not to a reading parent; no text, name or kind of chat; the browser then fetches through the API, which decides who reads; the ticket is not in the address; the relay stores nothing and logs no ids or tickets [C:backend/inbox/app.py] [C:backend/kaleem/messaging/realtime.py] [A:ADR-0050] | the host's logs can show when a browser is connected, kept as other server logs; this row is read again when the signal is switched on [A:ADR-0068] |

## 4. Sign-off

[note: left blank on purpose, to be filled after counsel has reviewed Part 3 (`hg-msg-dpia`).]

| Item | Name | Date |
| --- | --- | --- |
| Counsel's opinion on Part 3 [P:blank until reviewed] | | |
| The owner's decision on its residual risks [P:blank until decided] | | |
