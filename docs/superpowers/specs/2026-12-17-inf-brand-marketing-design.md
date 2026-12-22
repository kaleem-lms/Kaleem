---
name: inf-brand-marketing
phase: v1 (brand stream, wave 5)
modules: [design-system]
status: draft
created: 2026-12-17
closed: null
---

## Goal

Finish `inf-brand-marketing`. Its four summary items (re-pin `@kaleem/tokens` v0.3.0, the mark
inside the `<h1>`, an absolute `og:image`, hosting the email-header PNGs) are already done. They
were specified in `2026-12-15-inf-brand-marketing-design.md` and landed in marketing `044225d`
through `inf-brand-release-deploy` (marketing #20, meta #375). One defect is left. The inlined
SVG still carries the package's `<title>kaleem</title>`, so `/ar/` has a Latin `<title>` in its
header mark and in its `<h1>` lockup, and on hover both show an English tooltip. This unit
removes that `<title>` from the inlined SVG on every page in both locales. It follows what the
dashboard's `Wordmark` already does (`dashboard/src/ui/wordmark.tsx`, tested in
`wordmark.test.tsx`: "carries no `<title>`, so the name is announced once and shows no
tooltip"), so both surfaces give the brand one name, from one source.

Decisions cited: `dec-brand-direction` and `dec-brand-typeface` (unchanged). No ADR. No owner
gate. `hg-arabic-review` is unaffected, because no string changes.

## State at `origin/main` (marketing `85bab33`, tokens `v0.3.0`, meta `b5d5f92`)

- `src/components/BrandMark.astro` inlines `mark.svg`, `lockup-ltr.svg` or `lockup-rtl.svg`
  (`?raw` + `set:html`) inside `<span role="img" aria-label={brand.name}>`. Its comment says the
  SVG's own `<title>` "stays the Latin name in both locales". Each of the three files has exactly
  one `<title>kaleem</title>` on its own line, right after the `<svg>` tag.
- It is used twice: in the header home link (`Layout.astro`, every page) and in the home `<h1>`
  (`HomePage.astro`).
- `tests/home.test.ts` asserts that the page contains the package file byte for byte
  (`brandSvg("lockup-ltr.svg")` / `("lockup-rtl.svg")`). `e2e/brand.spec.ts` flow 1 checks the
  accessible names and the painted fill in both locales.

## User flow

1. A visitor opens any page at `/` or `/ar/…`. The header mark, and on the home page the
   `<h1>` lockup, are named only by the span's `aria-label`: `kaleem` in English, كَلِيم in
   Arabic. This is unchanged.
2. Hovering the mark or the lockup shows no tooltip in either locale. Before this unit both
   locales showed `kaleem`.
3. The document `<title>` in `<head>` is the only `<title>` in the page.

There are no error cases (static site).

## Data model delta / API delta

None. No personal data is involved (ADR-0023: nothing to declare). No backend change.

## Frontend

Marketing only. Files:

- `src/components/BrandMark.astro`: strip the one `<title>…</title>` (and the line break after it)
  from the chosen SVG string before `set:html`, and rewrite the comment to match. Nothing else
  changes: the span, its name, its classes and the inherited colour stay as they are.
- `tests/home.test.ts`, `tests/layout.test.ts`, `tests/brand-assets.test.ts`, `e2e/brand.spec.ts`
  (see Test plan).
- `docs/architecture/marketing.md` (meta): the Brand bullet says the inlined SVG carries no
  `<title>`. The CLAUDE.md D3 row for `marketing` — brand gains the new assertion.

"Done" means built, deployed to staging, and checked in a real browser at `/` and `/ar/`. There
is no `<title>` inside either span, and hovering shows no tooltip.

## Module boundaries

`design-system` only. No Python module, no event, and `import-linter` is not engaged. No change
to `package.json` or the lockfile, so this is not a dependency-changing unit.

## Out of scope

- Changing the package SVGs in `tokens`. They are also served as files, where a `<title>` is
  harmless, and dashboard and marketing both strip it on inlining.
- Everything else under the brand: the email swap (`inf-brand-email-header`), `usage.md` and
  ADR-0044 (`inf-brand-close`).

## Test plan

Unit (vitest through the Astro container). Each test is written first and seen red on
`origin/main`:

- `tests/layout.test.ts`: for `en` and `ar`, the rendered page holds exactly one `<title>` (the
  document's, in `<head>`), and the header home link's SVG has none. `ar` is red today, and so
  is `en` (both carry the inner `<title>`).
- `tests/home.test.ts`: for both locales, the page holds exactly one `<title>`. The byte-exact
  check now compares against the package file with its `<title>` line removed, so every other
  byte of the lockup is still pinned.
- `tests/brand-assets.test.ts`: each of the three inlined package SVGs holds exactly one
  `<title>` element. This guard means a re-pin that adds a second `<title>` fails here instead
  of leaving one behind on the page.
- Coverage stays 100/100/100. The change is branch-free. Floors are not edited.

e2e (`e2e/brand.spec.ts` flow 1, which runs once per locale, about 0 s added): both
`span[role=img]` contain zero `title` elements. Mutation check: build with the strip reverted,
see flow 1 go red on `/` and `/ar/`, then restore it.

**Not covered:** tooltip behaviour in Safari and on iOS (there is no Apple device in this
project), and how a screen reader actually announces the name (the AT pass is `hg-phone-pass`,
deferred).

## Open questions

None.
