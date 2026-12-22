---
spec: docs/superpowers/specs/2026-12-22-cur-phase-exit-walk-design.md
status: in-review
---

- Dashboard: `dashboard-cur-phase-exit-walk`, branch `feat/cur-phase-exit-walk`, off
  `origin/main`. One new file.
- Meta: `meta-cur-phase-exit-walk`, same branch name.
- Backend: no change and no branch. The local e2e run and the mutation checks need a
  throwaway detached worktree of `origin/main`.

The features already exist, so the test cannot start red for lack of code. The mutation checks
in step 3 are what show it can fail.

## Steps

1. [x] **Build half of the flow** (`dashboard/e2e/phase-exit-curriculum.spec.ts`). One test,
   "a 3-unit, 10-lesson course with resources, and the student is told", `timeout: 60_000`,
   with `test.step` for each stage so a failure names it. Keep the config's default retries.
   - Header comment in the style of its siblings: the spec, the accounts, why the file name
     matters for sharding, what it does not cover.
   - `booked` signs in. Read the first page of `notifications/` with `page.request` and keep
     the row ids. Take the API address from the `identity/me/` response, as
     `assignment-notices.spec.ts` does.
   - `teacher` signs in and uploads `e2e/files/worksheet.pdf` under a unique title.
   - Create the course (unique title) and add "Exit unit 1" to "Exit unit 3" and
     "Exit lesson 1" to "Exit lesson 10" (4, 3, 3), driven by one constant.
   - Attach the PDF to each lesson: open "Resources for <lesson>", press
     "Add <pdf> to <lesson>", wait for "Resources updated", close.
   - Reload, then assert:
     - the `h3` texts and the `h4` texts equal the constant, in order;
     - each lesson has a button named exactly "Resources for <lesson>, 1 attached";
     - on `/curriculum`, the course's row says "3 units" and "10 lessons".
   - Use `exact: true` on every lesson name: "Exit lesson 1" is inside "Exit lesson 10".

2. [x] **Assign half, and clean-up.**
   - Assign "Exit lesson 5" (unit 2) to `ACCOUNTS.booked.name` in the dialog. Save, and wait
     for the dialog to close.
   - `booked` signs in again. Among the first page of `notifications/`, exactly one row
     has a new id and the title `ASSIGNMENT_NOTICE_TITLES.studentLessons` (import it from
     `accounts/assignment-notices.ts`), and its link is `/curriculum`.
   - Open the bell and follow the newest item with that title. Expect the "Your lessons"
     heading.
   - Inside the list item for this course: "Exit unit 2" and "Exit lesson 5" are visible
     and "0 of 1 lesson done" is shown. Open the lesson: its Resources list holds the PDF and
     its Download button is there. Only then assert that the other two units have count 0.
   - `teacher` deletes the course, then the PDF. Wait for each DELETE response (204) before
     navigating, as `curriculum-resources.spec.ts` explains. The course is gone from the list
     after a reload.

3. [x] **Run it, then break it.** Copy `_ops/e2e-resources-library.sh` to a script for this
   unit, with its own container names, ports and worktrees, and the current gate image. The
   flow needs no mailpit and no Celery worker, because the bell row is written in the assign's
   transaction.
   - Green twice in a row without a reseed, and record the duration.
   - In the throwaway backend worktree, one at a time, then restore:

     | Broken | Must go red at |
     | --- | --- |
     | the `notify_lessons_assigned` call in `assign_lessons` | the one new bell row |
     | `attach_lesson_resource` answering without storing the row | "1 attached" after the reload |

   - `playwright test --list --shard=2/2` includes the new file, and shard 1's list does not.

4. [x] **Docs** (meta).
   - `docs/architecture/curriculum.md`:
     - a "Phase C exit" section: the three criteria from the spec, the proof for each, and
       the owed table. Write staging as "not walked yet"; the conductor updates it.
     - Boundaries: `curriculum` also calls `notifications.services`, held by the contract
       "curriculum does not reach past notifications' public API" (ADR-0059).
     - "Deliberately not here": remove the assignment-notices bullet, and stop pointing to
       `cur-assignment-notifications` for telling students about a new attachment, which it
       left out.
   - `docs/architecture/content.md`: remove notices on assign from "Not here". Check its
     boundaries text against the contracts in `pyproject.toml` too.
   - `CLAUDE.md` D3 table (the row text goes in the hand-back; the conductor inserts it): one row, `curriculum`/`content` — Phase C exit flow, saying what it
     covers and does not. Check for a repeated row label after merging master.
   - `ISSUES.md`: one line. Shard 1 of the e2e job ran 8.1 to 8.5 minutes against the
     9-minute limit on 2026-12-22, so the next few specs that sort before `messaging` will
     cross it; add a third shard.

