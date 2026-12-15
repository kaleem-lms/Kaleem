---
spec: docs/superpowers/specs/2026-12-15-inf-brand-mark-assets-design.md
status: draft
---

This unit changes `tokens` only. Meta gets this spec and plan and nothing else: no pointer
move and no tag (the conductor tags after the owner gates). Under zsh, brace every variable that
a colon follows.

```
K=/home/abdulkhalek/Projects/kaleem
R=/home/abdulkhalek/Projects/kaleem-worktrees
WT=${R}/tokens-inf-brand-mark-assets                 # feat/inf-brand-mark-assets off tokens origin/main
T=${R}/_ops/brand/inf-brand-mark-assets              # tooling outside every repo: venv, fonts, review canvas
D=${R}/_ops/brand/inf-brand-direction                # round-5 generator and fonts (read-only)
```

Read first: `docs/brand/directions/SELECTED.md` and `round-5/d2-reed/meta.json`. These are on
`origin/feat/inf-brand-direction` until meta PR #373 merges. Also read brand plan Tasks 5, 7,
8b and 9, and the pipeline plan's three handed-down items (spec, Test plan 1 and 6, and the
mutation list).

Files touched (tokens):
- create `brand/tools/outline.py`, `brand/tools/requirements.txt`
- create `brand/src/{mark,mark-square,lockup-ltr,lockup-rtl,og-card}.svg`
- create `brand/dist/{favicon.svg,favicon-32.png,apple-touch-icon.png,icon-192.png,icon-512.png,og.png,email-header.png,email-header@2x.png}`
- modify `brand/brand.json`, `brand.mjs` (`withBackground`, `background` in `emit`, `pngTopLeft`),
  `test/brand.test.mjs`, `src/contrast-pairs.json`, `package.json`, `README.md`

## Steps

1. [ ] **Worktree and tooling.** Create `${WT}` as runbook section 1 describes, then run
   `pnpm install --frozen-lockfile`. In `${T}`, run
   `PIP_CONFIG_FILE=/dev/null python3 -m venv .venv`, then install
   `brand/tools/requirements.txt` from the worktree (fontTools 4.69.1, uharfbuzz 0.57.0,
   skia-pathops 0.9.2). Copy `Amiri-Bold.ttf` and the Fraunces variable file from `${D}/fonts`
   into `${T}/fonts`, then check them with `sha256sum` against SELECTED.md and
   `d2-reed/meta.json`. Never commit a font.

2. [ ] **Red: the shipped manifest.** Write the failing tests in `test/brand.test.mjs`:
   - The shipped manifest declares exactly the sources `mark`, `mark-square`, `lockup-ltr`,
     `lockup-rtl` and `og-card`, and the 8 emitted ids in the spec's table.
   - The shipped-source loop: each passes `svgIssues`, its viewBox starts `0 0`, and its
     `<title>` is `kaleem`. In both lockups, `id="ar"` comes before `id="la"`.
   - `iconSetIssues()` and `drift()` are `[]` on the shipped manifest.

   Fill `brand/brand.json` (`field: "{background}"`, the five sources, the eight emitted entries
   with `background: "field"` on every one except the email headers). Run the suite. It is red
   on the missing files and the missing colour handling.

3. [ ] **`outline.py` reproduces d2.** Port only what d2 needs from `${D}/lib.py` and
   `${D}/build.py`: HarfBuzz shaping (rtl/Arab/ar; Latin ltr/Latn/en), the pathops union, the
   half-plane nib cut (angle -38, frac 0.12, x-range as in `build_direction`), `tight_vb`,
   `square_vb` and `lockup`. Use the d2 parameters as constants, copied from `meta.json`.
   - CLI: `outline.py --fonts DIR [--check]`. It refuses a font whose SHA-256 differs.
   - It translates each viewBox to `0 0` and rounds as round 5 did: paths to 1 decimal,
     viewBox to 2.
   - `og-card.svg` is `lockup-ltr` scaled to 720 wide and centred in `0 0 1200 630`.
   - It writes `brand/src/*.svg`. `--check` diffs them in memory and exits 1 on any change.
   - Run it with `${T}/.venv/bin/python brand/tools/outline.py --fonts ${T}/fonts`, then with
     `--check` (rc 0).

4. [ ] **Equivalence to the pick (stop if it fails).** Render round 5's `d2-reed/mark.svg`,
   `square.svg` and both lockups, and the new `mark`, `mark-square` and lockups, at 512 px with
   `@resvg/resvg-js` from `${WT}/node_modules`. Compare the alpha channels. Edge anti-aliasing
   is the only difference allowed. Record the counts in the hand-back. Anything more means a
   transcription error: fix it, or escalate. Never re-tune the shape.

5. [ ] **Red then green: the background.** Tests first:
   - `withBackground(svg, "#123456")` adds exactly one `<rect>` at the viewBox's x, y, w and h,
     before the first `<path>`.
   - `emit` with `background: "nope"` throws `no colour 'nope'`.
   - `pngTopLeft(buf)` reads RGBA8 through `node:zlib` (the filter byte, then the first 4
     bytes). It throws when the colour type is not 6 or the bit depth is not 8.
   - On the shipped manifest, every entry with `background` has `a=255` and the resolved
     `field` colour at its top-left pixel. `email-header` has `a=0`.

   Then implement in `brand.mjs`: `emit` resolves `a.background` through `markColor` and wraps
   the baked SVG with `withBackground` before it writes an SVG or rasterises a PNG. Run
   `node brand.mjs` to write `brand/dist/`. Declare the email-header heights as emitted, and the
   size gate confirms them.

