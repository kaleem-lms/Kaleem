---
name: inf-brand-marketing
phase: v1 (brand stream, wave 5)
modules: [design-system]
status: draft
created: 2026-12-15
closed: null
---

## Goal

Put the picked brand (`d2-reed`, كَلِيم, `@kaleem/tokens` v0.3.0) on the marketing site:
re-pin the tokens package, replace the two hand-built Latin wordmarks with the inlined mark,
replace Astro's stock favicon with the brand icons, add an absolute `og:image` with the OG card,
and host the email-header rasters that `inf-brand-email-header` will point mail at. This is brand
plan Task 11 (`docs/superpowers/plans/2026-09-14-brand-identity.md`), corrected below against
today's code.

Decisions cited: `dec-brand-direction` (rewrite brief, then `d2-reed` picked 2026-12-15, spec
Errata E16), `dec-brand-typeface` (Amiri Bold), `dec-brand-email-header` (marketing hosts the
raster, the backend swaps it in later), `dec-indexing` (unchanged). No ADR (`needs_adr: none`;
ADR-0043 already says consumers take assets from `brand/`). Owner gates `hg-brand-letterforms`
and `hg-brand-legibility` passed before the v0.3.0 tag. Deferred by the owner's standing
decision and owed at the final pass: `hg-arabic-review` (one new Arabic string, the mark's
accessible name, which the owner already fixed as كَلِيم in `SELECTED.md`) and `hg-phone-pass`.

## State at `origin/main` (marketing `193d07f`, tokens tag `v0.3.0`, meta `98cb9d7`)

- `package.json` pins `@kaleem/tokens` to `#v0.2.4`. v0.3.0 changes no CSS token: its diff from
  v0.2.4 outside `brand/` is one added contrast pair and `package.json` (`files` gains
  `brand/src`, `brand/dist`; `exports` gains `"./brand/*"`).
- v0.3.0 ships `brand/src/{mark,mark-square,lockup-ltr,lockup-rtl,og-card}.svg` (colourless,
  `fill="currentColor"`, each with `<title>kaleem</title>`; the lockups carry `id="ar"` and
  `id="la"` paths) and `brand/dist/` (`favicon.svg`, `favicon-32.png`, `apple-touch-icon.png`
  180, `icon-192.png`, `icon-512.png`, `og.png` 1200x630, `email-header.png` 160x81,
  `email-header@2x.png` 320x163). No `.ico`.
- `src/layouts/Layout.astro`: the header's first link is the text `kaleem` in `font-display`
  with `text-primary-text`, on every page and both locales. The head has the Open Graph set
  from `rch-mkt-seo-infra`, `twitter:card=summary`, **no `og:image` and no `<link rel="icon">`**.
- `src/components/HomePage.astro`: `<h1>kaleem<span class="text-accent">.</span></h1>`.
- `public/` holds Astro's stock `favicon.ico` and `favicon.svg` (the Astro logo).
- `astro.config.mjs` already sets `site` from the required `PUBLIC_SITE_URL`, and
  `src/lib/urls.ts` `siteUrl()` builds absolute URLs from it, under vitest too
  (`vitest.config.ts` sets `https://kaleem.test`). So plan Errata E13 (`Astro.url` because
  `Astro.site` is undefined in the container) no longer applies: `og:image` uses `siteUrl()`,
  as the canonical URL already does.
- CSP (report-only) is `img-src 'self' data:`; CI refuses a built page with an inline `<style>`,
  a `style=""` attribute or an inline handler. The source SVGs have none.
- Marketing cannot reach the dark theme (marketing `CLAUDE.md`), so "both themes" is light only.

## User flow

1. A visitor opens `/` or `/ar/`. The header's home link shows the mark, not the Latin text. Its
   accessible name is the brand name in the page's language: `kaleem` in English, كَلِيم in
   Arabic (brief, Accessibility). It keeps its 40px minimum height and stays at the inline start.
