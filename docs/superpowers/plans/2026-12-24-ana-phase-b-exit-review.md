---
spec: docs/superpowers/specs/2026-12-24-ana-phase-b-exit-review-design.md
status: approved
---

Work only in `meta-ana-phase-b-exit-review`, branch `feat/ana-phase-b-exit-review`. No submodule
branch. Read submodule code with `git show <pin>:<path>`, with the pin from
`git ls-tree origin/master <sub>`. Do not contact staging and do not read `_ops/private/`.

There is no code, so there is no failing test to write first. Step 1 takes that place: every claim
gets a check that could overturn it, run before the ADR is written.

## Steps

1. [ ] **Re-check the evidence at current master.** Fetch and merge `origin/master`. Take the
   newest green `pull_request` CI run whose tree equals master's (compare `git rev-parse
   <sha>^{tree}`); a push run skips the tests. If none exists, use the newest green one and say
   which later changes it lacks. Save its log to the scratchpad. A line counts only if it shows a
   pass, not only a file name.

   | Claim | Check | Overturned if |
   | --- | --- | --- |
   | 1, walk | The closure note in the B1 spec and the 2026-09-03 records; `git log` on `kaleem/billing` since then | no record of a completed checkout |
   | 1, weekly | The newest scheduled `stripe-clock.yml` run on master: 5 tests passed | red, or fewer than 5 |
   | 2 | The matching, family-booking and booking flows show a tick | one missing, skipped or retried |
   | 3 | `call.spec.ts` "a student and a teacher see each other"; the 2026-09-07 record in `2026-W36` | either absent |
   | 4, 5 | All `report-form`, `report-views` and `report-panels` flows; the W51 line | one absent |
   | 6 | The tests the spec names passed; read `claim_slot`, `_rebook_quota` and `generate_sessions` in `scheduling/booking.py` and `sync_match_requests` in `matching.py` | a path creates a session for an unpaid student: verdict becomes not met, and the finding goes to the conductor before anything is written |
   | 7 | `timezone.spec.ts` ticked; read what its header says it does not prove | absent |
   | 8 | Read "Public API", the routes and the "not here" lists of the four docs against the code | a statement is false: fix it in step 3 |
   | 9 | "Contracts: N kept, 0 broken" | any broken |
   | 10 | The combined backend `TOTAL`, the dashboard "All files" line, and the per-file lines of the four modules; no `flaky` or retry in the e2e logs | a floor failed, or a file under the floor is not named |
   | 11 | `git grep` non-test, non-migration code for another module's `.models` and for `get_model(`; first confirm the search does find a module's own model imports | a hit |
   | Differences | Open each cited ADR, spec or doc line | the source does not say it |
   | Harness spec | PR #281 merged; runs 40138474790, 40138809216 and 40854125479 as the spec describes | any differs: leave it `in-progress` |
   | Five other specs | `status: shipped` and a closed date in each | any differs: confirm it shipped, then close it |
   | In progress | `git log origin/master` for the security work still in progress | some has landed: say so |

2. [ ] **Write `docs/adr/0087-phase-b-retrospective.md`** from `docs/templates/adr.md`, shorter
   than ADR-0081: about 120 lines.
   - `status: accepted`; `amends:` ADR-0046 (how parents rate) and the roadmap's Phase B exit
     criteria (lines 483 and 490).
   - Decision: "The criteria are met. Phase B stays open until the owner's visual review." Then the
     verdict table with the run link and SHAs, the criterion 6 paragraph, the differences table,
     and one line pointing to ADR-0082.
   - Two lists: what closes the phase (`hg-visual-review`), and what is owed without blocking it
     (the Arabic review, phone and iOS, the checkout walk again in the setup step, preview mode,
     credentials, production).
   - What the phase taught, from evidence only: the phase was called closed when billing was, while
     the criterion about reports was unmet; a gate that only a person can walk goes stale quietly;
     architecture docs drift when the unit that ships a feature does not remove "not here".
   - Alternatives: close now and carry the visual review as a residual, as ADR-0024 did (rejected:
     the programme makes it a blocking gate of this exit); hold the ADR until the review happens
     (rejected: the evidence would go stale).

3. [ ] **Correct the documents** the spec lists, and anything step 1 found in the four module docs.
   Change only false statements.

4. [ ] **Close the harness spec** and mark its 2026-10-19 plan `done`. Leave the text of both.

5. [ ] **Read it back.** Every file, test, run, PR and ADR named exists. No verdict is stronger
   than its evidence. No human gate is claimed. No host, address, account or weakness appears.

6. [ ] **Commit** with explicit paths:
   `docs: Phase B exit review and retrospective ADR`. Hand back with:
   - a proposed journal line and `STATE.md` line;
   - the checkout walk, for the setup-and-deployment checklist;
   - the criterion 6 behaviour (entitlement is not asked again when a teacher accepts or is
     assigned, or when a weekly time is claimed), for the conductor to decide whether it needs an
     `ISSUES.md` line;
   - `hg-visual-review` for Phase B, for the owner's batch. When it is done, a short follow-up
     amends the ADR and closes the phase.

## Gates

- `_tools/gitleaks-range.sh "${WT}" origin/master..HEAD` ends in "CLEAN".
- `git diff --stat origin/master...HEAD` lists only `docs/**`.
- No backend or dashboard gate, no migration, no e2e flow and no new D3 row: no code changes, and
  every flow cited already exists.

## Risks

- **The evidence goes stale before landing.** Other units are in the queue. If one touches
  billing, scheduling, assessment or analytics, repeat the matching checks of step 1.
- **CI logs expire.** The ADR quotes figures and test names, so it stands without the links.
- **ADR numbers.** 0087 is allocated. 0084 may be missing on master when this lands; do not
  reuse it.

## Verification

Step 1's table is the verification. The reviewer repeats criteria 1, 6 and 11 and one more row of
their choice from the sources, not from the ADR.