5. [x] **Gates and hand-back.** Set this plan's status to `in-review`.

No migration, no dependency change, no new route, no translation.

## Gates

- `_tools/dashboard-gate.sh "${WT}"` in full. It does not lint or type-check `e2e/`
  (`ISSUES.md`), so step 3 is the real check of the new file.
- `_tools/gitleaks-range.sh` on both branches.
- CI's `e2e` job is the authority. Find the new file's name in shard 2's log, passed without a
  retry, and note both shards' times.

## Staging walk (conductor, after landing)

Hold the staging lock, with no merges during the walk. Record pass or fail for each step.

1. Seed the pool as `docs/runbook/staging-pool.md` describes, with
   `--unit cur-phase-exit-walk`.
2. Sign in to the staging dashboard as `pool.cur-phase-exit-walk.student@pool.kaleem.test`.
   Open the bell and note how many "New lessons were shared with you" items there are
   (0 on a first run). Sign out.
3. Sign in as `pool.cur-phase-exit-walk.teacher@pool.kaleem.test`. On **Resources**, press
   **Add link**: title `Exit walk link`, web address `https://example.com/exit-walk`. It
   appears under "Your resources", and is still there after a reload.
4. On **Curriculum**, create the course `Exit walk course`, subject Arabic. Add `Exit unit 1`,
   `Exit unit 2` and `Exit unit 3`. Add `Exit lesson 1` to `4` to unit 1, `5` to `7` to unit 2
   and `8` to `10` to unit 3.
5. On each of the ten lessons, open **Resources** and add `Exit walk link`.
6. Reload. Expect 3 units and 10 lessons in order, each lesson with 1 resource. The course
   list says "3 units" and "10 lessons".
7. Open the course in Arabic at 320px wide, in the light and then the dark theme. Expect
   right-to-left layout, no sideways scroll and nothing cut off. Keep a screenshot of each,
   then return to English and full width.
8. Press **Assign** on `Exit lesson 5`, tick `Pool Student cur-phase-exit-walk`, and save.
   Sign out.
9. As the student, expect exactly one more "New lessons were shared with you" than in step 2.
   Follow it. **Your lessons** shows `Exit walk course` with `Exit unit 2` and `Exit lesson 5`
   only. Open the lesson: `Exit walk link` is there, and **Open** points to the address from
   step 3. Repeat step 7's Arabic, 320px and theme check on this page.
10. As `pool.cur-phase-exit-walk.parent@pool.kaleem.test`, open **Curriculum**. The same lesson
    and link are there, with no Done button and nothing to edit. The bell has no
    lesson notice, because parents are told by email only.
11. Clean up as the teacher: delete `Exit walk course`, then `Exit walk link`. The student's
    page then says "No lessons yet. Your teacher assigns them here."
12. Record the result in the week's journal, change "not walked yet" in `curriculum.md` to the
    date and result, and set the spec to `shipped` and this plan to `done`.

Not walked on staging: a file upload (no bucket yet) and the emails (`.test` addresses receive
none). Both are in the spec's owed table.

If a step fails: stop, keep the screenshot and the failing request, and do step 11. A failure in
steps 3 to 9 means a criterion is not met, and `phase-c-exit-review` waits for the fix.

## Risks

- **Time limit.** Another unit's spec landing first can move the shard boundary. Check the
  `--list` output again at freshness. If either shard would pass 8.5 minutes, tell the conductor
  before landing. Raising the limit needs an ADR.
- **Shared accounts.** A run that dies midway leaves a course, a PDF and one assignment on
  `teacher` and `booked`. No later spec in shard 2 counts either, and the next
  seed removes them. Search again at freshness for a new spec that does.
- **Local parallel runs.** Playwright runs several workers outside CI, and the curriculum specs
  share these accounts. Run this file alone, or with `--workers=1`.
- **The walk happens after landing.** The unit is not closed until step 12 is done.

## Verification

- Steps 1 and 2: the flow is green locally, twice.
- Step 3: both mutations go red at the named assertion.
- Step 4: each changed sentence is checked against `pyproject.toml` or the code it describes.
- The whole: the CI run and the staging walk.
