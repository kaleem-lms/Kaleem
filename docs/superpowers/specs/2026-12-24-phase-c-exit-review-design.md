---
name: phase-c-exit-review
phase: C
modules: [content (docs), curriculum (docs), notifications (docs), scheduling (docs)]
status: approved (conductor, 2026-12-24)
created: 2026-12-24
closed: null
---

## Goal

Walk the roadmap's five Phase C exit criteria (lines 541 to 545) against what is merged, with
evidence, and write the retrospective ADR the roadmap asks for at every phase exit (trigger T1).
Documentation only, in the meta repository. ADR number: 0089. Shape: ADR-0087.

**Expected result: the phase stays open.** Two criteria are met, one was dropped by the owner, and
two are not met in one part each: a file cannot be uploaded on staging, and no reminder email has
been sent there. Both wait on credentials from the setup-and-deployment step. The owner's visual
review (`hg-visual-review`) has not happened either.

**"Phase C" here is the roadmap's**: `content`, `curriculum`, `notifications` and trials. The
journal of 2026-09-07 calls a Phase C closed. That was the matching, booking and video work, which
used the same labels (ADR-0045, section 5). The ADR says so in one line.

## How a verdict is given

The rule of ADR-0081 and ADR-0087, unchanged.

| Verdict | Needs |
| --- | --- |
| Met | A named test passed in the cited CI run and exercises the criterion, and nothing known stops it working on staging |
| Met as redefined | The same, against a wording that an ADR changed |
| Met on a recorded walk | CI cannot reach it. A dated staging walk is on record |
| Not met | Anything else, with what closes it |

## Findings to confirm

