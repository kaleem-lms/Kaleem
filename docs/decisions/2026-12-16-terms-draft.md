---
title: Terms of use (draft)
status: draft
date: 2026-12-16
decided-by: drafted by an agent under dec-legal-texts; counsel approves, the owner commits
supersedes: null
superseded-by: null
---

> **Draft, not legal advice, pending counsel review.** Not approved and not published.
> Text in `[[DOUBLE_BRACKETS]]` is a placeholder; text in `[single brackets]` is a note to
> the reader and is not part of the document.

[note: placeholders and the tag key are in `2026-12-16-legal-drafts-index.md`. Wherever the
product does something, the sentence says what and names its source. Wording that only
proposes a rule is tagged `[P:]` and is counsel's to settle. Prices are never written
here: the terms point at the pricing page. Three consumer-law points are left as questions
for counsel, not answered (index question 8): the withdrawal right, tax-inclusive display
and the licence over uploaded content. `rch-mkt-legal-pages` publishes these, and
`rch-legal-terms-acceptance` will store which version a person accepted.]

# Terms of use

In force from `[[EFFECTIVE_DATE]]`. [P:set at publication]

## 1. Who we are

kaleem is a service of `[[ENTITY_NAME]]`, of `[[ENTITY_ADDRESS]]`, in `[[ENTITY_COUNTRY]]`
("we"). You agree to these terms by creating an account or using the service. How we use
your data is in the privacy notice. [D:lb-dec-legal-entity] [P:acceptance mechanics are `rch-legal-terms-acceptance`]

## 2. Accounts

- You give true details and keep your sign-in private. You must confirm your email address
  before you can use the account. [C:backend/config/settings/base.py]
- A parent may create an account for a child and link it to their own, and a parent pays
  for a child's lessons. [C:backend/kaleem/identity/models.py]
- Today a person of any age can register themselves. [D:rch-d-minors] [C:backend/kaleem/identity/api/serializers.py]
  [note: the age wording counsel approves (index question 1) goes here, and in the children's
  section of the privacy notice.]
- One person has one account, and an account may hold more than one role, for example a
  parent who also teaches. [C:backend/kaleem/identity/models.py]
- You are responsible for what happens under your account. [P:standard term]

## 3. The service

- kaleem is where students and teachers have live lessons in Quran, Tafsir and Arabic by
  video, and where families see schedules, reports and a student's progress.
  [C:backend/kaleem/scheduling/models.py] [C:backend/kaleem/assessment/services.py] [C:backend/kaleem/engagement/api/views.py]
- A student is matched with a teacher by availability and subject. A request waits until a
  teacher is free and accepts, so we cannot promise a match by a given date.
  [C:backend/kaleem/scheduling/matching.py] [P:no promise of timing is made, by design]
- A lesson happens in kaleem's own video room in your browser. We do not record lessons.
  [A:ADR-0034] [C:backend/signaling/app.py]
- After a lesson is held, the student or a linked parent may rate it, within seven days of its
  start. A family has one rating for each lesson, and the last one saved replaces the one
  before. [C:backend/kaleem/assessment/services.py] [C:backend/kaleem/scheduling/services.py]
- Our staff may hide a rating or correct a lesson report. A corrected report says so.
  [C:backend/kaleem/assessment/services.py] [C:dashboard/src/features/assessment/components/ReportDetail.tsx]
- Points, levels, streaks and badges mark lessons held, course lessons done and weeks in a
  row. [C:backend/kaleem/engagement/badges.py] They have no money value. [P:proposed term]
- There is no free trial lesson. [D:D-trl-exists]
- We may change, pause or end part of the service, and will say so where it matters to you.
  [P:standard term]

## 4. Subscriptions and payment

- A subscription is monthly and is taken through our payment provider, Stripe, on its page.
  We never see your card number. [C:backend/kaleem/billing/providers/stripe_provider.py]
- There is an individual plan and a family plan, each with a number of lessons per billing
  cycle. The plans and their prices are on the pricing page, not here.
  [C:backend/kaleem/billing/models.py]
