---
current_phase: "v1 parallel programme (ADR-0045). About 130 of 183 planned units have landed on master and staging. Phase D stays open (ADR-0081)."
active_spec: "No single active spec: each unit carries its own spec and plan (D1/D2). Plan: docs/superpowers/plans/2026-10-17-v1-parallel-programme.md."
active_branch: "In build: cur-content-moderation, rch-ratelimit-drf, eng-streak-upheld-absence, content-csp-upload-origin."
last_green_ci: "meta#401 -> master 2026-12-23: CI run success."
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
the pay statement PDF (#393) and a child's date of birth (#398). Journals: `2026-W51`, `2026-W52`.

**Phase D has two open criteria** (ADR-0081): chat photos (the uploads bucket, its origin in the
dashboard's content policy, a staging walk) and the streak freeze after an upheld absence.

**`pip-audit` carries one exception until 2027-01-21** (ADR-0078, pillow CVE-2026-137940, not
reachable, no fixed release). After that date CI blocks every merge: pin a fixed pillow and
delete the line, or triage it again.

## ▶ Next actions, in order

**Owner.**

1. Counsel review of the legal drafts, which are committed as drafts (17 questions in the index),
   and the legal entity's details. They hold back the legal pages, the terms acceptance and
   preview mode.
2. Production setup: VPS, DNS, production TURN, credentials, Stripe live (then `lb-prod-*`),
   and a monitoring host (then backups, error tracking and reminders).
3. The tax review of the pay statement.
4. The Arabic review, the phone pass and an iOS device.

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