6. [ ] **Red then green: contrast (Task 9).** Test first: for every shipped emitted entry, the
   pair (`color` alias, `background` alias or none) is declared in `contrast-pairs.json` (read
   through `pairs` from `contrast.mjs`). Also, the `reversed` colour on `primary` is declared.
   It goes red. Add the `nonText` pair
   `{foreground: "background", surfaces: ["primary"], min: 3.0, sc: "1.4.11", label: "reversed mark on a primary field"}`.
   `node contrast.mjs` passes (expected 6.03 light, 5.47 dark).

7. [ ] **Red then green: package surface.** Tests first: the version is `0.3.0`; `files`
   includes `brand/src` and `brand/dist` and nothing that ships `brand.mjs`, `brand/tools` or
   `brand/brand.json`; the wildcard-aware E15 check (turn each `exports` key with `*` into a
   regex, which must not match `./brand.mjs`). Then edit `package.json`
   (`"./brand/*": "./brand/*"`) and add a short README section, "Brand assets".

8. [ ] **Mutation checks.** See each one red, restore it, and record the red line:
   - delete `brand/src/mark.svg` (presence);
   - append a byte to `brand/dist/favicon.svg` (`brand.mjs --check` rc 1 and the suite red);
   - drop `background` from `icon-192` (opacity);
   - point the new pair's foreground at `muted-foreground`, then remove the pair (contrast gate,
     and the declared-pair test);
   - add `"./*": "./*"` to `exports` (E15);
   - change one coordinate in `brand/src/mark.svg` (`outline.py --check` rc 1).

9. [ ] **Determinism under CI's node.** Run
   `docker run --rm -v "${WT}:/w:ro" -w /w node:22 sh -c 'node build.mjs --check && node brand.mjs --check && node brand.mjs test/fixtures/brand/brand.json --check && node contrast.mjs && node --test test/*.test.mjs'`.
   Then run `node brand.mjs` twice on the host and check `git status --porcelain` is empty.

10. [ ] **Review canvas for the owner gates.** Build `${T}/review.html` from the branch's files.
    Show `mark.svg` and both lockups large; the mark at 16 and 32 px in light and dark (rendered
    with each theme's `markColor` on its `field`); the emitted favicon-32, apple-touch-icon,
    `og.png` and email header on the email card colour. Also show the vowel marks, the tatweel
    and the 38-degree cut called out for `hg-brand-letterforms`. Publish it as a private
    Artifact, and put the link in the hand-back.

11. [ ] **Commit and hand back (runbook section 3).** Commit with explicit paths and Conventional
    Commits: `feat: the كَلِيم master mark and lockups from Amiri Bold outlines`,
    `feat: emit the brand icon set, OG card and email header`,
    `feat: declare the reversed mark's contrast pair`, `chore: ship brand assets, v0.3.0`.
    - Run `"${R}/_tools/gitleaks-range.sh" "${WT}" origin/main..HEAD`.
    - Merge `origin/main` (never rebase), then re-run step 9.
    - Merge `origin/master` into this meta branch.
    - Hand back with needs `hg-brand-letterforms` and `hg-brand-legibility`, plus the D3 row text
      from the spec. The PR merges and v0.3.0 is tagged only after both pass.

## Gates

- **Local:** the step 9 container command plus `outline.py --check`. tokens has no
  `_tools/*-gate.sh` and no coverage floor. Never run vitest, pnpm test or pytest.
- **CI authority:** tokens `verify` on the PR (it already runs `brand.mjs --check`, contrast,
  `node --test` and the contrast mutation step; no workflow change).
- **Not here:** G3, meta CI, and the consumer gates. They run in `inf-brand-release-deploy`.

## e2e

None, by design (spec, Test plan). `tokens` has no rendered surface. Browser checks belong to
`inf-brand-dashboard`, `inf-brand-marketing` and `inf-brand-release-deploy`.

## Migrations

None.

## Risks

- **The port drifts from round 5's geometry.** Step 4 catches it. The fix is to transcribe the
  parameters again, never to adjust the shape by eye.
- **uharfbuzz or pathops output differs by version.** Pin the versions round 5 used. If
  `--check` is unstable from run to run, escalate.
- **resvg PNG bytes differ between node 22 and 24.** Generate `dist/` inside `node:22` (step 9),
  as the pipeline unit did.
- **The owner rejects the letterforms or the legibility at 16px.** The tokens PR stays unmerged
  and untagged, and the brand units after it wait. A requested change goes into SELECTED.md
  and through `outline.py` again. It is never hand-edited.
- **SELECTED.md is not yet on master (PR #373).** The meta docs PR for this unit lands after
  #373.
- **The transparent email header in dark-mode mail clients.** It is unverified until
  `hg-mail-client-render`, which is owed, not blocking.

## Verification

Each test is seen red before it goes green. All six mutation checks are recorded. The node:22
container run is green, and `outline.py --check` gives rc 0. Step 4's pixel comparison is
recorded. Tokens CI is green on the PR. Both owner gates pass before the merge and the v0.3.0
tag.
