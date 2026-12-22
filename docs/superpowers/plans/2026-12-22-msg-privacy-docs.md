---
spec: docs/superpowers/specs/2026-12-22-msg-privacy-docs-design.md
status: approved
---

Worktree: `meta-msg-privacy-docs` on `feat/msg-privacy-docs`, which already has
`feat/lb-gdpr-governance-docs` merged in. Meta only: no submodule worktree, code, migration,
dependency or env var, so no backend, dashboard or marketing gate and no e2e (D3: nothing
user-facing). Every change under `docs/decisions/` stays **uncommitted** (`hg-owner-commit`).

The checks are one-off bash kept in the scratchpad, not committed. Read submodule code with
`git show origin/main:<path>` or codegraph; check nothing out in the owner's trees.

## Steps

1. [x] **Merge first, while the tree is clean.** `git merge origin/master`; if
   `feat/lb-gdpr-governance-docs` has not landed and has moved, merge it again. Fetch backend,
   dashboard and infra `origin/main`. If a commit differs from the index's "Sources read",
   re-read the files this unit cites and record the new commit for these sections in the index.
   Check whether `backend/inbox/` is on `origin/main`: if so tag the real-time text
   `[C:backend/inbox/app.py]`, otherwise `[A:ADR-0050]`.
2. [x] **Write the checks and see them red** (`checks.sh`, braced variables):
   - `owed`: grep `owed: msg-privacy-docs` in `docs/decisions/`. Red now: DPIA, notice, RoPA
     (rows 11 and 13), terms. The index's "Gaps" line names the unit without the marker, so the
     check looks for that too.
   - `numbers`: a table of constant, file, expected value and the phrase the drafts use.
     `messaging/services.py`: `CHAT_RETENTION` 365 d, `MODERATION_RETENTION` 365 d,
     `UNSENT_BODY_RETENTION` 30 d, `UNSEND_WINDOW` 10 min, `GROUP_MAX_STUDENTS` 20.
     `messaging/policy.py`: `ADULT_AGE` 18. `engagement/leaderboard.py`: `MIN_BOARD_SIZE` 5,
     `TOP_N` 10. Each constant must have its value, and each phrase must be in a draft.
     Control: change one expected value, then one phrase in a scratch copy; both are reported.
   - `questions`: every "question N" or "questions N" in a draft has an entry N in the index.
     Control: a planted "question 99".
   - The six inherited from `2026-12-16-lb-gdpr-governance-docs.md` step 2 (`placeholders`,
     `entity`, `banner`, `ropa`, `retention`, `tags`), each with its control. They must be green
     before any edit; if one is not, report it and do not fix unrelated text.
3. [x] **Index:** questions 12 to 17 and the addition to question 2, worded as the spec has them.
   First, because the other files cite the numbers.
4. [x] **Retention schedule:** the chat row's clock and hold; a row for files in messages (with
   the message; at once on unsend or erasure; an older object version as the "Uploads" row says);
   a row for leaderboard stints, taken out of the shared points row.
5. [x] **RoPA rows 11 and 13:** proposed basis `[P:counsel to settle, questions 12 to 17]`;
   recipients (in a group, the other members and the parents of its under-18 members); security at
   control level; the real-time signal inside row 11 as built but not switched on. Then the
   notifier in the processors draft's "not counted" table.
6. [x] **DPIA Part 3:** the spec's twelve risks, numbered from 20; screening rows 1, 3, 4 and 7;
   risk 4 and section 4 point to it; blank sign-off rows. A control cited must be in the code
   today. Where a risk rests on the age an account states, cite question 1 and say no more.
7. [x] **Privacy notice**, written for a parent to read. The child paragraph says plainly who can
   read a child's messages, when that ends and when it does not. Then the preview notice and the
   terms line.
8. [x] **Index and README upkeep:** the "Gaps" line, the file list, the README hooks (the index
   hook says "eleven questions").
9. [x] **All checks green,** then gitleaks:
   `docker run --rm -v "${WT}/docs/decisions:/scan:ro" zricethezav/gitleaks:v8.30.1 dir /scan --redact --no-banner --exit-code 1`
   (the output must report a non-zero scanned size). Read the whole diff once against
   `ISSUES.md` and the merged specs for any gap not already public.
10. [x] **Hand-back.** `git status --short` lists only modified files under `docs/decisions/`;
    `git log origin/master..HEAD --no-merges` shows this unit's spec and plan commits, plus the
    governance unit's if it has not landed. State clearly that the drafts are **uncommitted and
    waiting for the owner**, list the paths, save a copy of `git diff -- docs/decisions` in the
    scratchpad and give its path, and propose the new wording for the three `ISSUES.md` entries
    (attachments, moderation retention, leaderboard).

## Risks

- **The governance drafts change while they land,** and git refuses to merge over uncommitted
  edits. Merge before editing (step 1). If they move later: save the diff as a patch, restore
  the files, merge, `git apply -3` the patch, and run the checks again.
- **The uncommitted text is lost.** The conductor keeps the worktree until the owner commits; the
  saved patch is the second copy.
- **A draft promises more than the code does,** for example that a parent's access always ends at
  18. The spec's fact list gives the limits; `numbers` and `tags` catch wrong values and dead
  paths, and the reviewer reads each sentence against its source.
- **A legal answer slips in as a fact.** Bases stay "proposed"; anything else is a question.
- **Disclosure in a public repository.** Step 9's read; specifics go only to
  `_ops/private/msg-privacy-docs.md`.
- **`msg-realtime` lands or is switched on before the owner commits.** Step 1 picks the source;
  "not switched on" is re-checked with the conductor at hand-back.

## Verification

Each step is done when its check goes from red to green; the unit, when all checks are green with
their controls shown red, gitleaks is clean on a non-zero scan, and the git state matches step 10.
Not applicable from D9: tests, coverage, e2e, staging, browser click-through (no code and nothing
deployable). The unit closes when the owner commits the drafts.
