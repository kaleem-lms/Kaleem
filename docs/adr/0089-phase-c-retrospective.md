---
number: 0089
title: Phase C (Depth) retrospective — the phase stays open
status: accepted
date: 2026-12-24
approval: spec approved by the conductor (dec-spec-approval)
amends: the roadmap's Phase C exit criteria (`docs/superpowers/specs/2026-04-11-rebuild-roadmap-design.md`, line 545, by ADR-0026)
related: ADR-0026 (coverage floors), ADR-0045 (execution model), ADR-0046 (v1 reconciliation), ADR-0081 (Phase D), ADR-0082 (OWASP review), ADR-0085 (session reminders), ADR-0086 (what a student keeps), ADR-0087 (Phase B)
---

## Context

The roadmap asks for a walk of the exit criteria and a retrospective ADR at every phase exit
(trigger T1). Phase C, "Depth", has five criteria (lines 541 to 545). The review is
`docs/superpowers/specs/2026-12-24-phase-c-exit-review-design.md`. It changes no code.

"Phase C" here is the roadmap's: `content`, `curriculum`, `notifications` and trials. The journal
of 2026-09-07 (`2026-W36`) calls a Phase C closed. That was the matching, booking and video work,
which used the same labels (ADR-0045, section 5).

### The evidence

