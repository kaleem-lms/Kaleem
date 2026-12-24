---
title: Legal drafts, index and questions for counsel
status: draft
date: 2026-12-16
decided-by: drafted by an agent under dec-legal-texts (agent drafts, counsel approves, owner commits); nothing here is decided until counsel has approved it
supersedes: null
superseded-by: null
---

> **Draft, not legal advice, pending counsel review.** Not approved and not published.
> Text in `[[DOUBLE_BRACKETS]]` is a placeholder; text in `[single brackets]` is a note to
> the reader and is not part of the document.

This is the index of the nine legal drafts of unit `lb-gdpr-governance-docs`. It holds
what the others share: the placeholders, the tag key, the questions for counsel, and the
gaps.

## What is in the set

| File | Holds | Read by |
| --- | --- | --- |
| `2026-12-16-legal-drafts-index.md` | this file | owner, counsel |
| `2026-12-16-ropa-draft.md` | the record of processing activities (GDPR Art. 30) | counsel |
| `2026-12-16-retention-schedule-draft.md` | how long each data set is kept, and what enforces it | `lb-privacy-notice-final`, the purge units |
| `2026-12-16-privacy-notice-draft.md` | the privacy notice, with a children's section and a teacher-applicants section | `rch-mkt-legal-pages` |
| `2026-12-16-preview-notice-draft.md` | a one-page notice for the families in the staging preview | `prv-preview-mode` |
| `2026-12-16-cookie-notice-draft.md` | every cookie and device store | `rch-mkt-legal-pages` |
| `2026-12-16-dpia-draft.md` | the screening (Part 1), the assessment of the core product (Part 2) and of chat and the leaderboard (Part 3) | counsel |
| `2026-12-16-processors-draft.md` | each processor, what it sees, DPA status | owner (signs the DPAs) |
| `2026-12-16-terms-draft.md` | the terms of use | `rch-mkt-legal-pages`, `rch-legal-terms-acceptance` |

## Status

None of these is final. Nothing ships to production, or to the marketing site, until the
placeholders below are filled (`hg-legal-entity`) and counsel has reviewed the set
(`hg-counsel-review`). `rch-mkt-legal-pages` publishes, after both. English only: Arabic is
written with counsel in `rch-mkt-legal-pages` (`hg-arabic-review`, deferred).

## Sources read

Each factual sentence in a draft names its source (see the tag key). The sources were read
at these trunk commits on 2026-12-22; the set describes the product at that point, and
`lb-privacy-notice-final` reconciles it once every purge unit has landed.

| Repo | Commit read |
| --- | --- |
| `backend` | `9c729bfef2eb` |
| `dashboard` | `2f909d3dbe96` |
| `marketing` | `5590c2dfb641` |
| `infra` | `296d1ecdb3a2` |

The chat, leaderboard and real-time text added on 2026-12-22 by unit `msg-privacy-docs` was
read at `backend` 4512be291f77, `dashboard` 9cfdf82177dd and `infra` 3f0ea674e1f1, and its
tags resolve there. Since the commits in the table, the change to those three repositories
that touches this text is the real-time chat signal.

The resource rights, report and takedown text added on 2026-12-23 by unit
`cur-content-moderation` was written against that unit's `backend` and `dashboard` branches;
its tags resolve once the unit lands. Its follow-up, `cur-content-moderation-followup` (a
report is kept while its resource stays removed, and the purge runs nightly), changed the
retention text against its own `backend` branch; those tags resolve once it lands.

The error-report text added on 2026-12-24 by unit `lb-error-tracking` was written against that
unit's `backend`, `dashboard` and `infra` branches; its tags resolve once the unit lands.

## Placeholders

One token per unknown, defined once, here. The drafts use the token and never a guess. The
owner answered `hg-legal-entity` on 2026-12-16 with "use placeholders"; the entity is the
existing Stripe entity.

