---
number: 0087
title: Phase B (Happy path) retrospective — the criteria are met, the phase stays open
status: accepted
date: 2026-12-24
approval: spec approved by the conductor (dec-spec-approval)
amends: ADR-0046 ("Not settled by this ADR", how parents rate) and the roadmap's Phase B exit criteria (`docs/superpowers/specs/2026-04-11-rebuild-roadmap-design.md`, lines 483 and 490)
related: ADR-0024 (the shape of a phase retrospective), ADR-0026 (coverage floors), ADR-0034 (our own video), ADR-0045 (execution model), ADR-0081 (Phase D), ADR-0082 (OWASP review)
---

## Context

The roadmap asks for a walk of the exit criteria and a retrospective ADR at every phase exit
(trigger T1). Phase B, "Happy path", has eleven criteria (lines 481 to 491). The review is
`docs/superpowers/specs/2026-12-24-ana-phase-b-exit-review-design.md`. It changes no code.

The journal of 2026-09-04 (`2026-W36`) records Phase B as closed, when billing was finished.
The same journal later records that reports did not exist yet, so the criteria were not met
then. This ADR replaces that statement.

### The evidence

- **Code:** meta `master` at `53025db` (backend `75c7845`, dashboard `1fba16f`).
- **CI:** run [51643329607](https://github.com/kaleem-lms/Kaleem/actions/runs/51643329607), a
  pull request run on `8273743`, whose tree is identical to `53025db`. Playwright: 328 passed in
  three shards (110, 109, 109), none flaky or retried. Backend: 9,429 passed in four shards.
  Dashboard: 4,573 unit tests passed.
- **Stripe:** the weekly run
  [51565369012](https://github.com/kaleem-lms/Kaleem/actions/runs/51565369012) of 2026-12-24,
  5 passed.
- **Staging:** dated records in the journal and the specs. This review did not contact staging.

### How a verdict is given

| Verdict | Needs |
| --- | --- |
| Met | A named test passed in the cited CI run and exercises the criterion, and nothing known stops it working on staging |
| Met as redefined | The same, against a wording that an ADR changed |
| Met on a recorded walk | CI cannot reach it (ADR-0027). A dated staging walk is on record, with what has changed since |
| Not met | Anything else |

## Decision

**The criteria are met. Phase B stays open until the owner's visual review
(`hg-visual-review`), which has not happened.**

### Exit criteria

| # | Criterion (roadmap, Phase B) | Verdict | Evidence |
| --- | --- | --- | --- |
| 1 | A real Stripe test payment flows end to end (test mode) | **Met on a recorded walk** | Subscribe, checkout, portal and cancel were walked twice on staging on 2026-09-03 and matched Stripe (closure note of `2026-07-09-billing-subscriptions-design.md`). **Not repeated since, and billing has changed since.** The weekly `stripe-clock.yml` run proves payment, failed renewal and loss of access against real Stripe, but it seeds the subscription and does not drive checkout |
| 2 | A student books a real session in a teacher's slot | **Met** | `matching.spec.ts` (a teacher accepts), `family-booking.spec.ts` (a parent, and a student with two subjects, claim weekly times and the quota moves), `booking.spec.ts` (the sessions exist) |
| 3 | A real Zoom meeting is created and joinable | **Met as redefined** (ADR-0034: our own 1-on-1 call, no Zoom) | `call.spec.ts`, "a student and a teacher see each other". CI has no relay; a relayed call with real media was verified on staging on 2026-09-07 (`2026-W36`) |
| 4 | Teacher completes the session and writes a report with typed content | **Met** | `report-form.spec.ts`: closing as Delivered opens the form, a missing field is refused by the server, a filed report persists. On staging a teacher's report survived a reload (`2026-W51`) |
| 5 | Student and parent see the report | **Met** | `report-views.spec.ts` and `report-panels.spec.ts`, both roles |
| 6 | Entitlement enforcement blocks unpaid users from booking | **Met** (backend tests only) | See below |
| 7 | Teacher in Cairo, student in London: displays correctly to both | **Met** | `timezone.spec.ts`. It proves the browser's zone, not a zone saved on the profile |
| 8 | Architecture docs for `billing`, `scheduling`, `assessment`, `analytics` | **Met** | All four exist. Statements that were no longer true in the first three are corrected with this ADR |
| 9 | `import-linter` passes | **Met** | 35 contracts kept, 0 broken |
| 10 | 100% coverage, e2e green | **Met as redefined** (ADR-0026: ratchet floors) | Backend 99.28% (floor 97.8). Dashboard 98.69% lines, 96.73% branches, 95.91% functions (floors 96.73, 93.28, 88.84). e2e as above |
| 11 | No direct cross-module model imports | **Met** | The "does not reach past" contracts, `analytics/tests/test_boundaries.py`, and a search of non-test, non-migration code that found none |

**Criterion 6.** No match request is opened for an unpaid student
(`test_an_unentitled_student_gets_no_request`), and no session is created for them
(`test_an_unentitled_student_generates_nothing`; a rebook also needs a unit of the cycle's
quota). `test_entitlement.py` covers who counts as paid; a failed renewal still counts while
Stripe is retrying. The rule acts when a request is opened and when sessions are created, not
when a teacher accepts or is assigned, or when a weekly time is claimed: a student whose plan
has lapsed can hold a weekly time, and gets no sessions until they pay. No e2e flow signs in as
an unpaid student.

**Criterion 10.** The floor applies to the total. In the four modules these files are below it
on their own: `billing/models.py` (94.84%), `scheduling/models.py` (96.23%), and the fixture
commands `seed_e2e_payouts`, `seed_e2e_absence`, `seed_e2e_assessment_lessons`,
`seed_e2e_badge_lesson`, `seed_e2e_close_out`, `seed_e2e_earnings_lessons`, `seed_e2e_matching`
and `seed_e2e_oversight_lessons` (93.85% to 97.40%).

**Security (roadmap R10).** The OWASP Top 10 pass this exit asks for is ADR-0082, which holds
the security record. `id-parent-sign-in-scope` (#421) and `cur-ended-teacher-freeze` (#422)
landed after it, and the conductor recorded a staging check of both on 2026-12-24.
`id-staff-second-factor` (ADR-0084, #424) landed after them. Further hardening work is in
progress, not done. As ADR-0082 says, findings are handled privately and this record neither confirms nor
denies any.

### Phase B items that shipped differently

| Roadmap | Shipped | Source |
| --- | --- | --- |
| Zoom, created by Celery on confirmation | Our own call; the room is made at first join | ADR-0034, ADR-0035, `scheduling.md` |
| The student picks a teacher's slot | The student is matched to a teacher, then claims a weekly time | The C1 and C2 specs, ADR-0033 |
| Parents rate at month boundaries | One rating per family per session, by the student or a parent | `asm-d-parent-rating`, answered by the owner on 2026-12-16 (`asm-ratings` spec) |
| Average rating shown per role | A teacher's average, withheld below a threshold; ratings of students are for staff | `asm-ratings` spec |
| The streak on the student dashboard | Built by `eng-dashboard-ui` (#385), counted in weeks | ADR-0081 |
| Times shown in the profile's zone | Times on screen are in the browser's zone | `timezone.spec.ts` header |
| Preview mode before any Phase C spec | Suspended; still to run | ADR-0045 |

### What closes the phase

`hg-visual-review`: the owner looks at the role dashboards and the phase-exit screens in both
themes, right to left and on a phone. A short follow-up then amends this ADR.

### Owed, and not blocking

`hg-arabic-review`; the phone and iOS checks (there is no Apple device in this project); the
checkout walk again in the setup-and-deployment step; preview mode; real credentials;
production. None of these is claimed here.

## What the phase taught

- **The phase was called closed when billing was.** The criterion about reports was still unmet.
- **A gate that only a person can walk goes stale quietly.** The one end-to-end checkout walk is
  from 2026-09-03. Billing has changed many times since and nothing re-runs it.
- **Architecture docs drift when the unit that changes a feature leaves the old statement.**
  `billing.md` still said a subscription in retry could not book, a rule reversed on
  2026-08-13. `scheduling.md` listed built features under "Deliberately not here".

## Alternatives considered

- **Close the phase now and carry the visual review as a residual**, as ADR-0024 did for Phase
  A. Rejected: the programme makes that review a blocking gate of this exit.
- **Write this ADR after the review.** Rejected: the evidence would go stale.

## Consequences

- Phase B is not closed. `launch-go-no-go` depends on all four phase exits (ADR-0046), so it
  waits on the review. Other work goes on, because phases overlap (ADR-0045).
- The launch shape is not reopened: the full v1 ships first (ADR-0045, ADR-0046).
- CI logs expire. The figures and test names above stand without the run links.
