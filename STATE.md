---
current_phase: "v1 parallel programme (ADR-0045). About 157 of 192 planned units have landed on master and staging. None is in build: what is left waits on an owner input or was parked."
active_spec: "No single active spec: each unit carries its own spec and plan (D1/D2). Plan: docs/superpowers/plans/2026-10-17-v1-parallel-programme.md."
active_branch: "None open."
last_green_ci: "meta#434 -> master 2026-12-24: CI run success."
---

# kaleem Project State

> **This file is the current position only.** Session history lives in
> [`docs/superpowers/journal/`](docs/superpowers/journal/). Keep this file under ~60 lines.
> If you are adding a fourth section, you are writing a journal entry — put it in the journal.

## Where we are

The v1 programme lands units through one serialized merge queue (ADR-0045); CI is the only
gate, and everything merged is on staging. Since 2026-12-15 the queue has landed the kaleem
brand (#375, #382), the marketing Home, About, Subjects and Pricing pages (#376, #377, #380),
the teacher report form (#378), badges (#379), lesson ratings (#381), student achievements (#385),
the Teachers page (#386), staff oversight of reports and ratings (#387), points for course
lessons and streaks (#389), the legal drafts (#391, #396), real-time chat, switched off (#392),
the pay statement PDF (#393) a child's date of birth (#398, #405), unsent files kept for
staff review (#403), a record of every staff read (#397), resource reports and takedown (#409,
#411), attempt limits (#410), uptime checks and host alerts (#414), the OWASP Top 10 review
(#415, #416, ADR-0082), an alarm for stopped background jobs (#417), encrypted backups (#418),
who manages a child's sign-in (#421), what a student keeps when teaching ends (#422), error
tracking (#423), the staff second step (#424), one answer for every sign-up (#426) and
every refused sign-in (#431), session reminders (#427, #428), report notices (#432, #433) and a
hardening batch (#434). Monitoring, error tracking and backups are built and not configured: no
monitoring host or backup storage exists yet. Journals: `2026-W51`, `2026-W52`.

**Phase B's criteria are met; the phase is open on the owner's visual review** (ADR-0087).
**Phase C is open** (ADR-0089): it waits on the uploads bucket and a staging walk with a file,
mail credentials and one received reminder email, and the visual review.

**Phase D has one open criterion** (ADR-0081): chat photos. The code is in place; it waits on the
uploads bucket, its origin in `UPLOADS_ORIGIN` and one staging walk.

**`pip-audit` carries one exception until 2027-01-21** (ADR-0078, pillow CVE-2026-137940, not
reachable, no fixed release). After that date CI blocks every merge: pin a fixed pillow and
delete the line, or triage it again.

## ▶ Next actions, in order

**Owner.**

1. Counsel review of the legal drafts, which are committed as drafts (17 questions in the index),
   and the legal entity's details. They hold back the legal pages, the terms acceptance and
   preview mode.
2. Production setup: VPS, DNS, production TURN, credentials, Stripe live (then `lb-prod-*`),
   a monitoring host, and backup storage with two key pairs (`docs/runbook/backup-restore.md`).
3. The tax review of the pay statement.
4. The visual review of Phases B and C (role homes and main screens: both themes, Arabic, phone).
5. The Arabic review, the phone pass and an iOS device.

**Conductor:** dispatch each unit as soon as its input arrives, at most six unit workflows at once.

## Standing warnings

- ⚠ **A merge to `master` is a deploy** (ADR-0028).
- ⚠ **Deploy between lessons.** A deploy still drops every call in progress — the drain is
  unbuilt (`ISSUES.md`, "Blocks launch").
- ⚠ C3d staging fixture accounts (`c3d.student@`/`c3d.teacher@`) proved unstable once for no found
  reason — reset rather than assume a regression if refused again. Their passwords are not in the repo.
- ⚠ **The meta repo is PUBLIC again** (anonymous fetch returned 200 on 2026-10-17, journal
  `2026-W42`). The staging passwords that were once committed here were **rotated and verified
  2026-10-25** (`lb-staging-credential-rotation`): a login check and a database-wide check over all
  staging users found none of the leaked values accepted. The strings stay in git history for good,
  so new staging credentials never enter the repo.
- ⚠ **Every unit ships "not configured".** Credentials (uploads bucket, Turnstile, unsubscribe
  origin, the staging pool password) are deferred to one final setup step
  (`_ops/programme/setup-and-deployment-checklist.md`, private); staging logs warn until then.
