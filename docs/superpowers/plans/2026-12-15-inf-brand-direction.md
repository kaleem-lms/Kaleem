---
spec: docs/superpowers/specs/2026-12-15-inf-brand-direction-design.md
status: done
---

> **Done.** The owner picked `d2-reed` at `hg-brand-direction-pick` on 2026-12-15, recorded in
> `docs/brand/directions/SELECTED.md` (steps 10 and 11).

This unit touches only meta, and only docs. Work in
`/home/abdulkhalek/Projects/kaleem-worktrees/meta-inf-brand-direction` on
`feat/inf-brand-direction`. It needs no submodule worktree, migration, dependency change,
coverage floor or e2e flow (spec, Test plan). Tooling lives outside every repo, in
`T=/home/abdulkhalek/Projects/kaleem-worktrees/_ops/brand/inf-brand-direction`, and is never
committed. Read the brief as amended by PR #372 (`origin/docs/brand-brief-answers` until it
merges). Under zsh, brace every variable a colon follows.

Files committed:
- `docs/brand/directions/round-5/` (canvas, SVGs, PNGs, `README.md`, per-direction `meta.json`)
- after the pick: `docs/brand/directions/SELECTED.md`, plus amendments to
  `docs/superpowers/specs/2026-09-14-brand-identity-design.md` (Errata E16),
  `docs/superpowers/plans/2026-09-14-brand-identity.md` (Global Constraints, the typeface
  line) and `docs/brand/brief.md` (the accessible-name line)
- or, if nothing is picked: `docs/brand/directions/round-5/verdicts.md`

## Steps

1. [ ] **Red: the fact check.** Write
   `/home/abdulkhalek/Projects/kaleem-worktrees/_ops/checks/inf-brand-direction-facts.py`
   and run it with `python3 -I <script> <WT>`. It prints one line per failure and exits 1 on
   any failure. It makes every assertion in the spec's Test plan.
   - **SVG hygiene and contrast:** it shells out to `node` over the tokens export (step 2)
     for `svgIssues()` and `contrastRatio()`. It does not reimplement either.
   - **Arabic:** it compares by code point. كليم is U+0643 U+0644 U+064A U+0645. كَلِيم is
     U+0643 U+064E U+0644 U+0650 U+064A U+0645.
   - **Mirrored lockup:** it fails when `lockup-rtl.svg` holds a `scale(-1` or `matrix(-1`
     transform, or when it equals `lockup-ltr.svg`.
   - **Size:** it also fails when `round-5/` is over 3 MB.

   Run it on the untouched branch. Every assertion must fail. Keep that output for the
   hand-back.

2. [ ] **Toolchain, outside the repo.**
   - **Tokens:** run
     `git -C /home/abdulkhalek/Projects/kaleem/tokens archive origin/main | tar -x -C "${T}/tokens"`,
     then `(cd "${T}/tokens" && pnpm install --frozen-lockfile)` for `@resvg/resvg-js`
     2.6.2.
   - **Python:** run `PIP_CONFIG_FILE=/dev/null python -m venv "${T}/.venv"`, then install
     `fonttools` and `uharfbuzz`.
   - **Fonts:** fetch each candidate face from `github.com/google/fonts` at one pinned
     commit (`ofl/<family>/`), with its `OFL.txt`. The faces are Amiri, Reem Kufi, Aref
     Ruqaa and Markazi Text, plus Fraunces and Inter for the Latin.
   - **Harakat:** check each Arabic face's `cmap` for U+064E and U+0650. A face without
     them is replaced by another OFL face, and the swap is recorded.
   - **Record:** write URL, commit, version and SHA-256 into `round-5/README.md`.
   - **Network:** if the fetch is refused, escalate. Do not substitute fonts from the
     system silently.

3. [ ] **The outliner and the renderer, in `${T}`.**
   - **`outline.py`** follows the plan's Task 5 `outline.py`. It shapes with
     `uharfbuzz`, draws the returned glyph IDs with `SVGPathPen`, and uses `hhea`
     ascent and descent for the viewBox (Errata E4 and E14).
   - **`render.mjs`** imports the tokens' `markColor`, `bakeColor` and `svgIssues` and the
     resvg renderer. It emits `<name>-<16|32>-<light|dark>.png` with
     `fitTo: {mode: "width"}` on a square source, prints each mark-on-surface ratio from
     `contrastRatio()`, and refuses any SVG that `svgIssues()` flags.
   - **Smoke test:** shape كليم in Amiri and render it at 32px, then look at the PNG
     before going on.

4. [ ] **The specimen sheet.**
   - **Outlines:** both forms in every face at 96px, 32px and 16px, in light and dark.
   - **Cross-check:** each outlined specimen sits beside the same string set as live text
     in the same face, loaded from Google Fonts, so an outlining error can be seen.
   - **Display row:** each Arabic face set as a display heading beside a Fraunces heading,
     in RTL and in LTR.

   The fact check's specimen assertions go green.

