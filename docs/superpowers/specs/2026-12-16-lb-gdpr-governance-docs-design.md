---
name: lb-gdpr-governance-docs
phase: v1 (wave 1, legal stream)
modules: [docs/decisions]
status: approved
created: 2026-12-16
closed: null
---

## Goal

ADR-0023 deferred the operational GDPR artefacts "until the product is closer to public
launch". It is now: accounts, billing, lessons, video, reports, uploads, chat,
notifications, engagement and teacher applications are all on `main`, and several units
merged with their privacy text owed (`ISSUES.md`, *Blocks launch*). This unit drafts the
governance set those units and the launch need:

1. a record of processing activities (RoPA, GDPR Art. 30);
2. the retention schedule, compiled from the kickoff retention answers;
3. the privacy notice, with a children's section and a teacher-applicants section;
4. a short preview notice for the families in `prv-preview-mode`;
5. a cookie and device-storage notice (`dec-cookies` = None);
6. a DPIA: the Art. 35 screening, then the assessment of the core product;
7. the processor (vendor) and DPA list;
8. the terms of use.

Decisions it follows: `dec-legal-texts` (agent drafts, counsel approves, owner commits),
`dec-cookies`, `rch-d-minors` (no gate, goes to counsel), `lb-dec-legal-entity`,
`lb-dec-retention`, `dec-retention-new-domains`, `asm-d-retention`, `dec-cur-retention`,
`dec-msg-retention`, `lb-dec-erasure-semantics`, `dec-backup-policy`,
`lb-dec-monitoring-services` (self-hosted, so no vendor), `lb-dec-prod-hosting`,
`dec-cur-storage-provider`, `D-trl-exists` (trials cut, so the trial-request retention line
is moot), `D-ntf-support-contact`, `rch-d-security-disclosure`, `dec-spec-approval`.

## Status every document carries

Each draft opens with this banner, visible, above everything else:

> **Draft, not legal advice, pending counsel review.** Not approved and not published.
> Text in `[[DOUBLE_BRACKETS]]` is a placeholder; text in `[single brackets]` is a note to
> the reader and is not part of the document.

No draft is ever presented as final. Nothing here ships to production, or to the marketing
site, until the placeholders are filled (`hg-legal-entity`) and counsel has reviewed the set
(`hg-counsel-review`). `rch-mkt-legal-pages` publishes, after both.

## Placeholders: one definition

The owner answered `hg-legal-entity` on 2026-12-16: use placeholders. The entity is the
existing Stripe entity (`lb-dec-legal-entity`), but its name, country, governing law and
privacy contact are not known yet. Every unknown is one token, defined once, in the index
file (below), with who supplies it. The drafts use the token and never a guess.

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

A new token needs a row in the index; a check in the test plan fails on an undefined one.
Prices are never written into the drafts (no figures in public docs): the terms point at
the pricing page.

## Deliverables

All under `docs/decisions/`, English only, **written but not committed** by this unit
(`hg-owner-commit`, the `docs/decisions/README.md` rule, and the
`2026-10-18-accessibility-statement-draft.md` precedent):

| File | Holds | Read by |
| --- | --- | --- |
| `2026-12-16-legal-drafts-index.md` | status, the placeholder table, the tag key, the consolidated questions for counsel, how to commit | owner, counsel |
| `2026-12-16-ropa-draft.md` | one row per processing activity: purpose, data subjects, data categories, proposed lawful basis, recipients, transfers, retention (pointing at the schedule), security measures (control-level) | counsel; `msg-privacy-docs` |
| `2026-12-16-retention-schedule-draft.md` | the table below, one row per data set | `lb-privacy-notice-final`, purge units |
| `2026-12-16-privacy-notice-draft.md` | who we are, what we collect and why, bases, recipients, transfers, retention, rights and how to use them, children, teacher applicants, complaints | `rch-mkt-legal-pages` |
| `2026-12-16-preview-notice-draft.md` | one page for preview families: staging, who sees what, how long, how to leave, parent's consent statement | `prv-preview-mode` |
| `2026-12-16-cookie-notice-draft.md` | every cookie and device store, with purpose and lifetime | `rch-mkt-legal-pages` |
| `2026-12-16-dpia-draft.md` | Part 1 screening; Part 2 assessment of the core product, its risks stated with their controls | counsel; `msg-privacy-docs` extends it |
| `2026-12-16-processors-draft.md` | each processor: service, data it sees, region, transfer mechanism to confirm, DPA status | owner (signs DPAs) |
| `2026-12-16-terms-draft.md` | terms of use: accounts and minors, subscriptions, cancellation and refunds, lesson rules, conduct, uploaded content and its licence, liability, termination, law | `rch-mkt-legal-pages`, `rch-legal-terms-acceptance` |