| Token | Meaning | Supplied by |
| --- | --- | --- |
| `[[ENTITY_NAME]]` | Legal name of the controller and merchant | owner (`hg-legal-entity`) |
| `[[ENTITY_ADDRESS]]` | Registered address | owner |
| `[[ENTITY_COUNTRY]]` | Country of establishment | owner |
| `[[GOVERNING_LAW]]` | Law and courts of the terms | owner, with counsel |
| `[[PRIVACY_CONTACT]]` | Where a data-protection request goes | owner |
| `[[SUPERVISORY_AUTHORITY]]` | Lead or competent authority for complaints | counsel |
| `[[HOSTING_PROVIDER]]` | The EU VPS provider (`lb-dec-prod-hosting`); not named in code | owner |
| `[[BACKUP_PROVIDER]]` | The offsite backup provider (`dec-backup-policy`); not named in code | owner |
| `[[EARNINGS_RETENTION_PERIOD]]` | Statutory period for earnings and payouts | accountant (`dec-retention-new-domains`) |
| `[[EFFECTIVE_DATE]]` | Date a published version takes effect | owner, at publication |

Prices are never written into a draft; the terms point at the pricing page.

## Tag key

A draft is checked against the code and the decisions, sentence by sentence. Every factual
sentence, table row or list item carries one or more tags saying where it came from. A
sentence with no source is cut, not published. The tags are removed at publication.

| Tag | Means |
| --- | --- |
| `[C:<repo>/<path>]` | the code at the trunk commit above; the path exists there |
| `[D:<id>]` | a decision (the v1 kickoff sheet, `docs/decisions/2026-10-17-v1-kickoff-decisions.md`, or a resolved programme decision) |
| `[A:ADR-NNNN]` | an architecture decision record in `docs/adr/` |
| `[P:<why>]` | proposed wording or a proposed basis that states no fact about the system; counsel settles it |
| `[owed: <unit>]` | a section or a control that a named later unit supplies |

## Questions for counsel

1. **No minimum age** (`rch-d-minors`). Registration refuses only a future birthdate or one
   more than 120 years back, so a person of any age can open a student or a parent account.
   The owner's kickoff decision was no gate, with the point to go to counsel. GDPR Art. 8
   (age of digital consent, 13 to 16 by member state) and COPPA (under 13, US) may bear on it. What wording does counsel approve for the children's
   section, and is a gate needed before launch?
2. **Religious belief (Art. 9).** Students enrol in Quran, Tafsir and Arabic lessons, and
   the account records the subjects they want. Does that reveal religious belief, and if it
   does, what is the Art. 9(2) condition for processing it, and how is it given for a child?
   Messages and photos sent in chat are free input and may also reveal belief, health or
   family matters: does that change the answer?
3. **Lawful basis per row.** Every basis in the record of processing is marked "proposed".
   Which stand, and where a minor is involved, when is the parent's consent the basis and
   when is it the parent's contract?
4. **Transfers** to Stripe, AWS and Cloudflare: the mechanism (adequacy, standard
   contractual clauses) and the wording, once the owner has the DPAs.
5. **Moderation retention.** Reports and their text snapshots are kept 12 months after
   resolution, a reported chat is held back from the messaging purge for as long, and an
   account cannot be erased while an open report names it as the reported person
   (`ISSUES.md`). Does counsel accept each, or should the report be kept and only the notes
   blanked?
6. **ePrivacy.** Is the language cookie (set only when a visitor picks a language) and the
   session and CSRF cookies "strictly necessary" with no notice beyond the cookie notice?
   Does Cloudflare Turnstile, used on the teacher-application form only, store anything on
   the visitor's device that needs one?
7. **DPO and representative.** Is a data-protection officer or an Art. 27 representative
   needed, given `[[ENTITY_COUNTRY]]` and the processing of children's data and live video?
8. **Consumer terms.** The 14-day withdrawal right and how it meets a subscription that
   starts at once, tax-inclusive price display, and the licence kaleem takes over
   uploaded content.
9. **A parent's view after 18.** A linked parent sees a student's lesson reports, points,
   level, streak and badges, and may rate the lessons, for as long as the link exists. At 18
   the parent stops managing the student's sign-in and the student can end the link
   themselves; nothing else changes by itself. Should that access stop, or need the student's
   agreement, at that age?
