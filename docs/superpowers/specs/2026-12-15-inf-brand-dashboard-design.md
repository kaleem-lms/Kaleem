---
name: inf-brand-dashboard
phase: v1 (wave 5, brand stream)
modules: [design-system, shell]
status: shipped
created: 2026-12-15
closed: 2026-12-17
---

## Goal

The dashboard still shows the pre-brand stand-ins. The signed-in topbar
(`src/features/shell/AppTopbar.tsx:46`) and the signed-out auth header (`src/ui/auth-layout.tsx:10`)
each hand-build the same text wordmark, `kaleem<span className="text-accent">.</span>`. Each dot
needs its own G2 exemption (`TEXT_ON_SURFACE_ALLOW` in `scripts/check-colors.mjs`). The four
PNG icons in `public/` are the interim lowercase `k` that `rch-pwa-manifest-head` drew
(`scripts/render-interim-icons.mjs`). There is no SVG favicon. The owner's mark, كَلِيم from
direction `d2-reed`, shipped in `@kaleem/tokens` **v0.3.0** (tokens PR #10, merge commit
`3df18bf`): the colourless sources in `brand/src/` and the emitted icon set in `brand/dist/`. The
dashboard still pins `v0.2.4`.

This unit re-pins the dashboard to v0.3.0. It replaces both hand-built wordmarks with one
`Wordmark` component that draws the mark from the package. It deletes the two G2 exemptions,
which become dead, and copies the brand icon set over the interim files under the same names, so
the manifest does not change. This is brand plan Task 10
(`docs/superpowers/plans/2026-09-14-brand-identity.md`), corrected below against dashboard
`origin/main` `6dace95`.

## Decisions taken here (conductor)

- **The mark alone, not a lockup, in both dashboard slots.** The brand spec's Frontend section
  says "The RTL lockup is used when `dir="rtl"`". The two slots are 32 to 40px tall. At those
  heights, the Latin line of the side-by-side LTR lockup (aspect about 2:1) and of the stacked
  RTL lockup comes out at roughly 8 to 12px, below what the brief asks the mark to hold. The mark
  is the Arabic word itself. It reads the same in both directions, and the brief tests it at 16
  and 32px. Lockups stay for surfaces that have room for them: marketing, email and the OG card.
  `inf-brand-close` records this in `docs/brand/usage.md`.
- **The accessible name follows the locale**, as the brief requires ("Accessibility"): `kaleem` in
  English and كَلِيم in Arabic. The name is a new key, `brand.name`, in `common.json` (en and ar).
  It is the owner-picked form, not draft copy, so it does not wait on `hg-arabic-review`.
- **Inline, not `<img>`.** The source paints with `currentColor`. An `<img src>` does not inherit
  colour, so the mark would render black in both themes. `Wordmark` reads `viewBox` and each path's
  `d` from `@kaleem/tokens/brand/src/mark.svg?raw` and renders them as JSX
  (`<svg role="img" aria-label>`). This avoids `dangerouslySetInnerHTML`, which Biome's
  recommended rules refuse, and drops the source's `<title>`, which would otherwise give the mark
  a second name and a tooltip. The colour class is `text-primary-text`, the token alias
  `brand.json` binds the mark to (`color.mark = {primary-text}`). tokens v0.3.0 declares that pair
  in `contrast-pairs.json`.
- **Dead files go in the same change.** `public/icons.svg` goes, as `ISSUES.md` asks: Vite's sprite,
  never referenced, and it asks for removal by "a unit that already touches `public/`". So does
  `scripts/render-interim-icons.mjs`. With the real art in place, running it again would overwrite
  the brand icons with the interim `k`.

## User flow

1. A signed-out visitor on `/login` (or any auth page) sees the mark in the header at every width,
   in the primary-text colour in both themes. A screen reader announces an image named "kaleem",
   or كَلِيم under the Arabic UI.
2. A signed-in user sees the mark in the topbar from 640px (`sm`) up. Below `sm` it stays hidden.
   That is the existing reflow fix at `AppTopbar.tsx:36-45`, which this unit keeps. At 640px the
   topbar must not scroll sideways.
3. The browser tab shows the SVG favicon, or `favicon-32.png` where SVG favicons are not supported.
   An installed app and an iOS home-screen icon use the brand PNGs under the names they already
   have.
4. Failure case: the mark is a static import compiled into the bundle, so there is no load error
   state. A missing icon file would come back as the SPA shell with `200 text/html`. The e2e and
   unit tests assert media type and bytes, never the status alone.

## Data model delta

None. No personal data is read, stored or shown (ADR-0023: none collected, no retention, no
viewers).

## API delta

None.

## Frontend

- **New:** `src/ui/wordmark.tsx` exports `Wordmark({ className })` and is exported from
  `src/ui/index.ts`. It renders the mark with the locale's accessible name in `text-primary-text`.
  The caller sets size and visibility.
- **`AppTopbar.tsx`:** the span at line 45-47 becomes `<Wordmark className="hidden h-8 w-auto
  shrink-0 sm:block" />`. The reflow comment stays, adjusted to say "mark".
