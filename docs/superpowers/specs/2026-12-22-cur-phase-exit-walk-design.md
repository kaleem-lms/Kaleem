---
name: cur-phase-exit-walk
phase: v1 (wave 6, curriculum stream)
modules: [e2e, curriculum (docs), content (docs)]
status: approved (conductor, 2026-12-22)
created: 2026-12-22
closed: null
---

## Goal

Prove the roadmap's Phase C exit criteria for `content` and `curriculum` at the size the
roadmap names, in one browser flow and one staging walk, and record what stays owed. The
result feeds `phase-c-exit-review`. This unit adds a test and documentation. It changes no
product code.

The criteria (roadmap, Phase C) and who covers them:

| Criterion | Covered here |
| --- | --- |
| A teacher builds a 3-unit course with 10 lessons referencing uploaded resources | Yes |
| Assigning a lesson notifies the student | Yes |
| New modules have architecture docs, green coverage (the roadmap says 100%; ADR-0026 replaced that with ratchet floors) and e2e, and pass import-linter | For `content` and `curriculum` only |
| The 24-hour session reminder | No: `ntf-reminders`, then `phase-c-exit-review` |
| Trial sessions | No: cut (ADR-0046) |

**What exists** (backend `9c729bf`, dashboard `2f909d3`). Every piece is built and has its own
e2e flow: the builder (`curriculum.spec.ts`), attachments and their download
(`curriculum-resources.spec.ts`), assignment (`curriculum-assignment.spec.ts`), completion
(`curriculum-completion.spec.ts`) and the notices (`assignment-notices.spec.ts`).

**What no test shows:**

- a course bigger than one unit and two lessons, built through the screens;
- a resource on every lesson of a course;
- the notice following from an assign made in the dialog (the notices flow posts to the API,
  for a seeded lesson);
- the whole chain in one run.

## User flow

One flow, on the existing accounts `teacher` and `booked`:

1. The teacher uploads a PDF on `/resources`.
2. On `/curriculum` they create a course, add 3 units, add 10 lessons (4, 3 and 3), and
   attach the PDF to each lesson, all through the dialogs.
3. After a reload the builder shows the 3 units and 10 lessons in order, each with one
   resource attached, and the course list says "3 units" and "10 lessons".
4. They assign one lesson, from the middle unit, to the student.
5. The student has exactly one new "New lessons were shared with you" in the bell. Following
   it opens "Your lessons", where this course shows that one lesson, with the PDF ready to
   download, and none of the other nine.
6. The teacher deletes the course and the PDF.

Error cases are not walked: each has its own test in the specs above.

## Data model delta

None. No migration.

## API delta

None.

## Frontend

No source change. One new file, `dashboard/e2e/phase-exit-curriculum.spec.ts`.

## Module boundaries

No import or contract changes. The existing contracts on `curriculum` and `content` are
the evidence for the import-linter criterion.

Docs brought up to date, because the criterion asks for honest architecture docs:

- `docs/architecture/curriculum.md`: a short "Phase C exit" section (criterion, proof,
  owed). The Boundaries section leaves out the `notifications` edge and its contract
  (ADR-0059). "Deliberately not here" still lists assignment notices, which have shipped.
- `docs/architecture/content.md`: "Not here" still lists notices on assign.

## Design decisions

- **Shared accounts, no new seed.** `teacher` already teaches `booked`. The dedicated notices
  trio is reserved for its own flow by its fixture contract. Titles are unique per run, and
  the bell is compared by row id before and after, so the flow can be retried and re-run
  without a reseed.
- **The file name decides the shard.** Playwright splits the suite in file order. On
  2026-12-22 shard 1 took 8.1 to 8.5 minutes of its 9-minute limit, and shard 2 took 6.9
  to 7.3. `phase-exit-curriculum` sorts into shard 2. `curriculum-exit` would go into shard 1,
  which has no room.
- **Built through the screens, not the API.** The criterion is that a teacher can build it.
  In the last CI run, building and deleting a one-unit course took 3.7 s, so this flow
  should take about 20 s. Its limit is 60 s.
- **"Uploaded" is proven in CI only.** Staging has no uploads bucket yet, so the walk there
  uses a link resource. The upload stays owed until the bucket exists.

**Personal data (ADR-0023):** none. The flow and the walk use synthetic accounts and invented
titles.

## Out of scope

- Any product change. If the walk finds a defect, it goes to `ISSUES.md`, or back to the
  conductor if it breaks a criterion.
- The reminder criterion and the Phase C retrospective ADR (`phase-c-exit-review`).
- Rebalancing the e2e shards. It gets an `ISSUES.md` line.
- Coverage floors (`dec-floor-ownership`).

## Test plan

- The flow above passes in CI, and locally in an e2e slot.
- It goes red when each of these is broken on purpose: the notice call in `assign_lessons`,
  and storing an attachment.
- **Not covered by the flow:** the downloaded bytes, the parent's view and email, completion,
  and Arabic (each has its own spec); a real bucket; a real mail provider; any browser but
  Chromium.
- **Staging walk**, run by the conductor after landing with this unit's pool accounts. The
  exact steps are in the plan. It adds what CI does not show: the deployed site, the
  full-size course in Arabic at 320px in both themes, and the parent's page.

**Owed after this unit, blocking nothing:**

| Owed | When |
| --- | --- |
| Uploading a PDF, attaching it and downloading it on staging | Uploads bucket credentials (final setup step) |
| `hg-phone-pass` | The owner's phone session |
| `hg-arabic-review` | The owner's Arabic review |
| The assignment email in a real inbox | Mail credentials, with `hg-mail-client-render` |

## Open questions

None. The conductor approves this spec: it touches no product behaviour, pricing, money, legal
text or children's data (`dec-spec-approval`).
