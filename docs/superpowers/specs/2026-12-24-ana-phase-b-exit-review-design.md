---
name: ana-phase-b-exit-review
phase: B
modules: [billing (docs), scheduling (docs), assessment (docs), analytics (docs)]
status: approved (conductor, 2026-12-24)
created: 2026-12-24
closed: null
---

## Goal

Walk the roadmap's eleven Phase B exit criteria (lines 481 to 491) against what is merged, with
evidence, and write the retrospective ADR the roadmap asks for at every phase exit (trigger T1).
Documentation only, in the meta repository. ADR number: 0087.

**Expected result: every criterion is met, two of them as redefined, and the phase stays open on
one human gate.** The owner's visual review (`hg-visual-review`) blocks this phase exit in the
programme and has not happened. The ADR says so and does not claim it.

Phase B was called closed once before, on 2026-09-04 (journal `2026-W36`), when billing was
finished. That journal also records that reports did not exist yet, so the roadmap's criteria
were not met then. The ADR replaces that statement.

## How a verdict is given

The rule of ADR-0081, with one addition for criterion 1.

| Verdict | Needs |
| --- | --- |
| Met | A named test passed in the cited CI run and exercises the criterion, and nothing known stops it working on staging |
| Met as redefined | The same, against a wording that an ADR changed |
| Met on a recorded walk | CI cannot reach it (ADR-0027). A dated staging walk is on record. The ADR gives the date and says what has changed since |
| Not met | Anything else, with what closes it |

## Findings to confirm