The `docs/decisions/README.md` index lines are added in the working tree too, uncommitted,
so the owner's single commit carries both.

**Traceability.** Following the accessibility-statement precedent, every factual sentence
carries a tag: `[C:<repo>/<path>]` for code at the trunk, `[D:<decision-id>]` for a
decision, `[A:ADR-NNNN]` for an ADR. A sentence with no source is cut, not published. Tags
are removed at publication (`rch-mkt-legal-pages`).

## What the drafts must say, grounded in the code

Read at `backend` 71a393e, `dashboard` bbcb0ac, `marketing` 5995704, `infra` 296d1ec. The
build re-reads each source on the day it drafts and records the SHAs in the index.

**Data subjects.** Students (any age: registration refuses only a future birthdate or one
more than 120 years back, `identity/api/serializers.py` `validate_birthdate`), parents,
teachers, teacher applicants with no account (`curriculum.TeacherApplication`), staff, and
marketing-site visitors.

**Processing activities.** One RoPA row per activity, and together they cover every
`kaleem.*` model except the seven in `NOT_PERSONAL`
(`backend/tests/test_personal_data_hooks_cover_every_model.py`), plus Django sessions, the
admin log, allauth email addresses, server logs and backups. Activities: accounts and
family links; locale and time zone; matching and assignment; scheduling, booking,
cancellation and rebooking; live lessons (peer-to-peer WebRTC via the self-hosted signaling
service and TURN relay, `A:ADR-0034`, `A:ADR-0035`; the build confirms there is no
recording); call diagnostics; session reports and ratings; curriculum assignment and
completion; uploads and resources (`A:ADR-0062`); profile photos; messaging and moderation
(row present, detail in `msg-privacy-docs`); notifications and email; engagement points,
streaks and leaderboards (row present, detail in `msg-privacy-docs`); billing and
subscriptions; teacher earnings and payouts; teacher absence reports and session credits;
teacher applications (closes the notice half of the `ISSUES.md` entry); staff reads
(`A:ADR-0069`); the domain event log (`A:ADR-0063`); export and erasure
(`A:ADR-0048`, anonymize in place); security and service logs (`A:ADR-0053`,
`A:ADR-0068`); backups.

**Retention schedule.** Compiled from the decisions; the "enforced by" column is what the
build verifies on the day, and anything not yet enforced names the unit that owes it.

