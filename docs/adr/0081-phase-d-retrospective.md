---
number: 0081
title: Phase D (Breadth) retrospective — the phase stays open
status: accepted
date: 2026-12-23
approval: spec approved by the conductor (dec-spec-approval); the streak definition recorded here was approved by the owner on 2026-11-22
amends: ADR-0046 ("Not settled by this ADR", the streak definition) and the roadmap's Phase D exit criteria (`docs/superpowers/specs/2026-04-11-rebuild-roadmap-design.md`, lines 573 and 575)
related: ADR-0024 (the shape of a phase retrospective), ADR-0026 (coverage floors), ADR-0045 (execution model), ADR-0046, ADR-0050 (chat transport), ADR-0072 (group chats)
---

## Context

The roadmap asks for a walk of the exit criteria and a retrospective ADR at every phase exit
(trigger T1). Phase D, "Breadth", has five criteria (lines 573 to 577). The units this review
depends on are merged: `msg-attachments`, `msg-realtime`, `eng-dashboard-ui`, `eng-streaks`,
`eng-leaderboards` and `pay-statement-pdf`. The review is
`docs/superpowers/specs/2026-12-23-phase-d-exit-review-design.md`. It changes no code.

### The evidence

- **Code:** meta `master` at `97a8541` (backend `ff6d97e`, dashboard `1084d2f`).
- **CI:** run [51344635398](https://github.com/kaleem-lms/Kaleem/actions/runs/51344635398), a
  pull request run on `3d219f1`, whose tree is identical to `97a8541`. The push run on
  `97a8541` skips the tests because that tree was already verified. Every job that ran
  succeeded and the two deploy jobs were skipped. Playwright: 317 passed in three shards (106,
  107 and 104), none reported flaky. Backend: 8554 passed, 5 deselected. Dashboard: 4424 tests
  passed.
- **Staging:** the conductor's record of 2026-12-22 and 2026-12-23. This review did not contact
  staging.

### How a verdict is given

| Verdict | Needs |
| --- | --- |
| Met | A named test passed in the run above and exercises the criterion end to end, and nothing known stops it working on staging |
| Met as redefined | The same, against a wording that a recorded owner decision or an ADR changed |
| Not met | Anything else. This ADR names what closes it |

## Decision

**Phase D stays open.** Criteria 1 and 3 are not met.

### Exit criteria

| # | Criterion (roadmap, Phase D) | Verdict |
| --- | --- | --- |
| 1 | Student and teacher have a real conversation with image attachments | **Not met** |
| 2 | Student earns a badge after completing their 10th session (verified end-to-end) | **Met** |
| 3 | A 30-day streak is detected correctly across timezones | **Redefined; not met in one case** |
| 4 | A teacher sees their earnings for completed sessions, exported as PDF | **Met** |
| 5 | All new modules have docs + coverage + boundary check | **Met as redefined** (ADR-0026) |

#### 1. Conversation with image attachments: not met

- **CI.** The six flows of `messaging.spec.ts` and the four of `msg-attachments.spec.ts`
  passed. Among them, a photo the teacher sends is decoded in the student's browser before and
  after a reload, and a student under 18 is offered PDFs only, sends one, and the teacher opens
  its link. `test_access_matrix.py::test_who_can_attach_and_open` passed. CI stores files on
  local disk, not in a bucket.
- **Staging showed** text chat, delivered by polling within 10 seconds, with the real-time relay
  deployed, healthy and switched off.
- **Staging has not shown** any attachment. There is no uploads bucket yet, and without one the
  API refuses an upload with `storage_not_configured`. A person therefore cannot attach an
  image there. The bucket's origin is not in the dashboard's Content-Security-Policy `img-src`
  either, so under the enforced policy a photo would not draw in the thread even with a bucket:
  it would fall back to a file row. That small change is still owed.

**The agreed form of this criterion is narrower than the roadmap's words.** In a chat with a
student under 18, the student can send a PDF and never an image; only the teacher sends images
there. Adult students, parents and teachers can send both (`dec-safeguarding-under-18` option
1; the `msg-attachments` spec, approved by the owner on 2026-11-22). Groups have no
attachments.

#### 2. A badge for the 10th session: met

- **CI.** Both flows of `achievements.spec.ts` passed: a teacher closes the tenth lesson, the
  real worker awards the badge and it is there after a reload; and a linked parent sees it while
  an unlinked one does not. The first nine lessons are seeded in that flow.
  `test_engagement_badges_wiring.py::test_the_tenth_delivered_lesson_earns_lessons_10` closes
  out all ten through the real service. The event bus probe passed through the worker in all
  three shards.
- **Staging showed** the 14 badges listed, the "First Course Lesson" badge earned, and
  achievements open to the student and a linked parent and refused to others.
- **Staging has not shown** the tenth-lesson badge itself.

#### 3. Streaks across time zones: redefined, not met in one case

The roadmap's "30-day streak" cannot exist. The owner answered `dec-eng-streak` on 2026-11-22
(the `eng-streaks` spec, all eight recommended answers), and that is the definition:

- A streak is a run of **weeks**. A week runs Saturday to Friday in the student's own time zone,
  and a lesson belongs to the week of its scheduled start.
- A week with at least one delivered lesson **counts**.
- A finished week with no delivered lesson and at least one miss by the family (a student
  absence, or a cancellation by the family with less than 24 hours' notice) **breaks** the
  streak.
- A week with neither **freezes** it: it adds nothing and breaks nothing, with no limit on how
  many in a row. That covers a week with no lessons, and one whose lessons were all cancelled by
  the teacher, cancelled in time or never closed out.
- The current week counts as soon as it has a delivered lesson. A miss breaks nothing until the
  week has ended.
- The current and the longest streak are both kept. The student and a linked parent see them;
  teachers do not, and students are not compared.
- When staff rule that a lesson marked "student absent" was really the teacher's absence, that
  week **freezes** instead of breaking. A delivered lesson later ruled the same way keeps
  counting.
- Lessons from before the feature shipped get no backfill migration; the event log is replayed
  once, which reaches back 90 days.

**Across time zones: met.** In `test_streaks.py`, `test_week_of_lesson_matches_local_date`
passed in eight zones around every 2026 clock change and the new year, and
`test_weekly_same_local_time_across_year` passed its six cases (three zones with daylight
saving, a run of at least 60 weeks each). The tests in `test_engagement_streak_wiring.py`
passed.

**The teacher-absence rule: not met.** `sched-teacher-no-show` shipped the event
`scheduling.teacher_absence_upheld`. Engagement does not subscribe to it, so the
`student_absent` fact stays and that week can still break the student's streak. `ISSUES.md`
has the entry.

**Staging showed** a delivered lesson earning 15 points: 10 for the lesson and 5 for a week that
continued a streak. **Staging has not shown** a streak across time zones, a break or a freeze.

**Update, 2026-12-23: the code is now in place.** `eng-streak-upheld-absence` makes an upheld
absence freeze the week, pays the weeks a joined run completes and takes nothing back. Backend
tests cover it from the staff ruling to the streak. With it this criterion is met as redefined;
a freeze has not been seen on staging, because a week has to end first. The code part of
criterion 1 is also in place (`UPLOADS_ORIGIN`, `content-csp-upload-origin`): the phase now waits
on the bucket and its staging walk only.

#### 4. Earnings exported as PDF: met

- **CI.** The five flows of `earnings.spec.ts` passed. A teacher sees unpaid sessions and a paid
  month; a parent is refused; the paid month's statement downloads and its text is read back;
  and only the owning teacher can fetch it.
- **Staging showed** the PDF in English and in Arabic for a paid month, refused to others.
- Only a **paid** month has a PDF. The statement is for information, not a tax document. A name
  in a script the bundled fonts lack prints as empty boxes (`ISSUES.md`, accepted with the
  spec).

#### 5. Docs, coverage, boundary check: met as redefined

The redefinition is ADR-0026: coverage is a ratchet floor, not 100%.

- **Docs.** `docs/architecture/messaging.md`, `engagement.md` and `billing.md`. This review
  corrected statements in the first two that were no longer true.
- **Coverage.** Backend 99.33% against a floor of 97.8. The floor applies to the total; on their
  own, `engagement/points.py` (95.35%), `engagement/models.py` (97.26%) and `billing/models.py`
  (94.84%, shared by all of billing) are below it. Dashboard 98.69% lines, 96.58% branches and
  96.21% functions against floors of 96.73, 93.28 and 88.84.
- **Boundaries.** Import-linter: 35 contracts kept, 0 broken, the `messaging` and `engagement`
  contracts among them.

### Phase D items that shipped differently

| Roadmap | Shipped | Source |
| --- | --- | --- |
| Django Channels and WebSockets | A separate relay container, deployed and switched off; polling until then | ADR-0050 |
| Read receipts | The reader's own unread state; no "Seen" mark | Owner, 2026-10-25 (`ISSUES.md`) |
| Class group chats | Groups owned by one teacher | ADR-0072 |
| Per-class leaderboards | "Everyone" and "same level" boards, opt-in, aliases only | ADR-0046; `eng-leaderboards` spec, owner, 2026-11-22 |
| Badges defined in the Django admin | A reviewed catalogue file | `dec-admin-surface`; `eng-badges` spec |
| Engagement invoked by scheduling, assessment and curriculum | Scheduling and curriculum events only; nothing from assessment | `eng-more-sources` spec, owner, 2026-12-22 (answer 3) |

### What closes the phase

| Gap | Closed by |
| --- | --- |
| Images on staging (criterion 1) | In the final setup-and-deployment step: the uploads bucket, **and** its origin in the dashboard's CSP `img-src` (a small dashboard and infra change; setup checklist row 11, `ISSUES.md`). Then a staging walk: a teacher sends a photo and it draws in the student's thread with no policy violation in the browser console, the student opens it and answers, and an adult student sends one back |
| The upheld-absence streak (criterion 3) | A new small backend unit, proposed as `eng-streak-upheld-absence`, for the conductor to add to the programme |

When both are closed, a short follow-up amends this ADR and closes the phase.

### Owed, and not blocking this review

`hg-visual-review`, `hg-phone-pass`, `hg-arabic-review`, counsel's review, credentials, and
switching the chat relay on. The uploads bucket credential is the one of these that also keeps
criterion 1 open. **Not checked on staging** on 2026-12-22 or 2026-12-23: the leaderboard and
chat attachments.

## What the phase taught

- **A rule handed to another unit was dropped.** The `eng-streaks` spec gave the
  teacher-absence freeze to `sched-teacher-no-show`. That unit's spec never mentions streaks;
  the two were built side by side and merged on the same day, 2026-12-06. The hand-off lived in
  one `ISSUES.md` line under "Someday", and once that unit had shipped, no unit owned the rule.
- **A green CI run did not mean the criteria were met.** The run above is fully green while two
  criteria are not met: one because CI stores files on local disk, where staging needs a bucket,
  the other because no test covers the missing rule. Local disk also hides the `img-src` gap:
  local files are served from the API's origin, which the policy names.
- **Deferring every credential to the end has a price.** Criterion 1 cannot close before the
  setup-and-deployment step. The feature's code is merged, but the `img-src` change that goes
  with the bucket is not written yet.

## Alternatives considered

- **Close the phase and carry the two gaps as residuals**, as ADR-0024 did for Phase A.
  Rejected: the residual there was a check that had not been done. Here a person cannot do the
  thing the criterion describes.
- **Count CI as enough for criterion 1.** Rejected: the criterion is a real conversation, and on
  the only deployed environment an image cannot be sent.

## Consequences

- Phase D is not closed. `launch-go-no-go` depends on all four phase exits (ADR-0046), so it
  waits on the two gaps above. Other work goes on, because phases overlap (ADR-0045).
- The programme gains one small unit. The setup-and-deployment step gains one staging walk; the
  `img-src` change is already on its checklist.
- CI logs expire. The figures and test names above stand without the run link.