10. **What a rated person may see.** A teacher may rate a student. No page
    shows that rating to the family; the student's export gives the stars and date but not that
    any comment is left out. In the same way a teacher's export gives the stars families gave,
    without the comments or who gave them. Is that enough for the right of access (Art. 15),
    must the family be told that a teacher may rate a child, and is there a basis for it?
11. **Staff changes.** When staff hide a rating or correct a report, the reason, and the
    report's earlier text, are kept as long as the rating or report. That can be longer than
    the 12 months a rating comment is kept. Neither the family nor the teacher is told that a
    rating was hidden; the person who gave it finds the change in their export. Does counsel
    accept each?
12. **A parent reading a child's chat.** A linked parent reads the chats of a student under
    18. What is the basis, and does the child's own privacy limit it by age? A parent
    gives a child's birthdate when adding the child, and a parent of a child added before that
    is asked for it. [C:backend/kaleem/identity/api/serializers.py]
    An account that still has no birthdate counts as under 18, so a parent's access to its
    chats has no automatic end until the date is given: is one needed? (Extends question 9.)
13. **Groups.** A linked parent of one member under 18 reads every member's messages in the
    group and sees the members' full names. Is that proportionate, and what must the other
    families be told?
14. **The reported person.** They are not told of a report, it is left out of their export,
    and the refusal to erase their account gives no reason in the product. Is each allowed,
    and for how long? (Extends question 5.) Staff's notes on a report or a suspension are also
    left out of the export, which does not say so. Is that enough for the right of access?
15. **Harm to a child.** When a report shows possible harm to a child, is there a duty to
    tell an authority, and does the evidence need keeping longer than 12 months?
16. **Online-safety rules.** Do any apply to chat and photo sharing that includes children,
    in the countries served?
17. **Leaderboard consent.** Is consent the right basis for the leaderboard, is a parent's
    approval given in the product enough proof of it, must the student agree again at 18,
    and may ended memberships be kept as that proof for the account's lifetime?

18. **Resource rights and takedown.** Is the confirmation a teacher gives before uploading a
    sufficient licence and warranty? Is a tick covering one visit's files enough proof, and
    which language's text prevails? Do notice-and-action rules, such as the EU Digital
    Services Act, apply, and do they require telling the reporter the outcome, a formal
    statement of reasons, or an appeal route?
19. **A reported teacher.** They are told of a removal but not of a report, reports are left
    out of their export (as is a file they deleted while it was reported), and account deletion
    is refused without a reason while one is open. Is each allowed here? (Extends question
    14.)

## Gaps found while drafting

These are facts the drafts cannot yet state as controls; most are already public in
`ISSUES.md` or are units owed in the programme, and none is a code change here (D10).

- The upload purge and the offsite-copy expiry are owed by `cur-content-retention`.
- The nightly backup is built and not running: it waits on storage and the owner's keys
  (`dec-backup-policy`, ADR-0083). Copies are deleted after 28 days, inside the 30 promised.
- The staff-read log (ADR-0069) does not cover every staff view of personal data yet, and the
  separate admin site records changes, not reads. The drafts do not claim that every read is
  logged.
- The real-time chat signal is built and not switched on. The drafts say so, and the text is
  read again when it is switched on. [A:ADR-0050]
- A child a parent added before 2026-12-23 may have no birthdate. The parent is asked for it on
  each visit, and the account counts as under 18 until it is given.
  [C:backend/kaleem/identity/services.py]
- The error tracker is not set up yet: it needs the monitoring host and its values. Until then
  no error report leaves the applications. Once set up, a report is built from an allowlist and
  holds no name, address, id or message text. [A:ADR-0006]

## Committing is not approving

On 2026-12-22 the owner approved committing these drafts to this public repository, as
drafts. That is not approval of what they say: the banner stays on every file until counsel
has approved it and the placeholders are filled. Nothing here is published on the site.