- **Code:** meta `master` at `29c7511` (backend `66b2758`, dashboard `c6417f9`).
- **CI:** run [51663845309](https://github.com/kaleem-lms/Kaleem/actions/runs/51663845309), a
  pull request run on `2f5fd92`, whose tree is identical to `29c7511`. Playwright: 333 passed in
  three shards (111 each), none reported flaky. Backend: 9,751 passed in four shards. Dashboard:
  4,659 unit tests passed.
- **Staging:** the journal record of 2026-12-22 and the conductor's check of 2026-12-24. This
  review did not contact staging.

### How a verdict is given

| Verdict | Needs |
| --- | --- |
| Met | A named test passed in the cited CI run and exercises the criterion, and nothing known stops it working on staging |
| Met as redefined | The same, against a wording that an ADR changed |
| Met on a recorded walk | CI cannot reach it. A dated staging walk is on record |
| Not met | Anything else, with what closes it |

A criterion that the owner cut is marked **Dropped** and is not walked.

## Decision

**Phase C stays open.** Two criteria are not met in one part each, and the owner's visual review
(`hg-visual-review`) has not happened.

### Exit criteria

| # | Criterion (roadmap, Phase C) | Verdict | Evidence |
| --- | --- | --- | --- |
| 1 | A teacher builds a 3-unit course with 10 lessons referencing uploaded resources | **Not met in one part: the upload, on staging** | `phase-exit-curriculum.spec.ts` does all of it through the screens with an uploaded PDF, and reads 3 units and 10 lessons back after a reload. CI stores files on local disk. On staging the same course passed on 2026-12-22 with a **link** as the resource (`curriculum.md`); staging has no uploads bucket, so a file is refused there (`storage_not_configured`) |
| 2 | Assigning a lesson notifies the student | **Met** | The same flow: one assignment, one new notice in the student's bell, leading to that lesson. `assignment-notices.spec.ts` adds the parent's email. Seen on staging in the walk of 2026-12-22 |
| 3 | A session reminder email arrives 24h before a session (on staging, with a session 24h15m out) | **Not met in one part: the email, on staging** | See below |
| 4 | Trial request to first lesson, without prod Stripe | **Dropped** | The owner's answer of 2026-10-17: ADR-0046, section 1 |
| 5 | New modules have architecture docs, 100% coverage, e2e, and pass `import-linter` | **Met as redefined** (ADR-0026: ratchet floors) | `content.md`, `curriculum.md` and `notifications.md`, with their out-of-date statements corrected alongside this ADR. Backend 99.25% (floor 97.8). Dashboard 98.6% lines, 96.64% branches, 95.52% functions (floors 96.73, 93.28, 88.84). e2e as above. 35 contracts kept, 0 broken, and a search of the three modules' non-test, non-migration code found no other module's models |

**Criterion 1** is held more strictly than in `cur-phase-exit-walk`, which listed the upload as
owed and blocking nothing. ADR-0081 kept Phase D open for the same missing bucket, and one rule
has to serve both.

**Criterion 3.** Reminders (ADR-0085) landed in meta #427 and their timer in #428.

- **CI:** in `session-reminders.spec.ts` a real worker mails the student, the parent and the
  teacher one of each reminder although the sweep ran twice, and nothing for a cancelled session.
  `test_reminders.py`, `test_reminders_concurrency.py` and `test_beat_schedule_followups.py`
  cover what is due, two sweeps at once and the timer entry. CI runs no timer.
- **Staging, the conductor's check of 2026-12-24:** the real timer wrote the 24-hour and the
  1-hour reminder exactly once each for the student, the linked parent and the teacher; a second
  run ten minutes later added nothing; a cancelled session got none; both show in the bell and
  open the schedule. A second session was placed 24h15m out: nothing was written while it was
  more than 24 hours away, and the first run after it came inside (21:02 UTC, for a start at 20:59
  the next day) wrote one reminder to each of the three. This closes the in-app half of
  `hg-staging-reminder-check`.
- **Not shown:** any reminder email on staging, where mail has no credentials.

**Criterion 5.** The floor applies to the total. On their own, `content/models.py` (96.49%),
`content/moderation.py` (96.43%) and `curriculum/models.py` (96.95%) are below it.

**Security.** ADR-0082 holds the security record.

### Phase C items that shipped differently

| Roadmap | Shipped | Source |
| --- | --- | --- |
| `NotificationLog` | `Notification` and `Delivery`, kept 90 days | `notifications.md` |
| `EmailTemplate` table | Email copy in code, with gettext | ADR-0046, section 5 |
| `ReminderSchedule` table | Nothing stored: what is due is worked out from the session | ADR-0085 |
| Email for a new report | Not built at the time of this walk. _Note, 2026-12-25: landed as `asm-report-notices` (#432)._ | `assessment.md` |
| Profile photo | Teachers only, seen by the teacher alone | `cur-profile-photo` spec |
| Trial sessions | Dropped | ADR-0046 |
| Preview mode before any Phase C spec | Suspended; still to run | ADR-0045 |

### What closes the phase

1. The uploads bucket, and one staging walk with a file: upload it, attach it to a lesson and
   download it as the student.
2. Mail credentials, and one reminder email received for a session 24h15m out (the email half of
   `hg-staging-reminder-check`).
3. `hg-visual-review`.

A short follow-up then amends this ADR.

### Owed, and not blocking

`hg-arabic-review` (it holds spec closure); the phone and iOS checks (there is no Apple device in
this project); how the emails look in real mail clients; preview mode; production. None of these
is claimed here.

## What the phase taught

- **Two criteria name a real file and a real email.** Neither can close while every credential
  waits for the last step.
- **One label was used for two things.** "Phase C is closed" stands in the journal, about other
  work.
- **A unit's "owed, blocking nothing" is not the exit's verdict.** The curriculum walk listed the
  upload that way; the rule used at the Phase D exit holds it open.

## Alternatives considered

- **Count CI as enough for criteria 1 and 3.** Rejected: criterion 3 names staging, and ADR-0081
  refused it for the same bucket.
- **Close the phase now and carry the parts as residuals**, as ADR-0024 did. Rejected:
  `hg-visual-review` blocks this exit anyway.
- **Wait for the credentials before writing.** Rejected: the evidence would go stale.

## Consequences

- Phase C is not closed. `launch-go-no-go` depends on all four phase exits (ADR-0046), so it
  waits on the three items above. Other work goes on, because phases overlap (ADR-0045).
- CI logs expire. The figures and test names above stand without the run link.