| Data | Kept for | Decision | Enforced by (origin/main 71a393e) |
| --- | --- | --- | --- |
| Account and profiles after deletion | anonymized in place at once; empty anchor rows stay | `lb-dec-erasure-semantics` | identity erase hook |
| Billing customer, subscriptions, incidents, provider customer | 12 months after deletion | `lb-dec-retention` | `billing/retention.py` `RETENTION`, `purge_erased_customers` |
| Earnings and payouts | `[[EARNINGS_RETENTION_PERIOD]]` | `dec-retention-new-domains` | none; kept, protected by foreign keys |
| Login sessions | until expiry | `lb-dec-retention` | `identity.tasks.apply_retention` |
| Admin action log | 30 days | `lb-dec-retention` | `identity/retention.py` |
| Server and container logs | under 30 days | `lb-dec-retention` | journald 28 days, `A:ADR-0068` |
| Call diagnostics | 90 days | `lb-dec-retention` | `scheduling/diagnostics.py` |
| Domain event log | 90 days | `A:ADR-0063` | `platform/events.py` |
| Notification log | 90 days | `dec-retention-new-domains` | `notifications/retention.py` |
| Staff-read audit log | 12 months | `A:ADR-0069` | `platform/staff_reads.py` |
| Session reports | lesson lifetime | `asm-d-retention` | erase hook |
| Rating comments | 12 months | `asm-d-retention` | `assessment` `RATING_RETENTION`; beat entry owed by `asm-ratings` |
| Chats | 12 months after the teaching link ends | `dec-msg-retention` | `purge_expired_chats` |
| Unsent message text | 30 days | msg-moderation | `blank_unsent_messages` |
| Moderation reports, suspensions | 12 months after they end | msg-moderation | `purge_moderation_records` |
| Uploads | hidden, purged at 30 days; photos off the live bucket at once; versions and offsite copies within 30 days | `dec-cur-retention` | owed by `cur-content-retention` |
| Teacher applications | rejected: 6 months after decision; pending: 12 months after submission | adm-teacher-application | `curriculum/applications.py` |
| Engagement points, streaks | account lifetime | `dec-retention-new-domains` | erase hook |
| Analytics caches | 24 hours or less | `dec-retention-new-domains` | the build confirms the cache lifetimes |
| Backups | 30-day rolling | `dec-backup-policy` | owed by the backup units |
| Trial requests | not collected | `D-trl-exists` | n/a |

**Cookies and device storage.** API: the session and CSRF cookies, names set per
environment (`config/settings/base.py`, `A:ADR-0019`). Marketing: `kaleem_locale`, set only
when a visitor picks a language (`marketing/src/lib/locale.ts`). Dashboard browser storage:
`kaleem-theme`, `kaleem-locale`, the call's device and layout choices, and the service
worker's caches including the offline copy of the schedule, deleted on sign-out
(`A:ADR-0065`). Fonts are self-hosted (`@fontsource`), so no font request leaves kaleem.
Cloudflare Turnstile runs only on the teacher-application form (`CaptchaWidget.tsx`); its
storage status goes to counsel. No analytics or advertising cookies (`dec-cookies`).

