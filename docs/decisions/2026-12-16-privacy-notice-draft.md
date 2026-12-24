---
title: Privacy notice (draft)
status: draft
date: 2026-12-16
decided-by: drafted by an agent under dec-legal-texts; counsel approves, the owner commits
supersedes: null
superseded-by: null
---

> **Draft, not legal advice, pending counsel review.** Not approved and not published.
> Text in `[[DOUBLE_BRACKETS]]` is a placeholder; text in `[single brackets]` is a note to
> the reader and is not part of the document.

[note: written for a parent or an adult student to read, in plain English. Placeholders and
the tag key are in `2026-12-16-legal-drafts-index.md`; the lawful bases are proposed (index
question 3). `rch-mkt-legal-pages` publishes it, in Arabic too, after counsel.]

# Privacy notice

Effective from `[[EFFECTIVE_DATE]]`. [P:set at publication]

## 1. Who we are

kaleem is run by `[[ENTITY_NAME]]`, of `[[ENTITY_ADDRESS]]`, in `[[ENTITY_COUNTRY]]`. We
are the controller of the personal data described here: we decide why and how it is used.
[D:lb-dec-legal-entity]

Questions or requests about your data go to `[[PRIVACY_CONTACT]]`. [P:the contact is the owner's to supply]

## 2. Who this notice is for

- **Students**, of any age, and **parents** who set up and pay for a child's lessons.
  [C:backend/kaleem/identity/models.py]
- **Teachers** who give lessons. [C:backend/kaleem/identity/models.py]
- **People who apply to teach** and have no account: see section 9. [C:backend/kaleem/curriculum/models.py]
- **Visitors** to our website. [C:marketing/src/lib/locale.ts]

## 3. What we collect, why, and on what basis

[note: each basis is proposed and pending counsel's review.]

| What | Why | Basis (proposed) |
| --- | --- | --- |
| Your email, name, birthdate, a password (kept as a hash), language and time zone; for a family, the link between a parent and a child | to give you an account, sign you in, and show you the product in your language and time | contract; for a child, the parent's contract and our legitimate interest in teaching the child [C:backend/kaleem/identity/models.py] [P:index question 3] |
| What a student wants to study, when you are free, who you are matched with, each lesson's time and status | to match a student with a teacher and run the lessons | contract [C:backend/kaleem/scheduling/models.py] [C:backend/kaleem/curriculum/models.py] |
| The live lesson | to let a student and a teacher see and hear each other. **We do not record lessons.** The picture and sound go between your browser and the other person's; a relay carries them, still encrypted, only when a direct path fails | contract [C:backend/signaling/app.py] [A:ADR-0034] |
| What went wrong in a call: a failure code, your browser's name and connection statistics | to find and fix a call that fails | our legitimate interest in keeping lessons working [C:backend/kaleem/scheduling/models.py] |
| A teacher's report on each lesson, and any correction our staff make to it | to tell the family what was covered and to put mistakes right | contract; our legitimate interest in quality [C:backend/kaleem/assessment/models.py] |
| Ratings: the stars and comment a student or parent gives after a lesson, and a teacher's rating of a student | to check quality | our legitimate interest in quality [C:backend/kaleem/assessment/models.py] |
| Points, levels, weekly streaks and badges, earned for lessons held, course lessons marked done and weeks in a row | to encourage a student to keep going | contract [C:backend/kaleem/engagement/models.py] [C:backend/kaleem/engagement/points.py] |
| Lessons a teacher assigns and whether a student marked them done | to run the course | contract [C:backend/kaleem/curriculum/models.py] |
| Files a teacher uploads, and a profile photo | to share study material and show who you are | contract; a photo is your choice [C:backend/kaleem/content/models.py] |
| A report about a shared resource: who reported it, the reason and your note; and, if our staff remove it, why and what the teacher was told. The teacher is not told who reported it, or that anyone did | to keep children safe and to deal with material shared without permission; reports are kept for 12 months after the matter is closed, or longer while the resource stays removed | our legitimate interest in keeping children safe and in respecting others' rights [C:backend/kaleem/content/models.py] [C:backend/kaleem/content/moderation.py] [P:index question 3] |
| The plan, its status and its dates, and an identifier at our payment provider. **We never see or keep your card number** | to take a monthly payment and know who has paid | contract; our legal duty to keep accounts [C:backend/kaleem/billing/models.py] [C:backend/kaleem/billing/providers/stripe_provider.py] |
| For teachers: what a teacher earns for each lesson and what we pay them | to pay teachers and keep accounts | contract; our legal duty [C:backend/kaleem/billing/models.py] |
| Notices in the app and by email, and which you switch off | to tell you a lesson was booked, cancelled or reported, and about your payment | contract for notices the service needs; our legitimate interest for the others, each with a one-click unsubscribe [C:backend/kaleem/notifications/models.py] [A:ADR-0075] |
| A record of when our staff read a person's data | so staff access is accountable | our legitimate interest [A:ADR-0069] |
| Server logs: the time, the page asked for, the answer; and, in the host's logs, the address and browser of the request | to run the service safely and look into abuse | our legitimate interest [A:ADR-0053] [A:ADR-0068] |
| Messages you send in chat, who you chat with, and how far you have read | so a teacher, a student and a parent can talk about lessons | contract; for a child, the parent's contract and our legitimate interest in teaching the child [C:backend/kaleem/messaging/models.py] [P:index question 3] |
| A photo or PDF you send in a message, with its name and size | to share work and study material | contract [C:backend/kaleem/messaging/models.py] [C:backend/kaleem/content/services.py] |
| A report about a message or a chat, your note, a copy of the reported message's words, what our staff wrote about it, and any stop on your sending messages | to keep people, children above all, safe | our legitimate interest in keeping children safe [C:backend/kaleem/messaging/models.py] [P:index question 3] |
| The leaderboard, if you join it: a made-up name, when you asked and left, and which parent approved | to let you compare your lessons this month with others, only if you choose | your consent, and for a child, a parent's [C:backend/kaleem/engagement/models.py] [D:dec-eng-leaderboard] [P:index question 17] |

We do not scan or filter messages automatically. Our staff read a chat only when someone has
reported something in it (section 4). [D:dec-msg-moderation] [C:backend/kaleem/messaging/services.py]

A new message raises a notice, in the app and by email, that says only that something is
waiting. It has none of the message's words and no name. [C:backend/kaleem/messaging/notices.py]

[note: for counsel. A self-hosted relay for chat is built and not switched on. When on, it
tells a member's open browser that a chat has something new. Our server tells the relay a chat
id and the member ids; the relay passes only the chat id to those members' open browsers, and
stores nothing. It is not mentioned to readers here because it adds no new data and
no new recipient; the record of processing (row 11) and the assessment (Part 3, risk 31)
describe it.] [C:backend/inbox/app.py] [A:ADR-0050]

[note: whether a student's choice of Quran, Tafsir or Arabic lessons reveals religious belief
is a question for counsel (index question 2). If it does, this table gains a condition for
processing it, and for a child, how that is given.]

We do not use your data to advertise to you. There is no analytics or advertising tool on
kaleem. [D:dec-cookies] [P:"we do not sell it" is for the owner to confirm before it is added]

## 4. Who sees your data

- **You**, and, for a child, **a parent** linked to the account. [C:backend/kaleem/identity/models.py]
- **The teacher and the student** in a lesson share that lesson. When either asks for their
  data, the file names the other person only by an internal number and a role, so a
  teacher's file does not carry a child's identity out of kaleem. [C:backend/kaleem/scheduling/personal_data.py]
- **A lesson's report** is read by the student, a linked parent, the teacher who gave the
  lesson and our staff, and for 90 days by the student's current teacher in the same subject.
  If our staff correct a report, it says so and gives the date. [C:backend/kaleem/assessment/services.py] [C:dashboard/src/features/assessment/components/ReportDetail.tsx]
- **A rating you give** is shared within the family as stars only. The comment is read only by
  the person who wrote it and our staff. The teacher sees an average, and only once three
  students have rated them. Our staff may hide a rating, which takes it out of that average.
  [C:backend/kaleem/assessment/services.py]
- **A teacher's rating of a student** is not shown to the family on any page. The student's
  own download gives its stars and date, without the comment. [C:backend/kaleem/assessment/personal_data.py]
  [note: counsel question 10 asks whether this is enough.]
- **Points, level, streak and badges** are seen by the student and a linked parent. [C:backend/kaleem/engagement/api/views.py]
- **When a teacher stops teaching a student**, the student and a linked parent keep the lessons
  and resources given until then, as they were that day, and can read that teacher's group chats
  up to then. [A:ADR-0086] [C:backend/kaleem/curriculum/services.py] [C:backend/kaleem/content/services.py]
- **Messages** are read by the people in the chat. A teacher can chat with a student they
  teach or with that student's parent, and can make a group of students they teach. In a group,
  members see each other's full names and everything written there, including what was written
  before they joined. [C:backend/kaleem/messaging/policy.py] [C:backend/kaleem/messaging/services.py]
- **A parent and a child's messages.** A parent linked to a student under 18 can read that
  student's chats with teachers and cannot write in them. The chat says so to the people in it.
  In a group, a parent of any member under 18 can read the whole group, other families'
  children included. Section 10 says when this ends. [C:backend/kaleem/messaging/policy.py] [C:dashboard/src/features/messaging/components/ParentVisibleNotice.tsx]
- **Files in messages.** One photo or PDF can go with a message, in a chat between two people.
  A photo's hidden details, such as where it was taken, are removed. The file is kept
  privately and opens through a five-minute link for the people who can read the chat.
  [C:backend/kaleem/messaging/services.py] [C:backend/kaleem/content/services.py]
- **A chat between a parent and a teacher** is read by those two. The child does not see it.
  [C:backend/kaleem/messaging/policy.py]
- **Our staff** read a chat only while it has an open report, and each such read is logged.
  They see the whole chat, not only the reported message, including words and files that were
  unsent and not yet removed. [C:backend/kaleem/messaging/services.py] [C:backend/kaleem/messaging/api/staff_views.py] [A:ADR-0069]
- **A report.** Anyone who can read a chat can report it or one of its messages, a child or a
  reading parent included. The person who reports sees only whether the report is open or
  closed. The person reported is not told. A person whose sending has been stopped is told so,
  and until when. [C:backend/kaleem/messaging/services.py] [C:backend/kaleem/messaging/personal_data_reports.py]
- **The leaderboard.** Only students who have joined see it. They see each other's made-up
  name, place and points from lessons held that month, and no name or email. Every lesson is
  worth the same number of points, so this shows how many lessons a member had that month. A
  board of members at one level also shows that they share your level. No rows are shown when
  there are fewer than five members to count. [C:backend/kaleem/engagement/leaderboard.py] [C:backend/kaleem/engagement/points.py]
  A linked parent of a child who asked to join sees the request and the made-up name. [C:backend/kaleem/engagement/leaderboard.py]
- **Our staff**, to run matching, quality checks, support and payouts. We keep a log of when
  staff open a person's data in our staff pages. [A:ADR-0069]
  [note: the log does not cover every staff view yet (index, "Gaps"). This sentence is
  published only once it does, or is narrowed.]
- **Companies that process data for us**, listed in section 5. [D:lb-dec-legal-entity]

## 5. Companies that help us

| Who | What for | What they see |
| --- | --- | --- |
| Stripe | taking payments | your email, the plan, and the card, which only Stripe holds [C:backend/kaleem/billing/providers/stripe_provider.py] |
| AWS (email) | sending our email | the address, subject and message [A:ADR-0016] |
| AWS (storage) | keeping uploaded files in the EU | the files [A:ADR-0062] |
| Cloudflare | our web addresses, and a check on the teacher-application form | traffic passing through, and what the check reads in the browser [A:ADR-0019] [C:backend/kaleem/platform/captcha.py] |
| `[[HOSTING_PROVIDER]]` | the servers we run on, in the EU | everything on them [D:lb-dec-prod-hosting] |
| `[[BACKUP_PROVIDER]]` | encrypted backups in the EU | encrypted copies [D:dec-backup-policy] |

We run the video relay, the signaling service and our monitoring ourselves, so no other
company receives their data. [D:lb-dec-monitoring-services] [A:ADR-0035]

## 6. Moving data outside the EU

Our servers, storage and backups are in the EU. [D:lb-dec-prod-hosting] [D:dec-backup-policy]
[note: this is the decided set-up; backups are not running yet (index, "Gaps"), so confirm it
before publication.]
Some of the companies above are based elsewhere or may process data elsewhere. Where they
do, the transfer relies on `[the mechanism counsel confirms: index question 4]`.
[P:the mechanism is not known until the agreements are read]

## 7. How long we keep it

Each kind of data has its own limit: for example call failures 90 days, notices 90 days,
server logs under 30 days, chats as described below, and the billing
record 12 months after an account is deleted. The full table is in the retention schedule,
which is published with this notice. [D:lb-dec-retention] [D:dec-retention-new-domains] [D:dec-msg-retention]
[note: `rch-mkt-legal-pages` publishes the schedule, and `lb-privacy-notice-final` brings
it up to date.]

**Messages.** You can unsend your own message within 10 minutes. It is hidden from the people
in the chat at once, with any file it carries. Its words and its file are removed after 30
days, or later if the chat has an open report; until then our staff can see them only if the
chat is reported. [C:backend/kaleem/messaging/services.py]
A deleted file can stay in our storage provider's older versions, and in backups once they
run, for up to 30 days before it is gone for good. Nobody can open it from kaleem in that
time. [C:backend/kaleem/content/services.py] [D:dec-cur-retention] [D:dec-backup-policy] [owed: cur-content-retention]
[note: the expiry of older versions and of the backup copy of files is not built. This
sentence, and the same one below, is published only once it is, or is narrowed.]
A chat, with its messages and files, is deleted 12 months after the latest of
its last message, its creation and the end of the teaching. A report keeps the chat longer:
while it is open, and for 12 months after it is closed. The report itself is deleted 12 months
after it is closed, and a stop on sending 12 months after it ends. [C:backend/kaleem/messaging/services.py] [D:dec-msg-retention]

When you delete your account, your messages are blanked and your files removed. A removed file
can stay in those older versions and backups for up to 30 days, as above; nobody can open it
from kaleem in that time. [D:dec-cur-retention] [D:dec-backup-policy] [owed: cur-content-retention]
A copy of one of your messages inside another person's report stays until that report is
deleted.
[C:backend/kaleem/messaging/personal_data.py] [C:backend/kaleem/messaging/personal_data_reports.py]

**Backups.** Each night we make an encrypted copy of our database, and we delete each copy
within 30 days. What you delete, your account included, can stay in those copies until then. We
use them only to repair the service, and if we ever restore one, we delete again the accounts
that were deleted since it was made. [C:infra/backup/host/backup.sh] [A:ADR-0083] [D:dec-backup-policy]
[note: the job is built and not running yet; it starts when the storage and the owner's keys
exist. Confirm the nightly copy and its deletion on the live server before publication.]

**The leaderboard.** We keep the record of when you asked, joined and left, and which parent
approved, for as long as your account exists, as proof of the choice. It is deleted with your
account. [D:dec-retention-new-domains] [C:backend/kaleem/engagement/personal_data.py]

When you delete your account, your name, email, birthdate and password are removed at once
and the account is left as an empty record, because other people's lessons and reports
refer to it. [D:lb-dec-erasure-semantics] [C:backend/kaleem/identity/personal_data.py]

## 8. Your rights, and how to use them

You may ask to see your data, correct it, delete it, limit or object to how we use it,
take it with you, or withdraw a consent you gave. [P:the GDPR rights, for counsel to confirm and word]

- **See and take your data.** Sign in and download it from your account page: one file with
  everything we hold about you that is yours to have. A person's export does not name
  another person in a shared lesson. [C:backend/kaleem/platform/personal_data.py] [C:backend/kaleem/scheduling/personal_data.py]
  It holds the messages you wrote and the reports you filed, not what others wrote to you,
  and not a report someone else made about you. A file you sent in a message is listed by name;
  the download does not hold the file itself. [C:backend/kaleem/messaging/personal_data.py] [C:backend/kaleem/messaging/personal_data_reports.py]
  It leaves out the notes our staff wrote on a report or on a stop on your sending. [C:backend/kaleem/messaging/personal_data_reports.py]
- **Unsend or report a message** from the chat itself. [C:backend/kaleem/messaging/services.py]
- **Leave the leaderboard** at any time; your made-up name is released. A parent can decline a
  child's request or remove the child. [C:backend/kaleem/engagement/leaderboard.py]
- **Delete your account.** Sign in, choose delete, and enter your password. A subscription
  that is still running must be cancelled first, a teacher with earnings not yet paid
  out cannot delete until they are, and an account cannot be deleted while an open report
  about the person's messages is still being looked at. [C:backend/kaleem/billing/personal_data.py] [C:backend/kaleem/messaging/personal_data_reports.py]
- **Anything else,** or if you cannot sign in, write to `[[PRIVACY_CONTACT]]`. A parent may
  make a request for a child. [P:contact route for rights not offered in the product]
- **Complain** to `[[SUPERVISORY_AUTHORITY]]`. [P:the authority is counsel's to name]

## 9. If you apply to teach

You do not need an account to apply. We collect your name, email, language, a link to a
video, the subjects you would teach, your answers to our questions, and a CV and
certificates if you attach them. [C:backend/kaleem/curriculum/models.py]

Only our staff read an application, to decide whether to invite you to teach, and each read
is logged. [C:backend/kaleem/curriculum/applications.py] [A:ADR-0069] The basis is steps at
your request before a contract. [P:proposed, index question 3]

We keep a rejected application for 6 months after the decision and one still waiting for
12 months after you sent it, then delete it with its files. If we accept you, it becomes
part of your teacher account. [C:backend/kaleem/curriculum/applications.py]

The form is guarded by a check from Cloudflare (Turnstile). [C:dashboard/src/features/teacher-application/components/CaptchaWidget.tsx]
To see, correct or delete your application, write to `[[PRIVACY_CONTACT]]`; staff can delete
it on request. [C:backend/kaleem/curriculum/applications.py]

## 10. Children

kaleem teaches children. A parent can create an account for a child and link to it, and
sees the child's schedule, lesson reports, points, level, streak and badges. A parent can
also rate the child's lessons. [C:backend/kaleem/identity/models.py] [C:backend/kaleem/assessment/services.py] [C:backend/kaleem/engagement/api/views.py]
[note: this lasts as long as the link does, with no change when the child turns 18: counsel
question 9. Chat differs: see below.]

**A child's messages.** A student under 18 can write in a chat only once a parent is linked to
their account. A linked parent can read all of the child's chats with teachers, earlier
messages included, and still after the lessons have ended, until the chat is deleted. The
parent cannot write in them, and the chat tells the child and the teacher that a parent can
read it. In a group, the other members see the child's full name and messages, and so do the
parents of members under 18. A student under 18 can send a PDF in a one-to-one chat but not
a photo. A teacher or a parent can send a photo. [C:backend/kaleem/messaging/policy.py] [C:dashboard/src/features/messaging/components/ParentVisibleNotice.tsx] [D:dec-safeguarding-under-18]

**When a parent's reading ends.** For an account with a birthdate, it ends on the 18th
birthday, earlier messages included. A parent gives the
child's birthdate when adding the child. If an older account has none, we ask the parent for
it, and until they give it the account counts as under 18 and the reading does not end by
itself. A parent can set the date once; after that, ask us to correct it.
[C:backend/kaleem/messaging/policy.py] [C:backend/kaleem/identity/services.py]
[note: counsel questions 9 and 12.]

**The leaderboard and children.** A student under 18 joins only by asking, and then only with
the approval of a linked parent, given in the product. A child with no linked parent cannot
join. The approval stops counting if that parent's link ends. The parent can decline or remove
the child at any time. Whether approval is needed is decided when the student asks, so nothing
is asked again at 18. [C:backend/kaleem/engagement/leaderboard.py]

**No minimum age.** Today a person of any age can register themselves. We have not set a
minimum age. [D:rch-d-minors] [C:backend/kaleem/identity/api/serializers.py]
[note: the paragraph counsel approves for this goes here (index question 1). The owner's
decision was no age gate; the law's age of digital consent runs from 13 to 16 by country.
This section cannot be published until counsel has settled the wording.]

A parent can ask us at any time to show, correct or delete a child's data. [P:for counsel to confirm]

## 11. Cookies and what stays on your device

We use a sign-in cookie, a security cookie and a few settings in your browser, and no
analytics or advertising cookies. The app can keep your next two weeks of lessons on your
device so it opens without a connection; it is deleted when you sign out. The cookie notice
lists each one. [D:dec-cookies] [A:ADR-0065]

## 12. Changes

We will say here when this notice changes, with the date, and tell you if a change matters
to you. [P:drafting only; counsel to settle]
