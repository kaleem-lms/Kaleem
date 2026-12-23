---
spec: docs/superpowers/specs/2026-12-23-phase-d-exit-review-design.md
status: approved
---

Work only in `meta-phase-d-exit-review`, branch `feat/phase-d-exit-review`. No submodule branch.
Read submodule code with `git show <pin>:<path>`, where the pin comes from
`git ls-tree origin/master <sub>`.

There is no code to test first. Step 1 takes that place: every claim gets a check that could
overturn it, and it runs before the ADR is written.

## Steps

1. [ ] **Re-check the evidence at current master.** Fetch, merge `origin/master`, and take the
   newest green `pull_request` CI run whose tree equals master's
   (`git diff --stat <run head> origin/master` prints nothing). A push run is no use: it skips the
   tests. If no such run exists, use the newest green one and say which later changes it lacks.
   Save its log to the scratchpad. A line counts only if it shows a pass, not just the file name.

   | Claim | Check | Overturned if |
   | --- | --- | --- |
   | 1, CI | All `messaging.spec.ts` and `msg-attachments.spec.ts` flows show a tick in the e2e log | one is missing, skipped, or passed only on retry |
   | 1, under-18 rule | `attachment_families` in `kaleem/messaging/policy.py`; `test_who_can_attach_and_open` passed | an under-18 student may send an image |
   | 1, staging | The conductor's record. Do not contact staging | the bucket is configured, its origin is in `img-src` and the walk is recorded: the verdict becomes met |
   | 2 | Both `achievements.spec.ts` flows; `test_the_tenth_delivered_lesson_earns_lessons_10`; "event bus probe ok" | any is absent |
   | 3, zones | `test_week_of_lesson_matches_local_date` (8 zones), `test_weekly_same_local_time_across_year` (6 cases) and `test_engagement_streak_wiring.py` passed | any is absent |
   | 3, gap | `git grep -n -i upheld <backend pin> -- kaleem/engagement` finds only a test about points, no subscription | a handler subscribes: the gap is closed and the verdict becomes met as redefined |
   | 4 | All five `earnings.spec.ts` flows; the conductor's record of the staging PDF | any is absent |
   | 5, coverage | The backend `TOTAL` line, "Required test coverage … reached", and the per-file lines for `messaging`, `engagement`, `billing/{models,earnings,payouts,statements}.py`; the dashboard "All files" line | a floor failed, or a file sits below the backend floor without being named |
   | 5, boundaries | "Contracts: N kept, 0 broken", and the `messaging` and `engagement` contracts are among them | any is broken or absent |
   | 5, docs | Read `messaging.md`, `engagement.md` and the payout sections of `billing.md` against the code: tables, endpoints, "Not here" lists | a statement is false: fix it in step 3 |
   | Differences table | Open each cited ADR, decision or `ISSUES.md` line | the source does not say it |

   Units in the queue can move this evidence: `msg-unsent-file-hold` changes what happens to an
   unsent attachment. If it has landed, read its architecture text too.

2. [ ] **Write the ADR**, `docs/adr/0081-phase-d-retrospective.md`, from `docs/templates/adr.md`
   and in the shape of ADR-0024. 0080 is taken by a unit in the queue; the conductor confirms the
   number at landing.
   - `status: accepted`; `amends:` ADR-0046 ("Not settled": the streak definition) and the
     roadmap's Phase D exit criteria (lines 573 and 575).
   - Decision: "Phase D stays open", then the criteria table with the run link and commit SHAs, the
     staging record with its dates, and what staging has not shown.
   - The streak definition, stated once and in full.
   - The differences table, what closes the phase, and the owed list.
   - What the phase taught, from the evidence only. The clearest one: a rule approved in one
     unit's spec and handed to another was dropped when that unit shipped.
   - Alternatives: close the phase with residuals, as ADR-0024 did (rejected: the residual there
     was a check, here a person cannot do the thing); treat CI as enough for criterion 1.

3. [ ] **Correct the documents** the spec lists: ADR-0046, `ISSUES.md`, `engagement.md`,
   `messaging.md`, and anything step 1 found in `billing.md`. Change only false statements.

4. [ ] **Read it back.** Every file, test, run and ADR named in the new text exists. No verdict is
   stronger than its evidence. Nothing goes beyond what `ISSUES.md` already says in public about a
   weakness, and no staging account is named.

5. [ ] **Hand back.** Commit with explicit paths:
   `docs: Phase D exit review and retrospective ADR`. Ask the conductor to:
   - add `eng-streak-upheld-absence` to the programme, before `phase-d-exit-review` can close the
     phase and so before `launch-go-no-go`;
   - add the attachments walk to the setup-and-deployment checklist;
   - update `STATE.md` and the journal.

   When both gaps are closed, a short follow-up amends the ADR and closes the phase.

## Gates

- `_tools/gitleaks-range.sh "${WT}" origin/master..HEAD` ends in "CLEAN".
- `git diff --stat origin/master...HEAD` lists only `docs/**` and `ISSUES.md`.
- No backend or dashboard gate, no migration and no e2e flow: no code changes. The D3 table needs
  no new row, because every flow cited already has one.

## Risks

- **The evidence goes stale before landing.** Repeat step 1's log checks if a `messaging`,
  `engagement` or `billing` change lands first.
- **CI logs expire.** The ADR quotes the figures and test names, so it stands without the link.
- **The phase stays open for a while.** The bucket waits for the final setup step. That blocks
  launch, not other units (ADR-0045 lets phases overlap).

## Verification

Step 1's table is the verification. The reviewer repeats at least the two "not met" rows and one
"met" row from the sources, not from the ADR.
