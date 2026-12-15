---
name: inf-brand-direction
phase: "n/a — brand stream of the v1 programme (ADR-0045)"
modules: [design-system]
status: shipped
created: 2026-12-15
closed: 2026-12-15
---

## Goal

Brand plan Task 2 (`docs/superpowers/plans/2026-09-14-brand-identity.md`), run again against
the rewritten brief. The owner approved `docs/brand/brief.md` on 2026-12-15 (`hg-brand-brief`
closed, recorded by meta PR #372) and answered its two open points: explore **both** the bare
كليم and the vocalised كَلِيم, settled at the pick; and directions **may** draw on the name's
religious sense, its plain sense (speech, one who converses) and the qalam, but never on
sacred text.

This unit produces round 5: a specimen sheet in real type, then 4 to 6 directions, each
rendered as an artboard in light and dark, at 16 and 32px, with an LTR and an RTL lockup. It
presents them to the owner, who judges each artboard against the brief's "How we will know it
worked" questions and then picks (`hg-brand-direction-pick`). **The pick is the owner's.** This
unit records it in `docs/brand/directions/SELECTED.md` and amends the brand spec and plan where
the pick requires it.

This spec amends the brand identity spec (`2026-09-14-brand-identity-design.md`, Production
pipeline stages 2 and 3). It does not supersede it.

## Why round 5 is built differently

Rounds 1 to 4 (15 directions, `.superpowers/sdd/2026-09-14-brand-identity/canvas/`, not
committed) were judged against the old brief, and the owner rejected all of them. Checked
against the brief that is now approved, they also broke rules it makes explicit. Round 5
closes each gap by construction:

| Rounds 1-4 (checked in the canvas files) | Round 5 |
| --- | --- |
| Arabic set as live CSS text in a webfont. N3's ك was drawn by hand from strokes. | Every Arabic letter is a HarfBuzz-shaped outline from an OFL font file, recorded by SHA-256. Anything changed after shaping is listed on the artboard. |
| In N3 and N4 the Latin "kaleem" is the large element and كليم is a caption. | Arabic-first in every lockup (hard constraint). The Latin is secondary. |
| Hex literals in the artboard markup. Light theme only. | Marks are `currentColor` SVGs. Colour is resolved from `brand.json`'s aliases in both themes by the tokens' own `markColor()`. |
| "At size" shown by scaling a vector in the browser. | 16 and 32px are real rasters from `@resvg/resvg-js`, the renderer `brand.mjs` ships icons with. They are shown at 1x and as an 8x pixel view. |
| No lockup pair. | An LTR lockup and an RTL lockup, each composed for itself. |
| No criteria. A rejection named nothing. | Each artboard carries the brief's seven questions, and each answer is recorded. |

## The deliverable

**1. The specimen sheet, which comes first.** Both forms, كليم and كَلِيم, shaped in every candidate
face at display size, 32px and 16px, in light and dark. This is the anchor for correctness: an
Arabic reader checks joins, final forms and harakat here before looking at any direction. The
candidate faces are a short list of OFL Arabic faces, each from a distinct calligraphic style
(Naskh, Kufi, Ruqʿah and a contemporary text face). Amiri and Reem Kufi, the faces the brand
plan already names, are always on it. The brief calls these candidates only. The sheet also
sets each face as an Arabic display heading beside a Fraunces heading, because
`dec-brand-typeface` must also choose the Arabic companion for the display role (brief, "The
type"; `ISSUES.md`, the Arabic `font-display` fallback).

**2. Four to six directions.** Each artboard shows:

- the mark at display size;
- an LTR lockup and an RTL lockup. The RTL lockup is never a mirrored LTR lockup;
- the mark as real 16 and 32px rasters, in light and dark, plus a 16px strip beside the other
  directions and generic letter-tile stand-ins (no third-party logos);
- monochrome (black on white and white on black) and the square or avatar crop;
- the contrast ratio of the mark on its surface in each theme, computed by the tokens'
  `contrastRatio()`;
- a provenance label: the face, its version and SHA-256, the form (bare or vocalised), the
  sense it draws on, and every change made to the shaped outline. If there are none, the label
  says "unaltered";
- the brief's seven questions, each with a space for the owner's answer.

What the set must cover:

- at least two faces;
- each of the two forms on at least two artboards;
- at least one direction that draws on speech, one that draws on the qalam, and one that is
  the letterform alone;
- the name's religious sense, on any artboard the builder chooses, with no sacred text, divine
  name or depicted mushaf, present or implied (brief, "What it must not say").

The only Arabic text any direction shapes is كليم or كَلِيم. A tatweel (U+0640) may lengthen a join.
The Latin "kaleem" is lowercase and outlined from a face that already ships (Fraunces or
Inter). Montserrat is never used. Every mark is a single colour, because sources are
`currentColor` only (ADR-0043). No palette value and no `brand.json` alias changes.

**3. The presentation.** One static canvas page holds the specimen sheet first and then the
directions, with every render inline. It is published as a private claude.ai Artifact for the
owner. The committed record lives under `docs/brand/directions/round-5/`: the canvas HTML, the
outlined SVGs, the PNG rasters, and a `README.md` with font provenance and licences. Generator
scripts and font files stay outside the repo (`_ops/brand/inf-brand-direction/`), because the
meta repo holds docs and not tooling. The fonts are named by their source URL and SHA-256, so
anyone can rebuild them.

**4. The verdict and the pick.** The owner answers the seven questions on each artboard. If
the owner picks one, `docs/brand/directions/SELECTED.md` records:

- the direction;
- the form (bare or vocalised), which also sets the Arabic accessible name;
- the source typeface (`dec-brand-typeface`);
- the Arabic display companion;
- the composition notes the redraw (plan Task 5) must keep;
- each rejected artboard, with the line of the brief it failed.

In the same PR:

- the brand spec's Errata gets E16;
- the plan's Global Constraints line "Reem Kufi or Amiri" becomes the face that was picked;
- the brief's accessible-name line names the form that was picked;
- if the pick is not Arabic-first, the spec's Decisions table is amended (unit summary).

If no artboard is picked, `docs/brand/directions/round-5/verdicts.md` records each rejection
and the line it failed, and the unit escalates. It does not run a sixth round of its own.

## User flow / Data model / API / Frontend

None. The unit touches only meta, and only docs. No submodule, migration, endpoint or route
changes, and nothing changes for users. The mark reaches users later, in
`inf-brand-mark-assets`, `inf-brand-dashboard` and `inf-brand-marketing`.

## Module boundaries

`design-system` docs only. Read-only inputs, each taken from tokens `origin/main` (`3d91f41`)
with `git archive`:

- `brand.mjs` (`markColor`, `svgIssues`, `bakeColor`) and `build.mjs` (`resolveTheme`);
- `contrast.mjs` (`contrastRatio`);
- `brand/brand.json`: `mark` = `{primary-text}`, `reversed` = `{background}`.

No tokens commit is made. `import-linter` is not involved.

## Personal data (ADR-0023)

None. The canvas holds no user data, and the owner's verdicts are design judgements.

## Out of scope

- Redrawing the master mark, emitting assets, and declaring the contrast pairs in tokens
  (`inf-brand-mark-assets`, plan Tasks 5 and 7 to 9, with gates `hg-brand-letterforms` and
  `hg-brand-legibility`).
- Shipping the Arabic display webfont. This unit records the choice only.
- Any palette change (ADR-0040), and ADR-0044 (`inf-brand-close`).
- The stale root `brand/` package (`ISSUES.md`).
- Generated imagery. No diffusion or other image model produces any letterform or artboard in
  this round.

## Test plan

There is no product code, so the checks are a fact check, as in `inf-brand-docs-land` and
`inf-brand-brief-rewrite`. The script is
`_ops/checks/inf-brand-direction-facts.py` and is not committed. It must fail on the untouched
branch, and fail again for each planted break listed in the plan. Over
`docs/brand/directions/round-5/`, it asserts:

- a specimen exists for both forms in every listed face, in both themes, at 16 and 32px;
- there are 4 to 6 directions, and every direction has the files the artboard needs;
- every mark and lockup SVG passes the tokens' `svgIssues()`: `currentColor` only, no hex, no
  raster, no `<text>`, a `viewBox` and a `<title>`;
- every PNG's IHDR size is its declared size;
- the LTR and RTL lockups differ, and neither is the other under a mirror transform. An order
  swap fails too: the RTL lockup's arrangement, scale or alignment differs from the LTR's in
  `meta.json`, and its element boxes sit at least 10% of the lockup's width from the LTR
  lockup's reflection;
- the Latin is secondary in every lockup: its ink is under 0.8 of the Arabic's (measured on
  the separated `ar` and `la` paths) and its box is under 0.7 of the Arabic's height;
- each direction's shaped text, with U+0640 removed, is exactly كليم or كَلِيم by code point;
- the set covers each form at least twice, each required sense at least once, and at least
  two faces;
- every font's SHA-256 matches the README, each direction's recorded hash is one of the
  `faces.json` records, and its licence file is the SIL OFL;
- the word "Montserrat" appears nowhere in the round;
- each mark-on-surface ratio in each theme is at least 3:1 (SC 1.4.11) and appears on the
  artboard, equal to the computed ratio.

The script cannot check whether the Arabic reads correctly, whether the mark is legible at 16px,
or whether it says what the brief asks. The owner checks those at `hg-brand-direction-pick`,
which is why this is a human task.

e2e: none. D3 asks for a flow per shipped user-facing area, and this unit ships none.
Coverage floors are untouched.

## Owed, not blocking

- `hg-arabic-review` is deferred (owner, 2026-12). The owner reads Arabic and is the check for
  the artboards' letterforms at the pick. Any Arabic prose on the canvas is a draft.
- The owner's own wording of the name's religious sense (brief, "Owner's answers", item 2).
  Directions may draw on it. No doc states it until the owner gives that wording.
- PR #372 (the brief's answers) lands before this unit's PR. This branch merges `origin/master`
  after #372, before hand-back.

## Open questions

None block the build. `dec-brand-typeface` is answered by the pick itself: its recommended
option is "follow the chosen direction", and the specimen sheet sets both forms in each
candidate face for that answer. `hg-brand-direction-pick` is the deliverable's gate, not a
precondition.
