---
title: Processors and data-processing agreements (draft)
status: draft
date: 2026-12-16
decided-by: drafted by an agent under dec-legal-texts; counsel approves, the owner signs the agreements
supersedes: null
superseded-by: null
---

> **Draft, not legal advice, pending counsel review.** Not approved and not published.
> Text in `[[DOUBLE_BRACKETS]]` is a placeholder; text in `[single brackets]` is a note to
> the reader and is not part of the document.

[note: placeholders and the tag key are in `2026-12-16-legal-drafts-index.md`. This list is
the owner's work sheet: a processor is "to sign" until the owner records otherwise. The
transfer mechanism for each is "to confirm with counsel" (question 4); nothing here
asserts an adequacy decision or a contractual clause that has not been read.]

## Processors

A processor handles personal data on kaleem's behalf and needs a data-processing
agreement. Six are named by the code or the decisions. [D:lb-dec-legal-entity]

| Processor | Service | Data it sees | Region | Transfer mechanism | DPA status |
| --- | --- | --- | --- | --- | --- |
| Stripe | Payments: hosted checkout, the customer portal, the subscription record | the payer's email and kaleem user id, the plan chosen, the card (which only Stripe holds) and the subscription's status and dates [C:backend/kaleem/billing/providers/stripe_provider.py] | Stripe's own; to confirm | to confirm with counsel | to sign |
| AWS SES | Transactional email | the recipient's address, the subject and the message; messages are written to carry the least personal data, with detail behind sign-in [A:ADR-0016] [A:ADR-0023] | `eu-west-1` [C:infra/.env.production.example] | to confirm with counsel | to sign |
| AWS S3 | Private storage for uploads: a teacher's resource files, profile photos, teacher-application documents and chat attachments | the files, under random keys, read by short-lived signed addresses [A:ADR-0062] [C:backend/kaleem/content/services.py] | an EU region [D:dec-cur-storage-provider] [A:ADR-0062] | to confirm with counsel | to sign |
| Cloudflare | DNS and the edge in front of the web hosts; the bot check on the teacher-application form | for the proxied hosts, the traffic passing through the edge, including client addresses; for the form, what Turnstile reads from the visitor's browser [A:ADR-0019] [C:dashboard/src/features/teacher-application/components/CaptchaWidget.tsx] [C:backend/kaleem/platform/captcha.py] | Cloudflare's own; to confirm | to confirm with counsel | to sign |
| `[[HOSTING_PROVIDER]]` | The virtual servers every service runs on | everything on the servers; it is infrastructure, so it holds the disks [D:lb-dec-prod-hosting] | EU [D:lb-dec-prod-hosting] | to confirm with counsel | to sign |
| `[[BACKUP_PROVIDER]]` | Encrypted offsite backups | encrypted copies of the database [D:dec-backup-policy] | EU [D:dec-backup-policy] | to confirm with counsel | to sign |

[note: Turnstile is used only on the teacher-application form;
whether it stores anything on the visitor's device is a question for counsel (question 6),
and the processor line stands until counsel says otherwise.]

## Services the draft does not count as processors

[note: this is the draft's reading, for counsel to confirm.]

| Service | Why (proposed) |
| --- | --- |
| The self-hosted error tracker and uptime monitor | they run on kaleem's own servers, so no software vendor receives the data. The tracker's server is separate from the application's, and its provider is a hosting processor like `[[HOSTING_PROVIDER]]`: name it there if it differs [D:lb-dec-monitoring-services] [A:ADR-0006] [C:infra/monitoring/docker-compose.tracker.yml] |
| coturn (the TURN relay) and the signaling service | kaleem's own hosts: signaling holds no database and the relay carries media between the two participants [A:ADR-0035] [C:infra/coturn/turnserver.conf] |
| The chat notifier (the real-time signal for chat, built and not switched on) | it runs on kaleem's own servers, is told a chat id and member ids, holds no database and is given no message [C:backend/inbox/app.py] [C:infra/docker-compose.production.yml] [A:ADR-0050] |
| Let's Encrypt | it receives an operator's contact address for the certificates, and nothing about a user [C:infra/.env.production.example] |
| GitHub and its container registry | they hold the source and the built images, and no user data [C:infra/docker-compose.production.yml] |

## What the owner does with this list

1. Sign or accept the agreement of each processor above and record the date here.
   [P:an owner task; no agreement has been read for this draft]
2. Fill `[[HOSTING_PROVIDER]]` and `[[BACKUP_PROVIDER]]` with the real names.
   [P:the names are not in the code, by decision]
3. Give counsel the agreements so the transfer mechanism and the wording of the privacy
   notice's transfers section can be written together. [P:question 4 in the index]

## Why the list may grow

Sending a family a message by text, taking a payment by another method, turning on an
analytics tool or hosting a video provider would each add a processor. No such service is
in the code at the commits the index names. [D:dec-cookies] [A:ADR-0034]
