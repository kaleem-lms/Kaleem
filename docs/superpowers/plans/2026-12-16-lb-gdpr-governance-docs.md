---
spec: docs/superpowers/specs/2026-12-16-lb-gdpr-governance-docs-design.md
status: approved
---

Worktree: `meta-lb-gdpr-governance-docs` on `feat/lb-gdpr-governance-docs`. Meta only: no
submodule worktree, no migration, no dependency, no env var, no code, so no backend,
dashboard or marketing gate and no e2e (D3: no user-facing behaviour; publishing is
`rch-mkt-legal-pages`, which carries the e2e for the pages). Never read anything under
`_ops/private/` except the one file this unit creates. The drafts and the README index lines
stay **uncommitted** (`hg-owner-commit`); the only commit this unit makes is the spec and
plan. Merge `origin/master` (never rebase) right before hand-back.

"Tests first" for a docs unit means: write the check, see it fail on a planted defect, then
draft until it passes. The checks are one-off shell commands kept in the scratchpad, not
committed (adding tooling to meta is out of scope).

## Steps

1. [ ] **Pin the sources.** Fetch backend, dashboard, marketing and infra `origin/main`
   (fetch only, in the owner's submodule git dirs, as runbook section 1 does) and record the
   four SHAs. Every read below uses `git show origin/main:<path>` or codegraph; nothing is
   checked out in the owner's trees.
2. [ ] **Write the checks first** (scratchpad `checks.sh`, bash, braced variables), each with
   its planted control from the spec's test plan:
   - `placeholders`: every `\[\[[A-Z_]+\]\]` in `docs/decisions/2026-12-16-*-draft.md` is a
     row of the index table. Control: `[[NOT_DEFINED]]` in a scratch copy → reported.
   - `entity`: grep the drafts for legal-form suffixes and for `laws of` / `courts of` not
     followed by `[[`. Control: a planted "Ltd" → reported.
   - `banner`: the first non-frontmatter line of each draft is the banner.
   - `ropa`: list `kaleem.*` model labels from backend `origin/main` (`^class (\w+)\(.*models\.Model`
     per `kaleem/<app>/models.py`, mapped to `<app>.<Class>`), subtract `NOT_PERSONAL` from
     `tests/test_personal_data_hooks_cover_every_model.py`, and require each label in the
     RoPA. Control: delete one label from a scratch copy → reported.
   - `retention`: every schedule row has a non-empty decision and enforcement cell.
   - `tags`: every `[C:<repo>/<path>]` resolves with `git cat-file -e origin/main:<path>` in
     that repo; a body paragraph with no tag is listed for review.
   Run them on the empty set: `placeholders`, `banner` and `ropa` fail. That is the red.
3. [ ] **Index** (`2026-12-16-legal-drafts-index.md`): banner, the four SHAs, the
   placeholder table exactly as the spec's, the tag key, the eight counsel questions, the
   file list, and "How the owner commits" (one commit with explicit paths, after reading).
4. [ ] **Retention schedule.** Verify each spec row at the pinned SHA (the constant, the task,
   whether `CELERY_BEAT_SCHEDULE` names it), confirm the analytics cache lifetimes, and write
   the table with tags. A row whose code does not match the decision goes to `ISSUES.md` (D10),
   not into a fix.
5. [ ] **RoPA.** One row per activity in the spec, columns as the spec lists, lawful basis
   marked "proposed". The model-coverage check goes green here. Security measures are written
   at control level only.
6. [ ] **Processors.** The six processors and the four non-processors with reasons; DPA
   status "to sign"; transfer mechanism "to confirm with counsel".
7. [ ] **Cookie and device-storage notice.** Read the exact names and lifetimes at the pinned
   SHAs (Django session age, CSRF cookie age, `kaleem_locale` max-age, each dashboard
   `localStorage` key, the service-worker cache names) and list them.
8. [ ] **DPIA.** Part 1 screening against the WP248 criteria with the reasoning; Part 2 for the
   core product: description, necessity and proportionality, risks each with its control,
   residual risk, "[owed: msg-privacy-docs]" for chat, attachments and leaderboards. Create
   `/home/abdulkhalek/Projects/kaleem-worktrees/_ops/private/lb-gdpr-governance-docs.md`
   (mode 600) only if a risk's control is not in place and not already public in `ISSUES.md`;
   the public draft then names the control to come and nothing more.
9. [ ] **Privacy notice**, then the **preview notice** (one page: staging data, who sees it,
   how long, how to leave, the parent's consent statement), then the **terms**, each grounded
   as the spec says, unknowns as tokens, open legal points as counsel questions in the index.
10. [ ] **README index lines** in `docs/decisions/README.md`, newest first, one per draft,
    left uncommitted.
11. [ ] **Run every check green**, then gitleaks over the drafts:
    `docker run --rm -v "${WT}/docs/decisions:/scan:ro" zricethezav/gitleaks:v8.30.1 dir /scan --redact --no-banner --exit-code 1`
    and require its output to report a non-zero scanned size (an empty mount also says
    "no leaks found"). Read the DPIA and RoPA once more against `ISSUES.md` for any weakness
    not already public.
12. [ ] **Hand-back.** `git merge origin/master` (no rebase); `git status` shows the nine
    drafts untracked and README modified; `git log origin/master..HEAD --no-merges` shows only
    the spec-and-plan commit. Report "ready to land on the owner's go-ahead", with the file
    list. The conductor does not land the drafts without it.

## Risks

- **A draft reads as final.** The banner, the placeholders and the "proposed" bases are the
  guard; the `banner` check enforces the first. Publication is a separate, counsel-gated unit.
- **A guessed legal fact** (a country, a court, an authority). Every unknown is a token; the
  `entity` check catches the common forms; counsel reviews the rest.
- **Disclosure in a public repo.** The DPIA states controls; specifics go to the private file;
  step 11 reads the drafts against `ISSUES.md`.
- **Drift.** The code keeps moving after the pin. The index records the SHAs;
  `lb-privacy-notice-final` reconciles the set once every purge unit lands.
- **The drafts are lost.** Untracked files in a worktree can be cleaned away. The conductor
  keeps the worktree until the owner commits; the hand-back lists the exact paths.
- **Scope creep into neighbours.** Chat and leaderboards stop at the RoPA row and a marker
  (`msg-privacy-docs`); publishing and Arabic stop at `rch-mkt-legal-pages`.

## Verification

Each step is verified by its check in step 2 going from red to green; the whole by all checks
green with their controls shown red, gitleaks clean with a non-zero scan, and the git state in
step 12. D9 items that do not apply, and why: no tests or coverage (no code), no e2e (no
user-facing behaviour), no staging deploy (nothing deployable), no arch doc change.
