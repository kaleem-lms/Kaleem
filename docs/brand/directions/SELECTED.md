# The selected brand direction

Picked by the owner on 2026-12-15 at `hg-brand-direction-pick`, from the round-5 canvas
(`round-5/canvas.html`, private Artifact <https://claude.ai/artifact/Wpoeh9mC2dSmLkBuTUo8wo>).
Unit `inf-brand-direction`, spec `docs/superpowers/specs/2026-12-15-inf-brand-direction-design.md`.
Judged against `docs/brand/brief.md` as approved on 2026-12-15.

The pick binds the redraw (`inf-brand-mark-assets`, brand plan Task 5) and the brand spec's
Errata E16. No agent picked, and no default was applied.

## Direction

`d2-reed`, "The cut reed". Files: `round-5/d2-reed/` (`mark.svg`, `square.svg`,
`lockup-ltr.svg`, `lockup-rtl.svg`, the 16 and 32px rasters in both themes, `meta.json`).

It draws on the **qalam**: a long pen-stroke join before the meem, and the tail of the meem cut
flat at the reed's nib angle. Arabic-first in both lockups, with the Latin "kaleem" (Fraunces)
secondary, so the brand spec's Decisions table stands unchanged.

Alterations made after shaping, as the artboard declared them:

- one tatweel (U+0640) lengthens the join before the meem (shaped, outline untouched)
- foot of the final meem cut along a straight line at 38 degrees (the reed's nib angle)

## Form

**Vocalised: كَلِيم** (U+0643 U+064E U+0644 U+0650 U+064A U+0645). The shaped string is
كَلِيـم, the same letters with one tatweel (U+0640) before the meem.

This also sets the Arabic accessible name of the mark: كَلِيم, matching the visible mark
(brief, "Accessibility"). The English accessible name stays `kaleem`.

## Source typeface

**Amiri Bold** (`dec-brand-typeface`, answered by its recommended option, "follow the chosen
direction"):

| Field | Value |
| --- | --- |
| File | `Amiri-Bold.ttf` |
| Version | 1.002 |
| SHA-256 | `cfccb794268e7d573d857e6d6a67f89cf8a053e8ffd85dfa0c8ec1bb36fc4827` |
| Source | `github.com/google/fonts` at `99c71a05dd6b9e1224bd42d3ecef52ad91f72f65`, `ofl/amiri/Amiri-Bold.ttf` |
| Licence | SIL Open Font License 1.1 (`ofl/amiri/OFL.txt`, SHA-256 `72de68e5954f4fdd24702292ef5a32f003ca960ec9330dc86e5eefb5dffb9b22`) |

The redraw outlines from this exact file. A different build of Amiri is a different source.

## Arabic display companion

**Amiri**, the family of the chosen mark, following the same answer to `dec-brand-typeface`.
It fills the display role Fraunces cannot fill in Arabic (brief, "The type";
`ISSUES.md`, Arabic `font-display` headings falling back to the platform serif). Fraunces stays
the Latin display face, and Inter and IBM Plex Sans Arabic are unchanged.

This records the choice only. Shipping the webfont, its weights and its subsetting is not this
unit's work (spec, Out of scope); it belongs to the brand consumer units.

## Composition notes

The redraw must keep these, from `round-5/d2-reed/meta.json`:

- Keep the long baseline stroke; it is the pen laid flat.
- Keep the nib cut at the foot of the meem at the same angle.

Also binding, from the form and the lockups that were picked:

- The vocal marks (fatha over the kaf, kasra under the lam) are part of the mark and stay.
  How they hold at 16px is a question for `hg-brand-legibility`, not a reason to drop them.
- The RTL lockup is the stacked composition on the artboard (Arabic above, Latin set under it,
  indented from the start edge), not the LTR lockup reversed.
- Single colour, `currentColor` only (ADR-0043). No palette value changes.

## The owner's answers

The brief's seven questions ("How we will know it worked"), answered for `d2-reed`:

| # | Question | Answer |
| --- | --- | --- |
| 1 | Does an Arabic reader see كليم and read كليم, with no hesitation? | yes |
| 2 | Does a non-reader recognise the brand from its shape alone, and tell it from its neighbours at 16px? | yes |
| 3 | Would a conservative parent hand this brand a child and a monthly payment? | yes |
| 4 | Would a child find it friendly, and a teacher find it dignified? | yes |
| 5 | Is any of the four clichés, or any sacred text, present or implied? | yes |
| 6 | Does the RTL lockup stand on its own, rather than being a flipped LTR? | yes |
| 7 | Does it pass as a declared pair in both themes, and in monochrome? | yes |

All seven are recorded as the owner gave them: "yes" to each, sent from the canvas's Yes / No /
Not sure controls.

**Question 5 is owed a confirmation.** It is the one question phrased so that "yes" is a
failure: read literally, "yes" says a cliché or sacred text is present or implied. The canvas
offered the same Yes / No / Not sure on all seven, and the owner answered "yes" to all seven,
picked this direction and asked for no changes, which suggests "yes" was meant as "this passes".
This record does not decide which. The owner confirms question 5 before the redraw starts
(`inf-brand-mark-assets`, at `hg-brand-letterforms` at the latest).

No changes were requested.

## The other artboards

None of these was picked, and none was judged. The owner left their questions unanswered, so
no line of the brief is recorded as failed for any of them:

| Direction | Name | Face | Form | Verdict |
| --- | --- | --- | --- | --- |
| `d1-naskh` | Naskh, as written | Amiri Bold | bare | not picked, not judged |
| `d3-kufi-capsule` | Kufi capsule | Reem Kufi 600 | bare | not picked, not judged |
| `d4-ruqah` | Ruqʿah hand | Aref Ruqaa Bold | vocalised | not picked, not judged |
| `d5-plain-text` | Plain text | Markazi Text 600 | bare | not picked, not judged |
| `d6-raised-marks` | Marks raised | Markazi Text 600 | vocalised | not picked, not judged |