- A subscription renews each month until you cancel it. [P:standard term; the renewal is the provider's]
- If a payment fails we tell you and the provider tries again; if it still cannot be taken,
  lessons stop until the payment is made or the subscription is cancelled.
  [C:backend/kaleem/billing/models.py]
  [note: the length of the retry period is a product setting; the owner states it here
  before publication.]
- `[consumer terms: price display including tax and the withdrawal right are for counsel; index question 8]` [P:left open on purpose]

## 5. Booking, cancelling and rebooking

- A lesson uses one of the lessons in your cycle. [C:backend/kaleem/scheduling/booking.py]
- A student or parent may cancel a lesson at least 24 hours before it starts and the lesson
  goes back to the cycle. Inside 24 hours the lesson still counts against it, and the teacher
  is still paid for it. [C:backend/kaleem/scheduling/booking.py]
- If the teacher cancels, the lesson goes back to the cycle however late. [C:backend/kaleem/scheduling/booking.py]
- When staff end a teaching arrangement, the lessons it held go back to the cycle.
  [C:backend/kaleem/scheduling/booking.py]
- A cancelled lesson can be booked again at another time. [C:backend/kaleem/scheduling/services.py]

## 6. When a teacher does not come

A family can report a lesson the teacher missed. Our staff decide the report. If it is
upheld, the family gets a credit lesson or the lesson is booked again, and the teacher's
pay for it is reversed. [C:backend/kaleem/scheduling/models.py] [C:backend/kaleem/billing/models.py]

## 7. Cancelling your subscription

- You can cancel through the provider's customer portal. Your access then continues until
  the end of the period you have paid for, and you can resume before it ends. [D:lb-dec-paid-through]
  [C:backend/kaleem/billing/providers/stripe_provider.py]
- A subscription that is still running blocks account deletion until it is cancelled.
  [C:backend/kaleem/billing/personal_data.py]
- `[refunds and the withdrawal right: for counsel; index question 8]` [P:left open on purpose]

## 8. Using lessons and the service

[note: the rules below are proposals for counsel; only the last one, on reports and
suspension, describes a control that exists.]

- Be on time and be respectful. Do not harass, threaten or discriminate against anyone.
  [P:conduct rule]
- Do not record a lesson, or share a link or a code that lets another person into one.
  [P:proposed rule; kaleem itself does not record]
- A parent is responsible for a young child's use of the service and the child's presence
  at a lesson. [P:proposed rule; for counsel with question 1]
- Do not misuse the service: no scraping, no attempts to get at other people's accounts or
  data, no uploading of unlawful or harmful content. [P:conduct rule]
- Tell us about a concern with a message or a chat through the report control. Our staff can
  stop a person from sending messages, for a time or until we lift it. [C:backend/kaleem/messaging/services.py] [C:backend/kaleem/messaging/policy.py]

## 9. Your content

- You own what you upload. Files are kept privately and shown only to the people they are
  shared with. [A:ADR-0062] [C:backend/kaleem/content/services.py]
- `[the licence kaleem takes over uploaded content, if any: for counsel; index question 8]` [P:left open on purpose]
- We may remove a file that breaks these terms or the law. [P:standard term]
- When a teacher stops teaching a student, the student keeps the lessons and files they were
  given, as they were that day; the teacher's later changes and deletions do not reach those
  copies. Erasing the teacher's account removes them. [A:ADR-0083]
- A teacher keeps ownership of what they upload and share. [D:dec-cur-copyright]
- Before uploading a file, a teacher confirms this wording, version `2026-12-draft-1`: "I have the
  right to share these files, and kaleem may show them to my students and their parents." with
  "You keep ownership. If a file is reported, kaleem staff may open it. We may remove a file that
  breaks our rules, and we will tell you why." We record which version was confirmed for each
  file. A link is not uploaded and has no confirmation. [C:dashboard/src/locales/en/resources.json]
  [C:backend/kaleem/content/policy.py] (index question 18)
- A student, or a linked parent, can report a resource they were given. Our staff can then
  remove it for everyone and can restore it. The teacher is told why it was removed, and is not
  told that anyone reported it. [C:backend/kaleem/content/moderation.py]

## 10. Teachers

- A teacher teaches under an agreement of their own, which is outside these terms.
  [P:the teacher's engagement contract is out of scope for this set]
- A teacher is paid monthly for lessons given, or late-cancelled by the family, at the rate
  set for them; staff prepare, approve and mark each month's payout. [C:backend/kaleem/billing/models.py]

## 11. Ending your account

- You may delete your account at any time from your account page. Deleting it removes your
  name, email and birthdate at once and leaves an empty record, because other people's
  lessons and reports refer to it. [D:lb-dec-erasure-semantics] [C:backend/kaleem/identity/personal_data.py]
- We may suspend or close an account that breaks these terms. [P:standard term]
- Deletion is refused while a subscription is running, for a teacher while earnings are
  unpaid, and while an open report about the person's messages is still being looked at.
  [C:backend/kaleem/billing/personal_data.py] [C:backend/kaleem/messaging/personal_data_reports.py]

## 12. Our responsibility

[note: counsel writes this section for the law that applies. No limit of liability and no
disclaimer is proposed here, because the right ones depend on `[[GOVERNING_LAW]]`.]

- The service is provided with reasonable care, and we cannot promise it will always be
  available. [P:to be settled with counsel]

## 13. Changes to these terms

We may change these terms. We will tell you before a change that matters takes effect, and
the date of each version is shown. [P:standard term]

## 14. The law that applies

These terms are governed by `[[GOVERNING_LAW]]`. [P:set by the owner with counsel]

## 15. Contact

Write to `[[PRIVACY_CONTACT]]` for anything about your data and to the support contact on
our site for anything else. [D:D-ntf-support-contact]
