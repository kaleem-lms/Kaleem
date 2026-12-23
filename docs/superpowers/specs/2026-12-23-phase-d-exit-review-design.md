---
name: phase-d-exit-review
phase: D
modules: [messaging (docs), engagement (docs), billing (docs)]
status: approved (conductor)
created: 2026-12-23
closed: null
---

## Goal

Walk the roadmap's five Phase D exit criteria against what is merged, with evidence, and write
the retrospective ADR the roadmap asks for at every phase exit (roadmap T1). Documentation only.

**Expected result: Phase D stays open.** Two things are not met (see Findings). The review names
what closes each one. It does not fix them and it does not close the phase.

## How a verdict is given

| Verdict | Needs |
| --- | --- |
| Met | A named test passed in the cited CI run and exercises the criterion end to end, and nothing known stops it working on staging |
| Met as redefined | The same, against a wording that a recorded owner decision or an ADR changed. The ADR names that decision |
| Not met | Anything else. The ADR names the unit or step that closes it |

Whoever writes the ADR opens each piece of evidence, and never copies a verdict from a unit's
close-out. What staging has not shown is stated next to the verdict.

## Findings to confirm

Read on 2026-12-23 at master `97a8541` (backend `ff6d97e`, dashboard `1084d2f`). The CI evidence
is run [51344635398](https://github.com/kaleem-lms/Kaleem/actions/runs/51344635398) on `3d219f1`,
whose tree is identical to `97a8541`. The push run on `97a8541` skips the tests, because that tree
was already verified. Staging facts are the conductor's records of 2026-12-22 and 2026-12-23.

| # | Criterion (roadmap, Phase D) | Verdict | Evidence |
| --- | --- | --- | --- |
| 1 | Student and teacher have a real conversation with image attachments | **Not met** | Text chat works in CI (`messaging.spec.ts`) and on staging, by polling every 10 s. In CI, a photo sent by the teacher is decoded in the student's browser (`msg-attachments.spec.ts`). On staging a file cannot be sent: there is no uploads bucket, so the API answers `storage_not_configured`. The bucket's origin is also not yet in the dashboard's CSP `img-src`, which the enforced policy would need to draw the photo |
| 2 | Student earns a badge after completing their 10th session (verified end-to-end) | **Met** | `achievements.spec.ts`: a teacher closes the tenth lesson, the real worker awards the badge, and it is there after a reload. The first nine are seeded there; `test_engagement_badges_wiring.py` closes out all ten. Staging showed the 14 badges and a different one being earned, not this one |
| 3 | A 30-day streak is detected correctly across timezones | **Redefined; not met in one case** | Below |
| 4 | A teacher sees their earnings for completed sessions, exported as PDF | **Met** | `earnings.spec.ts`: the lines, and the PDF read back. On staging: the PDF in English and Arabic for a paid month, refused for others. Only a paid month has a PDF |
| 5 | All new modules have docs + coverage + boundary check | **Met as redefined** (ADR-0026: ratchet floors, not 100%), once the stale lines below are fixed | `messaging.md`, `engagement.md`, `billing.md`. Backend coverage 99.33% against a floor of 97.8; below the floor on their own are `engagement/points.py` (95.35%), `engagement/models.py` (97.26%) and the shared `billing/models.py` (94.84%). Import-linter: 35 contracts kept, 0 broken |

**Criterion 1 is also narrower than the roadmap.** A student under 18 can send PDFs, never
images; images come from the teacher (`dec-safeguarding-under-18`, approved by the owner). Groups
have no attachments. The ADR records this as the agreed form.

**Criterion 3.** The owner's answer to `dec-eng-streak` (2026-11-22) makes a streak a run of
Saturday-to-Friday weeks with a delivered lesson, in the student's own zone. A "30-day streak"
therefore cannot exist. ADR-0046 left this open and no ADR records it yet, so this one does.

- *Across time zones: met.* `test_streaks.py` checks the week of a lesson in eight zones around
  every 2026 clock change and the new year, and a run of more than 60 weeks in three zones with
  daylight saving.
- *One approved rule is missing: not met.* When staff rule that a "student absent" lesson was
  really the teacher's absence, the week must freeze (`eng-streaks`, answer 7). It was left to
  `sched-teacher-no-show`, which shipped the event `scheduling.teacher_absence_upheld`.
  Engagement does not subscribe to it, so the student's streak stays broken. `ISSUES.md` has the
  entry under "Someday", and no unit owns it.

**What closes the phase:**

| Gap | Closed by |
| --- | --- |
| Images on staging (1) | In the final setup-and-deployment step: the uploads bucket and its origin in the dashboard's CSP `img-src` (a small dashboard and infra change). Then a staging walk: a teacher sends a photo and it draws in the student's thread with no policy violation, the student opens it and answers, and an adult student sends one back |
| The upheld-absence streak (3) | A new small backend unit, proposed as `eng-streak-upheld-absence`. The conductor adds it to the programme |

**Phase D items that shipped differently.** The ADR lists each with its source:

| Roadmap | Shipped | Source |
| --- | --- | --- |
| Django Channels and WebSockets | A separate relay container, deployed and switched off; polling until then | ADR-0050 |
| Read receipts | The reader's own unread state; no "Seen" mark | Owner, 2026-10-25 (`ISSUES.md`) |
| Class group chats | Groups owned by one teacher | ADR-0072 |
| Per-class leaderboards | "Everyone" and "same level" boards, opt-in, aliases only | ADR-0046 |
| Badges defined in the Django admin | A reviewed catalogue file | `dec-admin-surface` |

**Not checked on staging** in these two days: the leaderboard and chat attachments.

**Owed, and not blocking the review:** `hg-visual-review`, `hg-phone-pass`, `hg-arabic-review`,
counsel's review, credentials, and switching the chat relay on. The bucket credential is the one
item that also keeps criterion 1 open.

## User flow, data model, API, frontend

None. No code, migration, endpoint or screen changes.

**Personal data (ADR-0023):** none. The ADR names no person or account.

## Documentation changes

- `docs/adr/NNNN-phase-d-retrospective.md`: the criteria, the differences, what closes the phase,
  the owed list, and what the phase taught. It says "Phase D stays open".
- `docs/adr/0046-v1-roadmap-reconciliation.md`: under "Not settled by this ADR", the streak line
  points to the new ADR.
- `ISSUES.md`: the upheld-absence entry moves to "Blocks a phase close" and names the proposed
  unit; one new entry there for attachments on staging, and the existing `img-src` entry moves up
  beside it.
- `docs/architecture/engagement.md`: "Not here yet" still waits for a unit that has shipped
  without that change, and calls badges and the streak screen future work. The leaderboard's
  privacy text is described as owed; the draft is written and counsel's review is owed.
- `docs/architecture/messaging.md`: the same correction for the attachments' privacy text.

## Module boundaries

No change.

## Out of scope

- Fixing the streak gap, configuring the bucket or switching the relay on.
- Contacting staging.
- Closing the Phase D unit specs: `hg-arabic-review` holds them.
- The other phase reviews, coverage floors, `STATE.md` and the journal (the conductor's).

## Test plan

No code, so no new test and no e2e flow (D3). The plan lists one check per claim, each with the
result that would change the verdict.

## Open questions

None. The conductor approves this spec: it changes no product behaviour, pricing, legal text or
handling of children's data (`dec-spec-approval`). The streak definition it records is one the
owner already approved.
