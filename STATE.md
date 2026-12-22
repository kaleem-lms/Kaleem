---
current_phase: "v1 parallel programme (ADR-0045). About 120 of 178 planned units have landed on master and staging."
active_spec: "No single active spec: each unit carries its own spec and plan (D1/D2). Plan: docs/superpowers/plans/2026-10-17-v1-parallel-programme.md."
active_branch: "In the landing queue: rch-mkt-teachers, asm-admin-oversight. In build: eng-more-sources, pay-statement-pdf, msg-realtime."
last_green_ci: "meta#385 -> master 2026-12-22: CI run success."
---

# kaleem Project State

> **This file is the current position only.** Session history lives in
> [`docs/superpowers/journal/`](docs/superpowers/journal/). Keep this file under ~60 lines.
> If you are adding a fourth section, you are writing a journal entry — put it in the journal.

## Where we are

The v1 programme lands units through one serialized merge queue (ADR-0045); CI is the only
gate, and everything merged is on staging. Since 2026-12-15 the queue has landed the kaleem
brand (#375, #382), the marketing Home, About, Subjects and Pricing pages (#376, #377, #380),
the teacher report form (#378), badges (#379), lesson ratings (#381) and student achievements
(#385). Journals: `2026-W51`, `2026-W52`.

**`pip-audit` carries one exception until 2027-01-21** (ADR-0078, pillow CVE-2026-137940, not
reachable, no fixed release). After that date CI blocks every merge: pin a fixed pillow and
delete the line, or triage it again.

**Owner decision (2026-12-15):** the touch-target sweep keeps skipping `pointer-events: none`
elements (the adm-teacher-application change for Radix's hidden checkboxes stays).

## ▶ Next actions, in order

**Owner.**

1. Read the nine legal drafts and say when they may be committed. They block the legal pages,
   the terms acceptance and preview mode.
2. Production setup: VPS, DNS, production TURN, credentials, Stripe live (then `lb-prod-*`),
   and a monitoring host (then backups, error tracking and reminders).
3. Counsel review and the legal entity. The tax review of the pay statement goes with it.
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
