# Round 5: brand directions against the approved brief

Unit `inf-brand-direction`. Spec: `docs/superpowers/specs/2026-12-15-inf-brand-direction-design.md`.
Brief: `docs/brand/brief.md` (approved 2026-12-15).

**Nothing here is picked.** The pick is the owner's (`hg-brand-direction-pick`). The owner answers the
brief's seven questions on each artboard in `canvas.html`, then picks one direction, or none.

- Canvas (private Artifact): https://claude.ai/artifact/Wpoeh9mC2dSmLkBuTUo8wo
- Canvas (this repo): `canvas.html`. It inlines every SVG and links the PNG rasters beside it by relative path (open it
  from this folder). The only network use is the live-text cross-check, which loads the same faces from Google Fonts.

## What is here

| Path | What |
| --- | --- |
| `specimen/` | Both forms (bare and vocalised) in each of six font files: outline SVG, square crop, and 16 and 32px rasters in light and dark |
| `d1-` to `d6-*/` | One direction each: `mark.svg`, `square.svg`, `lockup-ltr.svg`, `lockup-rtl.svg`, 16 and 32px rasters in light and dark, `meta.json` |
| `standins/` | Generic letter tiles (no real product's mark) for the 16px strip |
| `faces.json` | The font records the canvas and the fact check read |

## The directions

| id | Name | Face | Form | Draws on | Alterations after shaping |
| --- | --- | --- | --- | --- | --- |
| `d1-naskh` | Naskh, as written | Amiri Bold (`Amiri-Bold.ttf`) | bare | letterform alone | unaltered |
| `d2-reed` | The cut reed | Amiri Bold (`Amiri-Bold.ttf`) | vocalised | qalam | one tatweel (U+0640) lengthens the join before the meem (shaped, outline untouched); foot of the final meem cut along a straight line at 38 degrees (the reed's nib angle) |
| `d3-kufi-capsule` | Kufi capsule | Reem Kufi 600 (`ReemKufi[wght].ttf`) | bare | letterform alone | the word is cut out of a capsule (rounded bar) as a hole; the capsule is added geometry |
| `d4-ruqah` | Ruqʿah hand | Aref Ruqaa Bold (`ArefRuqaa-Bold.ttf`) | vocalised | speech | unaltered |
| `d5-plain-text` | Plain text | Markazi Text 600 (`MarkaziText[wght].ttf`) | bare | speech | unaltered |
| `d6-raised-marks` | Marks raised | Markazi Text 600 (`MarkaziText[wght].ttf`) | vocalised | religious | vowel marks enlarged 1.35x about their own centres and moved 140 font units away from the baseline, letters unchanged |

The only Arabic text shaped into any mark is the name: `كليم` (U+0643 U+0644 U+064A U+0645) or
`كَلِيم` (U+0643 U+064E U+0644 U+0650 U+064A U+0645). A tatweel (U+0640) may lengthen a join.
`d6-raised-marks` draws on the name's religious sense. The owner's own wording of that sense is owed (brief,
"Owner's answers", item 2) and is not stated anywhere here. No sacred text, divine name or mushaf is present or implied
in any artboard.

## Method

1. Each word is shaped with HarfBuzz (`uharfbuzz` 0.57.0, direction rtl, script Arab, language ar) from the font file
   below. The returned glyph IDs are drawn with fontTools (4.69.1) as they come, at the positions HarfBuzz returned
   (plan Errata E4). The viewBox uses the font's own vertical metrics (Errata E14).
2. Overlapping glyph contours are merged with `skia-pathops` 0.9.2. Any other operation (a cut, a scaled vowel mark, a
   capsule the word is cut out of) is an alteration, named in `meta.json` and on the artboard.
3. The Latin "kaleem" (lowercase) is shaped and outlined the same way from Fraunces or Inter at the pinned
   instance below.
4. Colour is never in a source SVG: marks are `currentColor` only. Rasters are made by `@resvg/resvg-js` 2.6.2, the
   renderer `brand.mjs` ships icons with, with the colour resolved from `brand.json` aliases (`{primary-text}` on
   `{background}`) by the tokens' own `markColor()`, in both themes. Tokens commit `3d91f41`.
5. Every SVG is checked with the tokens' `svgIssues()`, and the mark-on-surface ratio with `contrastRatio()`:
   6.03:1 in light, 9.99:1 in dark (SC 1.4.11 asks for 3:1).

The generator scripts and the font files are not in this repository (it holds docs, not tooling). The fonts are named
by source URL and SHA-256 so anyone can rebuild the round.

## Font provenance

All fetched from `github.com/google/fonts` at one pinned commit:
`99c71a05dd6b9e1224bd42d3ecef52ad91f72f65` (2026-12-14). Variable fonts are pinned to one instance with
`fontTools.varLib.instancer` (the SHA-256 is of the file as shipped, before instancing).

| Family | Style | File | Version | Instance | SHA-256 | Source |
| --- | --- | --- | --- | --- | --- | --- |
| Amiri | Naskh | `Amiri-Regular.ttf` | 1.002 | as shipped | `ab391c4147d054c48976e98322ad0eefe1427aa0e0502a12a4c75d80a70cfcd7` | [file](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/amiri/Amiri-Regular.ttf) |
| Amiri | Naskh (Bold) | `Amiri-Bold.ttf` | 1.002 | as shipped | `cfccb794268e7d573d857e6d6a67f89cf8a053e8ffd85dfa0c8ec1bb36fc4827` | [file](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/amiri/Amiri-Bold.ttf) |
| Reem Kufi | Kufi | `ReemKufi[wght].ttf` | 2.000 | {"wght": 600} | `33ead1986cd48c138c4d906c9e5a6341877268461f97623409a2014de1cd4aa4` | [file](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/reemkufi/ReemKufi%5Bwght%5D.ttf) |
| Aref Ruqaa | Ruqʿah | `ArefRuqaa-Regular.ttf` | 1.003 | as shipped | `ceb786d83ba92f35e96efcd8623c2858d288e0c543c8761ba35b1020989464f9` | [file](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/arefruqaa/ArefRuqaa-Regular.ttf) |
| Aref Ruqaa | Ruqʿah (Bold) | `ArefRuqaa-Bold.ttf` | 1.003 | as shipped | `247071015b7eefd63f94d6e47949c5d10294ed31bd432f809ba9a219d93f91bb` | [file](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/arefruqaa/ArefRuqaa-Bold.ttf) |
| Markazi Text | Contemporary text | `MarkaziText[wght].ttf` | 1.001 | {"wght": 600} | `424b7331681160ff2a4b209bfc356ea9564d429a7daea43ee4dc28de8ff4f9fe` | [file](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/markazitext/MarkaziText%5Bwght%5D.ttf) |
| Fraunces | Latin display | `Fraunces[SOFT,WONK,opsz,wght].ttf` | 1.000;[b76b70a41] | {"wght": 500, "opsz": 72, "SOFT": 0, "WONK": 0} | `177ff6c0f14e5550a3c624247cd1189611d4eb65d000b14944c63d967958abbb` | [file](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/fraunces/Fraunces%5BSOFT%2CWONK%2Copsz%2Cwght%5D.ttf) |
| Inter | Latin sans | `Inter[opsz,wght].ttf` | 4.001;git-66647c0bb | {"wght": 600, "opsz": 28} | `29160a80ff49ddcab2c97711247e08b1fab27a484a329ce8b813d820dc559031` | [file](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/inter/Inter%5Bopsz%2Cwght%5D.ttf) |

Licence: SIL Open Font License 1.1, for every file above.

| Family | Licence file | SHA-256 of the licence file |
| --- | --- | --- |
| Amiri | [OFL.txt](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/amiri/OFL.txt) | `72de68e5954f4fdd24702292ef5a32f003ca960ec9330dc86e5eefb5dffb9b22` |
| Reem Kufi | [OFL.txt](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/reemkufi/OFL.txt) | `3e1dea8822e6e4008fe0ebd2f65f88579683cfee198c0089407fa197535dbe65` |
| Aref Ruqaa | [OFL.txt](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/arefruqaa/OFL.txt) | `41ac14451a624c69490e24b9aaaaa1f65dc9dc17c3f6f38172fc43d5ba654a1b` |
| Markazi Text | [OFL.txt](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/markazitext/OFL.txt) | `6e7f259edf178c70b2ee36acfcc934b76d1cd56bb58d2c8f2ab8b5dded8bd430` |
| Fraunces | [OFL.txt](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/fraunces/OFL.txt) | `bdf4c22802eaf804f998195871c6b8938aac2ac14b2d78a8bd66a6f1eced833b` |
| Inter | [OFL.txt](https://github.com/google/fonts/blob/99c71a05dd6b9e1224bd42d3ecef52ad91f72f65/ofl/inter/OFL.txt) | `5b9321a4298cfeb6b34354164a1c3afc3db114569984c502b9b35d988fd58c57` |

The canvas also sets the same words as live text from Google Fonts, as a cross-check that an outline was not
mis-shaped. Google serves its own build of each face, so a small difference in version is possible.

## What the fact check covers, and what it cannot

A script (kept outside the repo) checks: both forms in every face in both themes at 16 and 32px; 4 to 6 directions
each with its files; every SVG passes `svgIssues()`; raster sizes equal their declared size; the LTR and RTL lockups
differ and the RTL one is composed for itself: its arrangement or scale or alignment differs from the LTR's in
`meta.json`, and its element boxes sit at least 10% of the lockup's width away from the LTR's reflected (an order swap
fails), with Arabic first in both; in every lockup the Latin is secondary (its ink is under 0.8 of the Arabic's, measured
on the separated paths, and its box is under 0.7 of the Arabic's height); the shaped text by code point; coverage
(each form twice, speech, qalam, letterform alone and the religious sense at least once, at least two faces);
font SHA-256 and licence, and that each direction's recorded font hash is one of the `faces.json` records; the banned
default face is absent; every ratio is at least 3:1; the canvas shows the specimen first, seven questions and a ratio per
artboard (equal to the computed ratio), and is under 3 MB.

It cannot judge whether the Arabic reads correctly, whether a mark is legible at 16px, or whether it says what the
brief asks. The owner checks those at `hg-brand-direction-pick`. Arabic prose on the canvas (the display rows) is a
draft until `hg-arabic-review`.