5. [ ] **The directions, 4 to 6.** For each, add `round-5/<id>/` with:
   - `mark.svg`, `square.svg`, `lockup-ltr.svg` and `lockup-rtl.svg`;
   - the PNGs;
   - `meta.json`, with face, version, sha256, form, senses, alterations, text and
     composition notes.

   Rules from the spec:
   - **Order:** Arabic-first in both lockups, and the RTL lockup composed on its own
     terms.
   - **Colour:** single colour, from `currentColor` only.
   - **Coverage:** the set covers each form, each sense and both faces.
   - **Sacred text:** none, present or implied.
   - **Latin:** outlined from Fraunces or Inter.
   - **Alterations:** any made after shaping, such as a kashida or a cut terminal, go in
     `meta.json` and on the label.

   The fact check is green except for the canvas.

6. [ ] **The canvas.** Load the `artifact-design` skill first.
   - **The page:** one static HTML file, `round-5/canvas.html`, with the specimen sheet
     first, then one artboard per direction, as listed in spec "The deliverable" item 2.
     After the directions comes a 16px comparison strip of all of them beside generic
     letter tiles.
   - **Theme:** the page itself has light and dark themes. The artboards show both themes
     as rendered tiles whatever the viewer's theme is.
   - **Publish:** publish it as a private Artifact and put the URL in `README.md`. If
     publishing is refused in this session, hand the local path to the conductor instead.
   - **Check:** the fact check is now fully green.

7. [ ] **Mutation checks.** Plant each break, see the named failure, then restore and see
   green:
   - `fill="#146A51"` in one `mark.svg` (hygiene);
   - one `meta.json` text set to كلام (text);
   - one 16px PNG deleted (presence);
   - `lockup-rtl.svg` replaced by the LTR lockup under `transform="scale(-1 1)"` (mirror);
   - "Montserrat" written into one `meta.json` (cliché);
   - one font byte changed (SHA-256).
   - an RTL lockup built with the LTR's arrangement, scale and alignment and only the gap
     nudged (order swap);
   - the Latin scaled up until its ink passes 0.8 of the Arabic's (Latin secondary);
   - a `meta.json` face hash not in `faces.json`, and a canvas contrast ratio that is not the
     computed one.

   Record each red line for the hand-back.

8. [ ] **Commit and scan.** Run `git add docs/brand/directions/round-5`, then
   `PIP_CONFIG_FILE=/dev/null git commit -m "docs(brand): round 5 directions against the approved brief"`.
   Then run `/home/abdulkhalek/Projects/kaleem-worktrees/_tools/gitleaks-range.sh "${WT}" origin/master..HEAD`
   (`WT` is the meta worktree above), which must print
   CLEAN. Hand back with `needs: hg-brand-direction-pick` and the Artifact URL.

9. [ ] **HUMAN GATE `hg-brand-direction-pick`.** The conductor shows the owner the canvas.
   The owner answers the seven questions on each artboard, then picks one or picks none. The
   pick names the direction, the form, the source typeface and the Arabic display companion.
   No agent picks, and no default is applied (no fallback was agreed).

10. [ ] **Record the verdict.**
    - **On a pick:**
      - Write `SELECTED.md` with the fields in spec item 4, and each rejection with the
        line of the brief it failed.
      - Add Errata E16 to the brand spec.
      - Replace "Reem Kufi or Amiri" in the plan's Global Constraints with the face that
        was picked.
      - Name the form that was picked in the brief's accessible-name line.
      - If the pick is not Arabic-first, amend the spec's Decisions table.

      Extend the fact check: `SELECTED.md` has every field, its face is one with a recorded
      SHA-256, and the plan no longer says "Reem Kufi or Amiri". It goes red, then green.
      Then commit `docs(brand): record the selected direction`.
    - **On no pick:** write `verdicts.md`, commit it, and return `escalate` with the
      failed lines. Do not start a sixth round.

11. [ ] **Hand-back.**
    - Run `git -C "${WT}" fetch origin master` and merge it (a merge, never a rebase).
    - Re-run the fact check and `gitleaks-range.sh`.
    - Confirm the tree is clean.
    - Report the branch head and the mutation-check lines.

## Risks

- **A fifth rejection of the whole set.** The per-question record makes each rejection name a
  line of the brief. Then the unit escalates instead of iterating, because one more round of
  the agent's taste is what failed four times.
- **Outlining or shaping errors the script cannot see.** The live-text cross-check (step 4)
  makes them visible, and the owner, an Arabic reader, is the check. Any alteration is
  declared on the label.
- **Harakat lost at 16px.** This is shown honestly, not hidden. It is evidence for the
  form decision.
- **A direction that draws on the religious sense drifts toward implied sacred text.** The
  label states what it draws on, the reviewer reads it against "What it must not say", and
  the owner judges.
- **The fonts cannot be fetched, or the Artifact cannot be published here.** Escalate, or
  hand over the local file. Never substitute something silently.
- **This branch is built before PR #372 merges.** The brief on this branch is then the old
  text. Read it from `origin/docs/brand-brief-answers`, and merge master after #372 before
  hand-back (step 11).

## Verification

- **Per step:** the fact check, red on the empty branch and green once the step lands.
- **Mutations:** six planted mutations, each red (step 7).
- **Secrets:** `gitleaks-range.sh` CLEAN over `origin/master..HEAD`.
- **The whole:** the owner's recorded answers at `hg-brand-direction-pick`, which no script
  can replace. No e2e flow and no coverage change apply, because nothing user-facing ships.
