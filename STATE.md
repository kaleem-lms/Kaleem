---
current_phase: "v1 parallel programme (ADR-0045), waves 1-5 in flight. About 96 of 178 planned units have landed on master and staging; what is left is mostly production work (lb-prod-*), analytics dashboards and waves 5-11."
active_spec: "No single active spec: each unit carries its own spec and plan (D1/D2). Plan: docs/superpowers/plans/2026-10-17-v1-parallel-programme.md."
active_branch: "None open. The 2026-12-06 to 2026-12-14 landing batch is fully merged (last: meta#356, msg-attachments)."
last_green_ci: "meta#356 -> master 2026-12-14 15:14 UTC: every required check green, deploy-staging success. Stripe test-clock nightly green 2026-12-10."
---

# kaleem Project State

> **This file is the current position only.** Session history lives in
> [`docs/superpowers/journal/`](docs/superpowers/journal/). Keep this file under ~60 lines.
> If you are adding a fourth section, you are writing a journal entry — put it in the journal.

## Where we are

The v1 programme lands units through one serialized merge queue (ADR-0045). The batch that
ended 2026-12-14 landed 41 queue steps, among them: no-show handling, streaks and
leaderboards, lesson completion and payout runs, families and subscriptions admin, teacher
onboarding and applications, manual matching, the staff overview, group chats with
moderation and attachments, and the notification preferences and notices. All of it is on
staging. CI now shards e2e in two (meta#334), and the landing script no longer runs local
gates: CI is the only gate.

## ▶ Next actions, in order

**Owner:**

1. Decide whether the touch-target sweep may skip `pointer-events: none` elements (changed by
   adm-teacher-application for Radix's hidden checkboxes; it would also skip a real control
   accidentally made inert).
2. The final setup-and-deployment step: credentials, then the `lb-prod-*` units.

**Conductor:**

3. The deferred beat follow-ups (clock change, match-request sweep, payout runs,
   teacher-application retention purge, StaffRead purge).
4. Dispatch the next ready units by wave, at most six unit workflows at once.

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