Read on 2026-12-24 at master `d26c34b` (backend `4452ac0`, dashboard `5e31bd3`). CI: pull request
run [51659973680](https://github.com/kaleem-lms/Kaleem/actions/runs/51659973680) on `9a7a584`,
whose tree is identical to `d26c34b`. Playwright: 333 passed in three shards (111 each), none
flaky or retried. Backend: 9,731 passed in four shards. Dashboard: 4,659 unit tests passed.

| # | Criterion | Verdict | Evidence |
| --- | --- | --- | --- |
| 1 | A teacher builds a 3-unit course with 10 lessons referencing uploaded resources | **Not met in one part: the upload, on staging** | CI: `phase-exit-curriculum.spec.ts` does all of it through the screens with an uploaded PDF. Staging, 2026-12-22 (`2026-W52`, `curriculum.md`): the same course passed with a **link** as the resource. Staging has no uploads bucket, so a file is refused there (`storage_not_configured`) |
| 2 | Assigning a lesson notifies the student | **Met** | The same flow: one assignment, one new notice in the bell, leading to that lesson. `assignment-notices.spec.ts` adds the parent's email in CI. Seen on staging in the same walk |
| 3 | Session reminder email arrives 24h before a session (staging, 24h15m out) | **Not met in one part: the email, on staging** | See below |
| 4 | Trial request to first lesson, without prod Stripe | **Dropped** | Owner, 2026-10-17: ADR-0046, section 1. Not walked and not reopened |
| 5 | New modules have architecture docs, 100% coverage, e2e, import-linter | **Met as redefined** (ADR-0026: ratchet floors), once the stale lines below are fixed | `content.md`, `curriculum.md`, `notifications.md`. Backend 99.25% (floor 97.8); dashboard 98.6 / 96.64 / 95.52 (floors 96.73 / 93.28 / 88.84). 35 contracts kept, 0 broken. A search of the three modules' non-test, non-migration code finds no other module's models |

**Criterion 1 is stricter here than in `cur-phase-exit-walk`,** which listed the upload as owed and
blocking nothing. ADR-0081 kept Phase D open for the same missing bucket, and one rule has to serve
both. `curriculum.md` is corrected to match.

**Criterion 3.** Reminders landed in #427 and their timer in #428.

- *CI:* `session-reminders.spec.ts`: a real worker mails the student, the parent and the teacher
  one of each reminder although the sweep ran twice, and nothing for a cancelled session.
  `test_reminders.py`, `test_reminders_concurrency.py` and `test_beat_schedule_followups.py` cover
  what is due, two sweeps at once, and the timer entry. CI runs no timer.
- *Staging, the conductor's check of 2026-12-24:* the real timer wrote the 24-hour and the 1-hour
  reminder exactly once each for the student, the linked parent and the teacher; a second run ten
  minutes later added nothing; a cancelled session got none; both show in the bell and open the
  schedule. This closes the in-app half of `hg-staging-reminder-check`.
- *Not shown:* any reminder email on staging, where mail has no credentials. The ADR claims neither
  the email nor the exact 24h15m lead, unless the conductor's record gives the lead.

**Criterion 5.** On their own, `content/models.py` (96.49%), `content/moderation.py` (96.43%) and
`curriculum/models.py` (96.95%) are under the floor, which applies to the total. The ADR names them.

**Security.** One line pointing to ADR-0082, which holds the security record.

**Shipped differently from the roadmap:**

| Roadmap | Shipped | Source |
| --- | --- | --- |
| `NotificationLog` | `Notification` and `Delivery`, kept 90 days | `notifications.md` |
| `EmailTemplate` table | Email copy in code, with gettext | ADR-0046, section 5 |
| `ReminderSchedule` table | Nothing stored: what is due is worked out from the session | ADR-0085 |
| Email for a new report | Not built; `asm-report-notices` is in progress | `scheduling.md`, "Does not do" |
| Profile photo | Teachers only, seen by the teacher alone | `cur-profile-photo` spec |
| Trial sessions | Dropped | ADR-0046 |
| Preview mode before any Phase C spec | Suspended; still to run | ADR-0045 |

**What closes the phase:** the uploads bucket and one staging walk with a file; mail credentials
and one reminder email received for a session 24h15m out (the email half of
`hg-staging-reminder-check`); `hg-visual-review`.

**Owed, not blocking, and not claimed:** `hg-arabic-review`, `hg-phone-pass` and iOS, the look of
the emails in real mail clients, preview mode, production.

## Specs to close

A spec closes when its pull request is merged, its code is in the pinned submodules, and no human
gate holds it. `hg-arabic-review` holds spec closure (v1 plan, line 271), so most Phase C specs
stay open although their code shipped. These seven have no gate:

| Spec | Shipped in |
| --- | --- |
| `2026-10-18-cur-session-wording` | #242, 2026-10-18 |
| `2026-10-18-cur-file-upload-primitive` | #251, 2026-10-18 |
| `2026-10-18-cur-module-edges-adr` | #255, 2026-10-18 |
| `2026-10-18-ntf-mail-e2e-harness` | #261, 2026-10-18 |
| `2026-10-25-ntf-core` | #288, 2026-10-25 |
| `2026-11-22-cur-upload-safety` | #313, 2026-11-22 |
| `2026-12-23-cur-content-moderation-followup` | #411, 2026-12-23 |

Each becomes `shipped`, closed on that date, and its plan `done`. Closing records that the code
shipped, not that a staging look happened: `cur-session-wording`, `cur-file-upload-primitive` and
`cur-content-moderation-followup` name a staging check in their spec or plan, and no journal
record names it. **Left open on purpose:** every other `cur-*` and `ntf-*` spec, and the call specs
C4 to C6, which belong to `inf-call-specs-close`.

## User flow, data model, API, frontend

None. No code, migration, endpoint or screen changes.

**Personal data (ADR-0023):** none. The ADR names no person, account or host.

## Documentation changes

- `docs/adr/0089-phase-c-retrospective.md`: new and short.
- `docs/architecture/curriculum.md`: "Phase C exit" points to the ADR, and its table says what is
  not met. "Lesson resources" says a student keeps a lesson's resources only as long as the teacher
  does, and "Deliberately not here" lists copying a resource so it survives: both are out of date
  since ADR-0086.
- `docs/architecture/notifications.md`: it says it describes the `feat/ntf-core` branch; names three
  of the five producers that call it; calls the feed empty until a producer exists; leaves out
  scheduling's matching, no-show, teacher-change and clock-change kinds (add a pointer to
  `scheduling.md`).
- `docs/architecture/content.md`: the introduction counts two consumers and treats
  `msg-attachments` as still to come; it and teacher applications have shipped.
- `docs/architecture/scheduling.md`, "Release order": the reminder timer has landed.
- `docs/architecture/overview.md`: "Current state" gains this ADR; the map lacks
  `messaging --> content`.

## Module boundaries

No change.

## Out of scope

- Any code, any fix to a finding, contacting staging, any owner decision.
- `STATE.md`, `ISSUES.md`, `CLAUDE.md` and the journal: proposed lines go in the hand-back.
- Rewriting the module docs beyond statements that are false.

## Test plan

No code, so no new test and no e2e flow (D3). The plan gives one check per claim, each with the
result that would change the verdict.

## Open questions

None.
