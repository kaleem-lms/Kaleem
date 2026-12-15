---
current_phase: "v1 parallel programme (ADR-0045). About 105 of 178 planned units have landed on master and staging. Every remaining unit now waits on an owner input (see Next actions)."
active_spec: "No single active spec: each unit carries its own spec and plan (D1/D2). Plan: docs/superpowers/plans/2026-10-17-v1-parallel-programme.md."
active_branch: "None open. The 2026-12-14 to 2026-12-15 landing batch is fully merged (last: meta#370, pay-earnings-dashboard)."
last_green_ci: "meta#370 -> master 2026-12-15 09:51 UTC: CI run success. Stripe test-clock nightly green 2026-12-10."
---

# kaleem Project State

> **This file is the current position only.** Session history lives in
> [`docs/superpowers/journal/`](docs/superpowers/journal/). Keep this file under ~60 lines.
> If you are adding a fourth section, you are writing a journal entry — put it in the journal.

## Where we are

The v1 programme lands units through one serialized merge queue (ADR-0045). The batch that
ended 2026-12-14 landed 41 queue steps (journal `2026-W51`). On 2026-12-14 and 2026-12-15 a
second batch landed: lesson resources (#358), the teacher dashboard (#359), resource assignment
(#362), the parent dashboard (#365), the beat follow-ups (#366, six beat entries), the
marketing blog scaffold (#367), cur-assignment-notifications (#368), ana-report-panels (#369)
and pay-earnings-dashboard (#370). CI timeouts were raised: e2e shards to 25 minutes (#363),
backend-test to 20 minutes (#364). All of it is on staging, and CI is the only gate.

**Owner decision (2026-12-15):** the touch-target sweep keeps skipping `pointer-events: none`
elements (the adm-teacher-application change for Radix's hidden checkboxes stays).

## ▶ Next actions, in order

**Owner.** Every remaining v1 unit now waits on one of these inputs:

1. Production setup: VPS, DNS, production TURN, credentials, Stripe live (then `lb-prod-*`).
2. Counsel review and the legal entity.
3. Marketing copy.
4. The brand direction pick.
5. Staging test accounts.
6. The badge catalogue.
7. An iOS device.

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