Read on 2026-12-24 at master `53025db` (backend `75c7845`, dashboard `1fba16f`). CI evidence: run
[51643329607](https://github.com/kaleem-lms/Kaleem/actions/runs/51643329607) on `8273743`, whose
tree is identical to `53025db`. Playwright: 328 passed in three shards (110, 109, 109), no retry.
Backend: 9,429 passed in four shards. Dashboard: 4,573 unit tests passed.

| # | Criterion | Verdict | Evidence |
| --- | --- | --- | --- |
| 1 | A real Stripe test payment flows end to end (test mode) | **Met on a recorded walk** | Subscribe, checkout, portal and cancel were walked twice on staging on 2026-09-03 and matched Stripe (closure note of `2026-07-09-billing-subscriptions-design.md`). Not repeated since, and billing has changed since. The weekly `stripe-clock.yml` run 51565369012 (2026-12-24, 5 passed) proves payment, failed renewal and loss of access against real Stripe, but it seeds the subscription and does not drive checkout |
| 2 | A student books a real session in a teacher's slot | **Met** | `matching.spec.ts` (a teacher accepts), `family-booking.spec.ts` (a parent, and a student with two subjects, claim weekly times), `booking.spec.ts` (the sessions exist) |
| 3 | A real Zoom meeting is created and joinable | **Met as redefined** (ADR-0034: our own 1-on-1 call, no Zoom) | `call.spec.ts`: a student and a teacher see each other's video. CI has no relay; the relayed call was verified on staging on 2026-09-07 (`2026-W36`) |
| 4 | Teacher completes the session and writes a report with typed content | **Met** | `report-form.spec.ts`: closing as Delivered opens the form, a missing field is refused by the server, a filed report persists. On staging, a teacher's report survived a reload (`2026-W51`) |
| 5 | Student and parent see the report | **Met** | `report-views.spec.ts` and `report-panels.spec.ts`, both roles |
| 6 | Entitlement enforcement blocks unpaid users from booking | **Met** | Backend tests only; see below |
| 7 | Teacher in Cairo, student in London: displays correctly to both | **Met** | `timezone.spec.ts`. It proves the browser's zone, not a zone saved on the profile |
| 8 | Architecture docs for `billing`, `scheduling`, `assessment`, `analytics` | **Met once the stale lines below are fixed** | All four exist |
| 9 | `import-linter` passes | **Met** | 35 contracts kept, 0 broken |
| 10 | 100% coverage, e2e green | **Met as redefined** (ADR-0026: ratchet floors) | Backend 99.28% (floor 97.8). Dashboard 98.69 / 96.73 / 95.91 (floors 96.73 / 93.28 / 88.84). Files below the backend floor on their own are named in the ADR |
| 11 | No direct cross-module model imports | **Met** | The "does not reach past" contracts, `analytics/tests/test_boundaries.py`, and a search of non-test code that found none |

**Criterion 6.** No match request is opened for an unpaid student
(`test_an_unentitled_student_gets_no_request`), and no session is created for them
(`test_an_unentitled_student_generates_nothing`; a rebook also needs a unit of the cycle's quota).
`test_entitlement.py` covers who counts as paid. The rule acts when a request is opened and when
sessions are created, not when a teacher accepts or is assigned, or when a weekly time is claimed:
a student whose plan has lapsed can hold a weekly time, and gets no sessions until they pay. No
e2e flow signs in as an unpaid student. The ADR states both.

**Security (roadmap R10).** The OWASP Top 10 pass this exit asks for is ADR-0082. The ADR points
there and adds no detail. `id-parent-sign-in-scope` (#421) and `cur-ended-teacher-freeze` (#422)
landed after it. `id-staff-second-factor` follows them, and further hardening work is in progress;
the builder re-checks `origin/master` before writing that. As ADR-0082 says, findings are handled
privately, and the ADR neither confirms nor denies any.

**Shipped differently from the roadmap.** The ADR lists each with its source:

| Roadmap | Shipped | Source |
| --- | --- | --- |
| Zoom, created by Celery on confirmation | Our own call; the room is made at first join | ADR-0034, ADR-0035, `scheduling.md` |
| The student picks a teacher's slot | The student is matched to a teacher, then claims a weekly time | C1 and C2 specs, ADR-0033 |
| Parents rate at month boundaries | One rating per family per session, by the student or a parent | `asm-d-parent-rating`, owner, 2026-12-16 |
| Average rating shown per role | A teacher's average, withheld below a threshold; ratings of students are for staff | `asm-ratings` spec |
| The streak on the student dashboard | Built by `eng-dashboard-ui` (#385), counted in weeks | ADR-0081 |
| Times shown in the profile's zone | Times shown in the browser's zone | `timezone.spec.ts` header |
| Preview mode before any Phase C spec | Suspended; still to run | ADR-0045 |

**Not claimed, and not possible in this unit:** `hg-visual-review` (keeps the phase open),
`hg-arabic-review`, the phone and iOS checks, a repeat of the checkout walk, real credentials and
production. Launch shape is already decided (ADR-0045, ADR-0046) and is not reopened.

## Specs to close

The programme names six specs as shipped but still draft. Five already say `shipped`, with a
closed date, since the kickoff docs of 2026-10-18 (`06afc4c`): C1, C3c, C3d, C3e-a and C3e-b. No edit.

The sixth, `2026-09-04-stripe-test-clock-harness-design.md`, was reopened on 2026-10-19 and is
still `in-progress`. It shipped in meta #281, merged 2026-10-24: a green dispatch (40138474790, 5
passed), a deliberate red that failed for the stated reason (40138809216), and the first scheduled
run after the merge green (40854125479). It becomes `shipped`, closed 2026-10-24, and its
amendment's plan becomes `done`.

## User flow, data model, API, frontend

None. No code, migration, endpoint or screen changes.

**Personal data (ADR-0023):** none. The ADR names no person, account or host.

## Documentation changes

- `docs/adr/0087-phase-b-retrospective.md`: short. Verdicts, differences, what keeps the phase
  open, what is owed, what the phase taught.
- `docs/adr/0046-v1-roadmap-reconciliation.md`: "How parents rate" is still listed as open. The
  owner answered it on 2026-12-16; that line points to the new ADR.
- `docs/architecture/overview.md`: "Current state" still says only `platform` exists.
- `docs/architecture/scheduling.md`, "Deliberately not here": three lines name things the same
  file describes as built (matching and no-show notices, `teacher_absent`, the personal-data
  registry).
- The harness spec and plan, as above.

## Module boundaries

No change.

## Out of scope

- Any code, any fix to a finding, contacting staging, and any owner decision.
- The status of other shipped specs still marked approved or draft. The Phase C specs belong to
  `phase-c-exit-review`.
- `STATE.md`, `ISSUES.md`, the journal and `CLAUDE.md`: the conductor's. Proposed text goes in the
  hand-back.

## Test plan

No code, so no new test and no e2e flow (D3). The plan gives one check per claim, each with the
result that would change the verdict.

## Open questions

None.