2. On the home page the `<h1>` holds the locale's **lockup**: `lockup-ltr` on `/`, the stacked
   `lockup-rtl` on `/ar/`. The lockup, not the bare mark, because it keeps the Latin name visible
   to the reader who cannot read Arabic, and the RTL lockup is its own composition (SELECTED.md).
   The `<h1>` keeps its heading role; the lockup sits in a `<span role="img" aria-label>` inside it
   (plan E9a), so the heading's name is the brand name. The tagline stays.
3. Every SVG is **inlined** (`?raw` + `set:html`), never `<img src>`: an external SVG does not
   inherit `currentColor` and would render black. The colour comes from `text-primary-text`.
   Under forced colours the inline path follows `currentColor`, so the mark stays visible.
4. The browser tab shows the brand favicon: SVG first, a 32px PNG for browsers without SVG
   icons, and the 180px `apple-touch-icon`. `/favicon.ico` is removed (it was the Astro logo, and
   v0.3.0 ships no `.ico`); a request for it answers 404 like any missing file.
5. A link preview shows the OG card: `og:image` is the absolute `<site>/og.png`, with
   `og:image:width` 1200, `og:image:height` 630, `og:image:type` `image/png` and `og:image:alt`
   (the brand name in the page's language); `twitter:card` becomes `summary_large_image`. One card
   for both locales (the card carries both scripts).
6. `<site>/email-header.png` and `<site>/email-header@2x.png` are served for the email layout.
   Nothing links to them from a page; `inf-brand-email-header` reads their base URL from its own
   environment variable.

Error cases: none at runtime (static site). A build with a missing or broken asset is caught by
the unit test that compares each served file with the pinned package (Test plan).

## Data model delta

None. No personal data is read, stored or shown (ADR-0023: nothing to declare).

## API delta

None. No backend change; the email swap is `inf-brand-email-header`.

## Frontend

Marketing only (no dashboard route). Files:

- `package.json`, `pnpm-lock.yaml`: `@kaleem/tokens` to `github:kaleem-lms/tokens#v0.3.0` (a
  dependency change: one per repo at a time).
- `src/components/BrandMark.astro` (new): renders one brand SVG, inlined, in
  `<span role="img" aria-label={name}>`, sized by a height utility with its `<svg>` child at
  `h-full w-auto`. Props: `variant` (`mark` | `lockup`), `locale`, `class`. `lockup` picks
  `lockup-ltr` or `lockup-rtl` from `dirFor(locale)`. It sets no colour: it inherits.
- `src/i18n/en.ts`, `ar.ts`: `brand.name` (`kaleem`, كَلِيم). No hardcoded UI text.
- `src/layouts/Layout.astro`: the header home link holds `<BrandMark variant="mark">` (32px
  tall, inside the existing 40px link; the link keeps its one colour, `text-primary-text`); the
  head gains the three icon links and the `og:image*` tags, and `twitter:card` changes.
- `src/components/HomePage.astro`: the `<h1>` holds `<BrandMark variant="lockup">`.
- `public/`: copies of `favicon.svg`, `favicon-32.png`, `apple-touch-icon.png`, `og.png`,
  `email-header.png`, `email-header@2x.png` from `node_modules/@kaleem/tokens/brand/dist/`;
  `favicon.ico` deleted. `icon-192`/`icon-512` are not copied: marketing has no web manifest
  (plan E6), so nothing would reference them.
- `docs/architecture/marketing.md` (meta): the brand line and the "no `og:image`" line updated.

"Done" = built, deployed to staging by `inf-brand-release-deploy`, and seen in a real browser in
both locales (light theme only, which is all the site has).

## Module boundaries

`design-system` only; no Python module, no event, `import-linter` not engaged. Marketing reads
`@kaleem/tokens` only through its `exports` (`./brand/*`), per ADR-0043.

## Landing constraint

G3 (`scripts/check-token-pin.mjs` in meta CI) fails unless dashboard and marketing pin the same
tag **and** the tokens gitlink is that tag's commit. So a meta PR that moves only the marketing
pointer to this branch is red by design. This unit's marketing branch is proven and landed by
`inf-brand-release-deploy`, which moves tokens, dashboard and marketing together in one queue
slot (programme entry). Hand-back is the marketing branch, green on its own local gate.

## Out of scope

- The dashboard (`inf-brand-dashboard`), the email template swap (`inf-brand-email-header`),
  the pointer moves and staging deploy (`inf-brand-release-deploy`), `usage.md` and ADR-0044
  (`inf-brand-close`).
- The Amiri webfont as the Arabic display companion. `SELECTED.md` gives it to the consumer units,
  but no unit's summary carries it and nothing on this site needs it once the home `<h1>` is an
  image. The existing `ISSUES.md` entry (Arabic `font-display` headings fall to the platform
  serif) stays the tracker.
- A logo in the JSON-LD `Organization` (the comment in `seo.ts` says "no logo, no claims"; not
  changed here), a web manifest, a theme switch.

## Test plan

Unit (vitest, through the Astro container; each written first and seen red):

- Layout: the header home link holds `<span role="img" aria-label="kaleem">` with an inline
  `<svg` (en, `href="/"`) and `aria-label="كَلِيم"` (ar, `href="/ar/"`); it still carries exactly one
  text colour, `text-primary-text`.
- Layout head: `<link rel="icon" type="image/svg+xml" href="/favicon.svg">`, the 32x32 PNG icon,
  the `apple-touch-icon`; `og:image` = `https://kaleem.test/og.png`, its width, height, type and
  per-locale alt; `twitter:card` = `summary_large_image`.
- Home: the `<h1>` contains the lockup span with the locale's name, and the byte-exact
  `lockup-ltr.svg` (en) or `lockup-rtl.svg` (ar) read from the pinned package; no `role` on the
  `<h1>`; tagline still present.
- Assets: each of the six `public/` files is byte-identical to the pinned package's
  `brand/dist/` file (a later re-pin without a re-copy goes red), and `public/favicon.ico` is gone.
- Coverage stays 100/100/100 (floor untouched).

e2e (marketing harness, Chromium, against `astro preview` of the built site; new
`e2e/brand.spec.ts`, about 5 s):

1. Per locale (`/`, `/ar/`): the level-1 heading is named by the brand name; the header link is
   too; the mark's `<path>` computed `fill` equals its span's computed `color` and is not
   `rgb(0, 0, 0)` (proves the inline `currentColor` path; red if the SVG became an `<img>`); with
   `forcedColors: "active"` the fill still equals the span's colour.
2. `og:image` is absolute under `PUBLIC_SITE_URL`; its local path answers 200 `image/png`, with
   the PNG signature and IHDR 1200x630 (bytes, not status).
3. Every `link[rel~="icon"]` and `apple-touch-icon` answers 200 with its declared type, PNG IHDR
   equal to its `sizes`; the SVG body starts with `<svg`. The two email headers answer 200
   `image/png` at 160x81 and 320x163.

The existing sweeps then cover the new header on every route in `e2e/routes.ts`: axe (WCAG 2.2
A/AA, contrast asserted to run), reflow at 320/360/430, the header's 24x24 and inline-start
check, and `check-security-headers.sh` over `dist/` (no inline style). Mutation checks per plan.

**Not covered:** how real link-preview tools render the card and how Safari/iOS shows the icons
(no Apple device in this project); the dark theme (unreachable); the email clients
(`hg-mail-client-render`, with `inf-brand-email-header`).

## Open questions

None. The hero showing the lockup rather than the bare mark is this spec's reading of "the mark
inside the h1" (programme summary), for the reason in User flow 2; the conductor may overrule it
at approval without changing anything else here.