**Processors.** From the code and `infra/.env.production.example`: Stripe (payments), AWS
SES (email, `A:ADR-0016`), AWS S3 (uploads, EU region, `A:ADR-0062`), Cloudflare (DNS, TLS
proxy, Turnstile), `[[HOSTING_PROVIDER]]` (servers), `[[BACKUP_PROVIDER]]` (offsite
backups). Not processors, each with its reason: the self-hosted monitoring stack, coturn and
signaling (kaleem's own hosts), Let's Encrypt (the operator's address only), GitHub (code,
no user data). DPA status is "to sign" for each until the owner records otherwise.

**DPIA.** Part 1 applies the EDPB/WP248 criteria. The criteria the draft must weigh: children
as vulnerable data subjects with no age gate (`rch-d-minors`); data that may reveal religious
belief, because enrolment is in Quran and Islamic-studies lessons (Art. 9, for counsel);
live video of children; evaluation of students (reports, points). Part 2 covers the core
product; chat, attachments and leaderboards are the `msg-privacy-docs` addendum. Every risk
is written with its control. Under `rch-d-security-disclosure`, a risk whose control is not
yet in place and is not already public in `ISSUES.md` is described only in
`_ops/private/lb-gdpr-governance-docs.md` (mode 600), and the public draft names the control
to come.

**Terms.** Grounded in the code: no trial (`D-trl-exists`); monthly subscription through
Stripe Checkout, paid-through access after cancelling (`lb-dec-paid-through`); a lesson
cancelled less than 24 hours ahead counts against the quota
(`scheduling/booking.py` `CANCELLATION_NOTICE`); a teacher absence upheld by staff gives a
credit or a rebooking; account deletion as anonymization; the 14-day withdrawal right,
tax-inclusive display and the uploaded-content licence are written as questions for counsel,
not as answers.

## ADR-0023's four points

This unit collects, stores and transmits nothing. The documents describe what the product
does. **What, why, how long, who sees it** are the RoPA's columns.

## Data model, API, frontend, module boundaries

None. No migration, no endpoint, no route, no import contract. **Marketing is not touched
here** although the programme lists it: publishing the pages is `rch-mkt-legal-pages`, after
counsel. Arabic versions are written with counsel there (`hg-arabic-review`, deferred).

## Out of scope

- Publishing anything, the Arabic text, and the children's and refunds pages as separate
  pages (`rch-mkt-legal-pages` lifts them from the notice and the terms).
- The chat, attachment and leaderboard DPIA addendum and notice sections
  (`msg-privacy-docs`); the drafts mark them "[owed: msg-privacy-docs]".
- Reconciling the set after every purge unit lands (`lb-privacy-notice-final`).
- Stored terms acceptance (`rch-legal-terms-acceptance`), an age gate (`rch-legal-age-gate`,
  parked), signing any DPA, the teacher's engagement contract, tax and pricing decisions.
- Any code change. A gap the drafting finds goes to `ISSUES.md` (D10), or to the private
  file if it is a security matter.

## Test plan

A docs unit has no test suite. These checks run before hand-back, each with a control that
proves it can fail:

1. **No undefined placeholder.** Every `[[TOKEN]]` in the drafts has a row in the index.
   Control: a planted `[[NOT_DEFINED]]` is reported.
2. **No guessed entity detail.** No legal-form suffix (Ltd, LLC, GmbH, B.V., Inc, SARL, FZE
   and the like) and no "laws of" or "courts of" that is not followed by a token. Control: a
   planted "Ltd" is reported.
3. **Banner on every draft.** Each draft's first body line is the status banner.
4. **RoPA covers the registry.** Every `kaleem.*` model label at backend origin/main, minus
   `NOT_PERSONAL`, appears in the RoPA. Control: one label removed is reported.
5. **Every retention row has a decision and an enforcement cell.**
6. **Every factual sentence is tagged,** and every `[C:]` path exists at the cited SHA.
7. **No secret and no unfixed weakness.** gitleaks v8.30.1 in `dir` mode over the drafts;
   a read against `ISSUES.md` for any weakness the drafts state that is not already public.
8. **Nothing committed but the spec and plan.** `git status` shows the drafts untracked and
   the README modified, and `git log origin/master..` holds only the spec-and-plan commit
   (plus a merge of origin/master).

## Human gates owed (recorded, not blocking the build)

- `hg-legal-entity`: answered with placeholders; the tokens are filled before publication.
- `hg-counsel-review`: batched with the other legal texts; deferred by the owner to the final
  pass. The questions for counsel live in the index.
- `hg-owner-commit`: the owner commits the drafts; that commit is this unit's done state. The
  conductor does not land them without the owner's explicit go-ahead.
- `hg-arabic-review`: deferred; Arabic is written in `rch-mkt-legal-pages`.

## Questions for counsel (carried in the index, not open for the build)

1. The no-minimum-age position (`rch-d-minors`; GDPR Art. 8, COPPA).
2. Whether lesson enrolment reveals religious belief (Art. 9) and the basis if so.
3. The proposed lawful basis for each RoPA row, consent where a minor is involved included.
4. Transfers to Stripe, AWS and Cloudflare: mechanism and wording.
5. Moderation retention and the erasure refusal while a report is open (`ISSUES.md`).
6. Turnstile under ePrivacy, and whether the session and CSRF cookies need any notice text
   beyond "strictly necessary".
7. Whether a DPO or an Art. 27 representative is needed, given `[[ENTITY_COUNTRY]]`.
8. The consumer withdrawal right, tax-inclusive display, and the uploaded-content licence.

## Open questions

None for the build. Every unknown is a placeholder or a counsel question above.
