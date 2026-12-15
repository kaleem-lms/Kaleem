---
name: inf-brand-mark-assets
phase: "n/a — brand stream of the v1 programme (ADR-0045)"
modules: [design-system]
status: shipped
created: 2026-12-15
closed: 2026-12-15
---

## Goal

Brand plan Tasks 5, 7, the asset half of 8 (8b) and 9
(`docs/superpowers/plans/2026-09-14-brand-identity.md`), in the `tokens` repo only. The owner
picked `d2-reed`, "The cut reed", on 2026-12-15 (`docs/brand/directions/SELECTED.md`, brand spec
Errata E16; meta PR #373, merged). This unit turns that artboard into the shipped source marks, the
committed derivatives in `brand/dist/`, and the contrast declarations, so `@kaleem/tokens`
v0.3.0 can be tagged. The tag waits for two owner reviews, `hg-brand-letterforms` and
`hg-brand-legibility`. Consumers (`inf-brand-dashboard`, `inf-brand-marketing`,
`inf-brand-email-header`) and the meta pointer move (`inf-brand-release-deploy`) are other
units.

Decisions used: `dec-brand-direction` (answered by the pick), `dec-brand-typeface` (Amiri Bold,
follow the direction), `dec-brand-email-header` (header slot in `ntf-email-foundation`, raster
swapped in later), `dec-brand-extended-programme` (deferred, so no stationery here).

## What exists (tokens `origin/main` 3d91f41, v0.2.4 + the pipeline)

- `brand.mjs`: `declared`, `missing`, `svgIssues`, `markColor`, `bakeColor`, `pngSize`, `emit`,
  `drift`, `iconSetIssues`; CLI `node brand.mjs [manifest] [--check]`. Not in `files` or
  `exports` (E15, test-guarded).
- `brand/brand.json`: `color: {mark: {primary-text}, reversed: {background}}`, and empty
  `source`, `emitted`, `extras`.
- `test/brand.test.mjs`: 28 tests, run over `test/fixtures/brand/`. The shipped-manifest gates
  are vacuous because the manifest is empty.
- CI (`.github/workflows/ci.yml`): frozen install, `build.mjs --check`, `brand.mjs --check`,
  `contrast.mjs`, `node --test`, and a contrast mutation step.
- `package.json` is 0.2.4. Its `files` holds no `brand/` path, so a consumer installing the tag
  would get no brand file.
- Round 5's d2 files (`docs/brand/directions/round-5/d2-reed/`) came from a generator kept
  outside every repo (`_ops/brand/inf-brand-direction/`). Its viewBoxes do not start at 0 0.

## What ships

**One reproducible derivation, no redraw.** The owner picked the artboard as drawn and asked for
no changes. So the master is the d2 geometry itself: كَلِيـم shaped by HarfBuzz from
`Amiri-Bold.ttf` 1.002 (SHA-256 `cfccb794…4827`), overlaps merged, and the foot of the final meem
cut at 38 degrees. The only change is a translation that puts each viewBox at 0 0. Any other
stylisation would be a new design that the owner has not seen, so it is out of scope.

`brand/tools/outline.py` (Python, pinned in `brand/tools/requirements.txt`: fontTools 4.69.1,
uharfbuzz 0.57.0, skia-pathops 0.9.2, the round-5 method) writes every source SVG from fixed
parameters copied from `d2-reed/meta.json`. It checks both font files' SHA-256 and refuses
anything else. It takes the font directory as an argument, because fonts are never committed.
`--check` rebuilds in memory and exits 1 when a committed source differs. It is a developer
tool. CI has neither the fonts nor Python, and tokens CI stays Node-only.

| Source (`brand/src/`) | Composition |
| --- | --- |
| `mark.svg` | the master: the word with its vowel marks, tight viewBox (round 5's 0.03 pad) |
| `mark-square.svg` | the master on a 1:1 viewBox, 0.10 pad (favicon, app icons) |
| `lockup-ltr.svg` | Arabic at the left, Latin "kaleem" to its right, baseline-aligned (ratio 0.28, gap 0.14) |
| `lockup-rtl.svg` | stacked: Arabic above, Latin under it, indented 0.06 from the right edge, where RTL text starts. Composed for itself, not the LTR mirrored |
| `og-card.svg` | `lockup-ltr` centred on a `0 0 1200 630` viewBox, 720 wide |

The Latin is outlined from Fraunces at wght 500, opsz 72, SOFT 0, WONK 0 (SHA-256 `177ff6c0…abbb`),
because live `<text>` is banned (E5). Every source has `fill="currentColor"` only and
`<title>kaleem</title>`. In each lockup the Arabic path comes before the Latin one, with ids `ar`
and `la`. The Arabic accessible name كَلِيم (SELECTED.md) is the consumers' job: an inlined mark
in an Arabic page takes `aria-label="كَلِيم"`.

**Emitted (`brand/dist/`, committed, `node brand.mjs`).** These are the file names
`rch-pwa-manifest-head` already references (E6):

| id | file | from | size | background |
| --- | --- | --- | --- | --- |
| favicon-svg | `favicon.svg` | mark-square | vector | field |
| favicon-32 | `favicon-32.png` | mark-square | 32x32 | field |
| apple-touch-icon | `apple-touch-icon.png` | mark-square | 180x180 | field |
| icon-192 / icon-512 | `icon-192.png`, `icon-512.png` | mark-square | 192, 512 | field |
| og-card | `og.png` | og-card | 1200x630 | field |
| email-header / -2x | `email-header.png`, `email-header@2x.png` | lockup-ltr | 160 and 320 wide, height as emitted | none |

**Emitter change.** An emitted entry can name a `background` colour key. `emit()` paints a
rectangle over the viewBox in that resolved colour behind the mark, in both SVG and PNG output.
A new colour key, `field: "{background}"`, is added beside `mark` and `reversed`. The icons need
an opaque tile: iOS fills a transparent apple-touch-icon with black, and a transparent emerald
favicon on a dark browser tab measures 1.84 to 2.52:1 (`#146A51` on `#35363A`, `#202124`
and `#1F1F1F`), under SC 1.4.11's 3:1. The OG card needs one because link
previews show transparency as black or white, depending on the client. The email header stays
transparent, because it sits on the email card colour that `ntf-email-foundation`'s layout
already paints.

**Contrast (Task 9).** Two marks are covered. The mark on its field (`primary-text` on
`background`) is already declared at 4.5:1, with 6.03 in light and 9.99 in dark. The reversed
mark (`background` on `primary`) is added to `nonText` at 3.0:1, SC 1.4.11; today it measures
6.03 in light and 5.47 in dark.

**Package.** The version goes to `0.3.0`. `files` gains `brand/src` and `brand/dist`, and
`exports` gains `"./brand/*": "./brand/*"`. `brand.mjs`, `brand/tools` and `brand/brand.json`
stay unshipped. The README gains a short "Brand assets" section: what ships, the `currentColor`
rule, regeneration, and the Arabic accessible name.

## Deviations from the brand plan (for `inf-brand-close` to fold into ADR-0044 / usage.md)

1. **No stylised redraw** (Task 5 step 3). The picked artboard is the master, as described
   under "What ships".
2. **`outline.py` writes every source and has `--check`.** The plan described a one-off script
   for the raw outline. Adding skia-pathops follows round 5's method.
3. **The email header is not its own 4:1 composition** (Task 7). It is `lockup-ltr` at 160 and
   320 px wide. The d2 lockup is about 2:1, so in a 4:1 box it would sit off-centre once
   right-aligned in Arabic mail. A tight lockup sits at the start edge in both directions.
   `email-header.svg` is dropped.
4. **Opaque field behind the icons and the OG card**, through the manifest `background` key and
   the `field` colour.
5. **`files`/`exports` ship `brand/`.** The plan left this out, and without it the tag delivers
   no assets.

## Personal data, migrations, API, frontend

None. No personal data (ADR-0023: nothing collected, stored or shown), no model, migration,
endpoint or route. No user-facing surface changes until the consumer units re-pin.

## Module boundaries

`tokens` only (`design-system`). No backend module, so no import-linter contract changes. ADR-0043
already covers tokens carrying brand assets, so no new ADR is needed. ADR-0044 belongs to
`inf-brand-close`.

## Out of scope

- Consumer swaps: the dashboard Wordmark and icons, marketing's mark and `og:image`, the backend
  email raster. The meta pointer move and the staging check.
- Re-pinning consumers, and moving the meta `tokens` gitlink (G3: that happens only with the
  release landing).
- A dark-scheme favicon, per-locale OG cards, an Arabic-specific email header.
- Shipping the Amiri webfont (the display companion). Consumer units own it.
- Stationery and the deck template (`dec-brand-extended-programme`: deferred).

## Test plan

Gates (`node --test test/*.test.mjs`, plus CI's `brand.mjs --check` and `contrast.mjs`), each
written red first:

1. The shipped manifest declares exactly the 5 sources and 8 emitted ids above. Every shipped
   source passes `svgIssues`, has a `0 0` viewBox origin and has `<title>kaleem</title>`. Both
   lockups carry `ar` before `la`.
2. The shipped declarations all exist (the existing gate, now non-vacuous). `iconSetIssues()` and
   `drift()` are empty on the shipped manifest.
3. `withBackground(svg, colour)` adds one rect covering the viewBox, placed before the first
   path. `background` with an unknown key throws.
4. Every emitted PNG with `background` is opaque at its top-left pixel, in the resolved `field`
   colour. The email header's top-left pixel is transparent. This uses a dependency-free reader:
   `node:zlib` and the RGBA8 header checked, failing closed on any other format.
5. Every emitted entry's colour on its background is a pair declared in `contrast-pairs.json`, so
   an undeclared pair fails. The reversed pair is declared too.
6. `package.json` is version 0.3.0, and `files` ships `brand/src` and `brand/dist`. The E15
   test becomes wildcard-aware: an `exports` key with `*` is matched as a pattern, so no key
   (`./brand/*` or a future `./*`) can resolve `./brand.mjs`. `files` must not ship `brand.mjs`,
   `brand/tools` or `brand/brand.json`. The pipeline handed down this fix.
7. `outline.py --check` exits 0 on the committed sources and 1 when a coordinate changes. This runs
   locally only; the limit is stated in the PR.

Mutation checks, each seen red and then restored: delete `brand/src/mark.svg`; append a byte to
`brand/dist/favicon.svg`; drop `background` from `icon-192`; point the reversed pair at
`muted-foreground`; remove the new pair; add `"./*": "./*"` to `exports`; change one
coordinate under `outline.py --check`.

Equivalence to the pick: render round 5's `d2-reed/mark.svg`, `square.svg` and both lockups, and
the new sources, at 512 px through resvg, then compare them pixel by pixel. Any difference beyond
anti-aliased edges stops the work and goes to the owner.

**e2e: none, by design.** `tokens` has no user-facing surface. The consumer units carry the
flows: mark name and visibility, favicon 200, and the marketing harness. At hand-back, the D3
row text goes to the conductor: "`tokens` — brand mark assets | ❌ by design | file assets
only; gated by node tests (presence, hygiene, size, opacity, drift, declared contrast pairs),
each mutation-checked; derivation reproducible by `brand/tools/outline.py --check` locally,
not in CI".

## Owner gates and what stays owed

- `hg-brand-letterforms`: the owner confirms كَلِيم reads correctly in the shipped `mark.svg` and
  both lockups: joins, final forms, both vowel marks, the tatweel and the nib cut.
- `hg-brand-legibility`: the mark at 16 and 32 px, in both themes, plus the emitted favicon-32
  and the OG card.

Both gates review a private review canvas built from the branch's assets. The tokens PR merges,
and v0.3.0 is tagged on its merge commit (by the conductor), only after both pass. Deferred and
owed, without blocking the build: `hg-arabic-review` (README Arabic wording), legal/counsel
(OFL use of outlined glyphs in a logo), `hg-mail-client-render` (the transparent email header in
real clients), `hg-phone-pass`.

## Open questions

None. The direction, form, typeface and companion were settled on 2026-12-15. The deviations
above are execution choices that the two owner gates review.

> **Shipped 2026-12-15.** Owner passed `hg-brand-letterforms` and `hg-brand-legibility` on the review canvas; tokens PR #10 merged as `3df18bf` and tagged `v0.3.0`. The meta tokens pointer moves in `inf-brand-release-deploy`.
