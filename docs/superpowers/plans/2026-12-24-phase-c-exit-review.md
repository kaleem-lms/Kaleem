---
spec: docs/superpowers/specs/2026-12-24-phase-c-exit-review-design.md
status: approved
---

Work only in `meta-phase-c-exit-review`, branch `feat/phase-c-exit-review`. No submodule branch.
Read submodule code with `git show "${PIN}:<path>"`, with the pin from
`git ls-tree origin/master <sub>`. Contact no host and do not read `_ops/private/`. Scratch folder:
`phase-c-exit-review` inside the session scratchpad.

There is no code, so there is no failing test to write first. Step 1 takes that place: every claim
gets a check that could overturn it, run before the ADR is written.

## Steps

1. [x] **Re-check the evidence at current master.** Fetch and merge `origin/master`. Take the
   newest green `pull_request` CI run whose tree equals master's (`git rev-parse "${SHA}^{tree}"`);
   a push run skips the tests. If none exists, use the newest green one and say which later changes
   it lacks. A line counts only if it shows a pass, not only a file name.

   | Claim | Check | Overturned if |
   | --- | --- | --- |
   | 1, CI | `phase-exit-curriculum.spec.ts` ticked; read that it uploads a PDF and checks 3 units and 10 lessons after a reload | absent, or it uses a link |
   | 1, staging | The 2026-12-22 record in `2026-W52` and `curriculum.md`; the journal and `STATE.md` for a bucket set since | a bucket exists **and** a file walk is on record: then met |
   | 2 | The same flow asserts exactly one new notice; `assignment-notices.spec.ts` ticked | either absent |
   | 3, CI | `session-reminders.spec.ts`, every `test_reminders*.py` test and the `scheduling-send-session-reminders` cases of `test_beat_schedule_followups.py` passed; the entry is in `config/settings/base.py` | one absent |
   | 3, staging | #427 and #428 merged and their push runs deployed. The staging facts come from the conductor: cite them as the conductor's check, dated, and add nothing | the record differs from the spec |
   | 3, email | No record of a reminder email received from staging | a record exists: ask the conductor |
   | 4 | ADR-0046 section 1; no `TrialRequest` in the backend | the source does not say it |
   | 5, coverage | The combined backend `TOTAL`, the dashboard "All files" line, and the per-file lines of the three modules | a floor failed, or a file under the floor is not named |
   | 5, boundaries | "Contracts: N kept, 0 broken"; `git grep` in the three modules, non-test and non-migration, for another module's `.models` and for `get_model(`; first confirm the search finds a module's own imports | any broken, or a hit |
   | 5, docs | Read the public API, routes, kinds, timers and "not here" lists of the three docs against the code | a statement is false: fix it in step 3 |
   | Differences | Open each cited ADR, spec or doc line | the source does not say it |
   | Seven specs | PR merged; its main artefact is in the pinned code; no `hg-` gate on the unit in the v1 plan, and none its own text says is owed by it (two name a gate that belongs to other work: the upload primitive's consumers, the legal drafts) | any fails: leave that spec as it is and say so |
   | In progress | `git log origin/master` for `asm-report-notices` and `id-parent-unlink-notice` | landed: say so, and re-read the docs it changed |

2. [x] **Write `docs/adr/0089-phase-c-retrospective.md`** from `docs/templates/adr.md`, in the
   shape of ADR-0087 and no longer than it.
   - `status: accepted`; `amends:` the roadmap's Phase C exit criteria (line 545, by ADR-0026);
     `related:` ADR-0026, 0045, 0046, 0081, 0082, 0085, 0086, 0087.
   - Decision: "Phase C stays open." Then the verdict table with the run link and SHAs, one
     paragraph for criterion 3, the differences table, and one line pointing to ADR-0082.
   - Two lists: what closes the phase, and what is owed without blocking it.
   - What the phase taught, from evidence only: two criteria that name a real file and a real email
     cannot close while every credential waits for the last step; one label used for two things let
     "Phase C is closed" stand in the journal; a unit that calls something "owed, blocking nothing"
     can disagree with the rule used at the next exit.
   - Alternatives: count CI as enough for criteria 1 and 3 (rejected: criterion 3 names staging,
     and ADR-0081 refused it for the same bucket); close now and carry the parts as residuals, as
     ADR-0024 did (rejected: `hg-visual-review` blocks this exit anyway); wait for the credentials
     before writing (rejected: the evidence would go stale).

3. [x] **Correct the documents** the spec lists, and anything step 1 found. Change only false
   statements.

4. [x] **Close the seven specs** (`status: shipped`, `closed:` the merge date) and set their plans
   to `done`. Front matter only.

5. [x] **Read it back.** Every file, test, run, PR and ADR named exists. No verdict is stronger than
   its evidence. No human gate and no email is claimed. No host, address, account or weakness, and
   no severity, appears, and no other unit in build is named.

6. [x] **Commit** with explicit paths: `docs: Phase C exit review and retrospective ADR`. Hand back:
   - proposed journal and `STATE.md` lines (Phase C: what it waits on);
   - two rows for the setup-and-deployment checklist: the upload walk (upload a PDF, attach it to a
     lesson, download it as the student) and one reminder email for a session 24h15m out;
   - a question: how far ahead was the session in the 2026-12-24 staging check;
   - ADR-0049 and ADR-0059 still say `proposed` although CI enforces both; the conductor decides;
   - `ntf-beat-liveness`: its staging check has no record, so its spec was left open;
   - `hg-visual-review` for Phase C, for the owner's batch. When all three are done, a short
     follow-up amends the ADR and closes the phase.

## Gates

- `_tools/gitleaks-range.sh "${WT}" origin/master..HEAD` ends in "CLEAN".
- `git diff --stat origin/master...HEAD` lists only `docs/**`.
- No backend or dashboard gate, no migration, no e2e flow and no new D3 row: no code changes, and
  every flow cited already exists.

## Risks

- **The evidence goes stale before landing.** `id-parent-unlink-notice` is in the queue and touches
  notices. After any merge that touches content, curriculum, notifications or scheduling, repeat the
  matching checks of step 1.
- **CI logs expire.** The ADR quotes figures and test names, so it stands without the links.
- **ADR numbers.** 0089 is allocated. 0088 may be missing on master when this lands; do not reuse it.

## Verification

Step 1's table is the verification. The reviewer repeats criteria 1, 3 and 5 and one closed spec of
their choice from the sources, not from the ADR.