- **`auth-layout.tsx`:** the span at line 9-11 becomes `<Wordmark className="h-10 w-auto" />`.
- **`scripts/check-colors.mjs`:** `TEXT_ON_SURFACE_ALLOW`, its comment and its lookup are removed.
  Both of its entries were the wordmark dots, so `text-accent` and `text-primary` as text are
  banned everywhere, with no exceptions.
- **`index.html`:** adds `<link rel="icon" type="image/svg+xml" href="/favicon.svg">` beside the
  existing PNG icon link. The manifest link, the touch-icon link and `theme-color` are unchanged.
- **`public/`:** `favicon.svg`, `favicon-32.png`, `icon-192.png`, `icon-512.png` and
  `apple-touch-icon.png` are copied byte-for-byte from `@kaleem/tokens/brand/dist/`.
  `site.webmanifest` is unchanged (E6). `icons.svg` is deleted.
- **`package.json` / `pnpm-lock.yaml`:** `@kaleem/tokens` moves to `#v0.3.0`. This is a dependency
  change. Between v0.2.4 and v0.3.0 the CSS is unchanged; only `brand/` and nine lines of
  `contrast-pairs.json` were added.
- No new routes. Every state is static. "Done" means built, deployed to staging, and seen in a real
  browser in both themes and both directions.

## Module boundaries

Dashboard design system and shell only. No backend module, no events.

## Out of scope

- Making the mark a link to `/`. That is a behaviour change and stays an `ISSUES.md` entry (D10).
- Lockups, a maskable icon and a localised manifest (`lang: en` stays, as `rch-pwa-manifest-head`
  stated).
- Moving the meta `tokens` pointer and the marketing pin. Both belong to `inf-brand-release-deploy`
  and `inf-brand-marketing`; see the landing note below.
- The stale wordmark exemption text in `docs/architecture/design-system.md` and `docs/brand/usage.md`
  (`inf-brand-close`).
- Coverage floors (`dec-floor-ownership`).

## Landing note (for the conductor)

G3 (`scripts/check-token-pin.mjs`, meta CI) fails if the dashboard and marketing pins differ, or if
the meta `tokens` gitlink is not the pinned tag's commit. This branch's pin cannot be proven in a
meta PR that moves only the dashboard. Prove it, and land it, in the single
`inf-brand-release-deploy` slot, together with the tokens pointer at `3df18bf` and
`inf-brand-marketing`'s pin. The dashboard PR itself can merge into dashboard `main` first, since
submodules run no CI of their own.

## Test plan

Unit (vitest, through `_tools/dashboard-gate.sh`):
- `src/ui/wordmark.test.tsx`:
  - The rendered element has role `img` and is named "kaleem" in en and كَلِيم in ar.
  - Its `viewBox` and path `d` equal the values read from the installed
    `node_modules/@kaleem/tokens/brand/src/mark.svg`.
  - `fill` is `currentColor`, and the class includes `text-primary-text`.
  - It has no `<title>` and no axe violations.
- `AppTopbar.test.tsx:56` and `auth-layout.test.tsx:23`: `getByText` becomes
  `getByRole("img", { name: "kaleem" })`.
- `src/test/web-manifest.test.ts`:
  - The rule that `favicon.svg` must not exist becomes: `favicon.svg` is linked as
    `rel="icon" type="image/svg+xml"`.
  - Exactly two `rel="icon"` links (PNG 32 and SVG).
  - Each of the five public icons is byte-equal to the installed `brand/dist` file. This is the
    re-pin drift guard.
  - `icons.svg` is absent.
- G2: with the exemptions gone, adding `text-accent` back as text in either file makes
  `node scripts/check-colors.mjs` exit 1 (a mutation check, then reverted).

e2e (`e2e/wordmark.spec.ts`, new, about 15 s, plus one flow in `e2e/manifest.spec.ts`):
- Signed out, `/login` at 320px: the mark is visible and named "kaleem", and named كَلِيم with
  `kaleem-locale=ar`. Its computed `fill` equals the installed tokens' resolved `primary-text` in
  light and in dark.
- Signed in (an existing seeded account, read-only) on `/`: at 639px the mark is not visible; at
  640px it is visible and named, in en and ar; at 640px `widestOverflow` finds nothing (no sideways
  scroll).
- `manifest.spec.ts`: the `rel="icon"` SVG link answers 200 with `image/svg+xml` and SVG bytes, not
  the SPA shell.
- The existing sweeps (axe in both themes, Arabic, reflow at 320/360/430, touch targets) cover the
  new markup unchanged.
- **Not covered:**
  - How the favicon looks in a real browser tab or on a real home screen (D9 click-through on
    staging; `rch-pwa-device-verification`).
  - Forced-colours mode. `currentColor` maps to `CanvasText`, but no gate here emulates it.
  - Safari and iOS (no Apple device in this project).

Owed human gates, deferred by owner decision and not blocking: `hg-phone-pass`, the mark on a real
phone. No `hg-arabic-review` item, because كَلِيم is the owner's pick.

## Open questions

None.
