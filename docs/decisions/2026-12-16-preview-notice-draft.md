---
title: Preview notice for families (draft)
status: draft
date: 2026-12-16
decided-by: drafted by an agent under dec-legal-texts and dec-preview-mode; counsel approves, the owner commits
supersedes: null
superseded-by: null
---

> **Draft, not legal advice, pending counsel review.** Not approved and not published.
> Text in `[[DOUBLE_BRACKETS]]` is a placeholder; text in `[single brackets]` is a note to
> the reader and is not part of the document.

[note: one page for the few families who try kaleem before it opens, in `prv-preview-mode`.
It does not replace the privacy notice, which also applies. Placeholders and the tag key are
in `2026-12-16-legal-drafts-index.md`. The preview does not start until counsel has
approved this page and a parent has agreed to it.]

# Trying kaleem before it opens

## What this is

Before kaleem opens to everyone, a small group of parents and teachers uses a test copy of
it for two to four weeks, and one real teacher files a real report. You are one of them.
[D:dec-preview-mode]

The test copy is the same software we will run for everyone, on its own address and its own
database, not on the live site. [C:infra/.env.production.example]

## What may go wrong

It is unfinished. A page may break, an email may not arrive, a lesson may need to be set up
again, and we may reset the copy between sessions. Please do not rely on it for a lesson you
cannot do without. [P:proposed wording for the owner to confirm against the plan for the preview]

## What we keep about you

The same things the privacy notice describes for a family and a lesson: the account and
family details you enter, the lessons you book, the live lesson itself (which we do not
record), the teacher's report, any rating you give, and your child's points and badges. Also
the messages and any file sent in chat, any report about them, and, if your child asks to join
the leaderboard and you approve, the made-up name and the record of your approval.
[C:backend/kaleem/identity/models.py] [C:backend/kaleem/scheduling/models.py] [A:ADR-0034] [C:backend/kaleem/assessment/models.py] [C:backend/kaleem/engagement/models.py] [C:backend/kaleem/messaging/models.py]

[note: the owner states here whether the preview takes real payments, and whether it sends
real email. Neither is assumed by this draft.]

## Who sees it

Our staff, who run the preview; your child's teacher; and, for a child, you. We keep a log of
when staff open your data in our staff pages. If you rate a lesson, the teacher does not see
your comment, only an average once three students have rated them. The companies that run the software are the ones in
the privacy notice, and no analytics or advertising tool is used. [A:ADR-0069] [D:dec-cookies] [C:backend/kaleem/assessment/services.py]

Messages and files are seen by the people in the chat. You can read your child's chats with
teachers, and your child is told. In a group, the other members and the parents of members
under 18 see your child's name and messages. Our staff read a chat only while it has an open
report, and each read is logged. If your child joins the leaderboard, its other members see a
made-up name, a place and that month's lesson points. [C:backend/kaleem/messaging/policy.py] [C:backend/kaleem/messaging/services.py] [C:backend/kaleem/engagement/leaderboard.py]
[note: the log does not cover every staff view yet (index, "Gaps").]

## How long we keep it

We use what you give us for the preview only. When the preview ends we delete the preview
accounts, unless you ask to carry yours into the opening. [P:proposed; the owner confirms the period]

## How to leave

You can stop at any time and it will not affect your place at the opening. [P:proposed]

- **Delete your account** yourself: sign in, choose delete and enter your password. Your
  name, email, birthdate and password are removed at once. A subscription that is still
  running must be cancelled first, and an account cannot be deleted while an open report
  about the person's messages is still being looked at. [C:backend/kaleem/identity/personal_data.py] [C:backend/kaleem/billing/personal_data.py] [C:backend/kaleem/messaging/personal_data_reports.py]
- **Download your data** from your account page first if you want a copy. [C:backend/kaleem/platform/personal_data.py]
- **Ask us** at `[[PRIVACY_CONTACT]]`, and we will do it for you. [P:contact route]

## Your child

You are asked to agree for your child. A child needs very little: a parent
can create the child's account, link it to theirs, and follow the child's schedule,
reports and progress. [C:backend/kaleem/identity/models.py] [C:backend/kaleem/assessment/services.py] [C:backend/kaleem/engagement/api/views.py]
[note: the age position (index question 1) applies to the preview too. If counsel wants a
different wording for children, it goes in this section.]

## The parent's agreement

[note: the statement the parent agrees to. How it is recorded (a signed page, an email, a
tick) is the owner's, since the product does not store consent yet.]

> I am the parent or guardian of the child named here. I have read this page and the privacy
> notice. I agree that my child and I take part in the kaleem preview, and that the
> information described here is used for it. I know I can stop at any time and ask for it
> to be deleted.
>
> Name of the parent or guardian: ____________   Child's first name: ____________
> Date: ____________   `[[ENTITY_NAME]]` is the controller.
> [P:proposed wording, counsel to settle; also whether consent is the right basis for the preview]
