---
spec: docs/superpowers/specs/2026-12-15-inf-brand-marketing-design.md
status: draft
---

Branch `feat/inf-brand-marketing` in marketing (worktree
`/home/abdulkhalek/Projects/kaleem-worktrees/marketing-inf-brand-marketing`, runbook section 1)
and meta (docs only). No migration. **One dependency change** (the tokens re-pin): the conductor
clears marketing's lockfile slot first. Shared file: `src/layouts/Layout.astro`; no other
marketing unit may be editing it at the same time.

Gates only through `_tools/marketing-gate.sh` (it sets `PUBLIC_SITE_URL`/`PUBLIC_APP_URL`):

```bash
M=/home/abdulkhalek/Projects/kaleem-worktrees/marketing-inf-brand-marketing
MW=/home/abdulkhalek/Projects/kaleem-worktrees/meta-inf-brand-marketing
G=/home/abdulkhalek/Projects/kaleem-worktrees/_tools/marketing-gate.sh
"${G}" "${M}" -- tests/layout.test.ts     # TDD loop, 2 workers
"${G}" "${M}" "${MW}"                       # full: check, coverage, build, nginx + header checks, e2e x2
```

## Steps

1. [ ] **Re-pin and copy the assets.** In `${M}`:
   `npx -y pnpm@10.28.0 add "@kaleem/tokens@github:kaleem-lms/tokens#v0.3.0"`, then
   `pnpm install --frozen-lockfile` must pass. Copy `favicon.svg favicon-32.png
   apple-touch-icon.png og.png email-header.png email-header@2x.png` from
   `node_modules/@kaleem/tokens/brand/dist/` into `public/`; `git rm public/favicon.ico`
   (the new `favicon.svg` overwrites the Astro one). **Test first**, `tests/brand-assets.test.ts`:
   for each of the six names, `readFileSync(public/<f>)` equals
   `readFileSync(node_modules/@kaleem/tokens/brand/dist/<f>)`; `existsSync(public/favicon.ico)`
   is false. Red before the copy, green after.
   Mutation: flip one byte in `public/og.png`, see red; restore.

2. [ ] **`brand.name` strings.** Add `brand: { name: "kaleem" }` to `src/i18n/en.ts` and
   `brand: { name: "كَلِيم" }` to `ar.ts` (the vocalised form, U+0643 U+064E U+0644 U+0650 U+064A
   U+0645, exactly as `SELECTED.md`). `tests/i18n.test.ts` keeps passing (key parity, no blank string).

3. [ ] **Header mark. Tests first** in `tests/layout.test.ts` ("header"):
   - replace "links the wordmark to the locale's home" with: en matches
     `/<a href="\/"[^>]*><span role="img" aria-label="kaleem"[^>]*><svg /`, ar the same with
     `href="\/ar\/"` and `aria-label="كَلِيم"`;
   - in "gives each header link exactly one text colour", find the home link by its `href`
     (not by the text `kaleem`, which is gone) and keep `["text-primary-text"]`.
   See red. Then create `src/components/BrandMark.astro`:
   ```astro
   ---
   import mark from "@kaleem/tokens/brand/src/mark.svg?raw";
   import lockupLtr from "@kaleem/tokens/brand/src/lockup-ltr.svg?raw";
   import lockupRtl from "@kaleem/tokens/brand/src/lockup-rtl.svg?raw";
   import { dirFor, messages, type Locale } from "../i18n";
   interface Props { variant: "mark" | "lockup"; locale: Locale; class?: string }
   const { variant, locale, class: size } = Astro.props;
   const svg = variant === "mark" ? mark : dirFor(locale) === "rtl" ? lockupRtl : lockupLtr;
   ---
   <span role="img" aria-label={messages(locale).brand.name}
     class:list={["inline-block *:h-full *:w-auto", size]} set:html={svg} />
   ```
   In `Layout.astro` the home link's text becomes `<BrandMark variant="mark" locale={locale}
   class="h-8" />`; drop `font-display text-xl font-semibold`, keep `text-primary-text`. Green.
   Check the built CSS really has `*:h-full` (`grep` in `dist/_astro/*.css`), and that no
   `style=` reached `dist/` (the full gate's header check does it).
   Mutation: render the mark as `<img src>` in a scratch edit; the unit test goes red.

4. [ ] **Hero lockup. Tests first** in `tests/home.test.ts`: replace both `/<h1[^>]*>kaleem/` with
   a match for `<h1` (no `role=`) followed by `<span role="img" aria-label="<name>"`, and assert the
   page contains `readFileSync(node_modules/@kaleem/tokens/brand/src/lockup-ltr.svg)` (en) or
   `lockup-rtl.svg` (ar) verbatim (trimmed). Red. Then in `HomePage.astro` the `<h1>` becomes
   `<h1 class="text-primary-text"><BrandMark variant="lockup" locale={locale} class="h-28" /></h1>`
   (the accent dot goes). Green. Mutation: swap the ltr/rtl branch in `BrandMark`; both locale
   tests go red.

5. [ ] **Head tags. Tests first** in `tests/layout.test.ts` ("search and sharing head"), per locale:
   `<link rel="icon" type="image/svg+xml" href="/favicon.svg">`,
   `<link rel="icon" type="image/png" sizes="32x32" href="/favicon-32.png">`,
   `<link rel="apple-touch-icon" href="/apple-touch-icon.png">`,
   `<meta property="og:image" content="https://kaleem.test/og.png">`, `og:image:width` 1200,
   `og:image:height` 630, `og:image:type` `image/png`, `og:image:alt` = the locale's
   `brand.name`; change the existing `twitter:card` assertion to `summary_large_image`. Red. Then
   add the tags to `Layout.astro`'s head, with `siteUrl("/og.png")` (already imported; not
   `Astro.url`, see spec State). Green.

6. [ ] **e2e. Write `e2e/brand.spec.ts`** (the three flows in the spec's Test plan; PNG bytes
   read with `request.get` and the IHDR width/height at bytes 16-23, as the dashboard's manifest
   flow does; `page.emulateMedia({ forcedColors: "active" })` for the forced-colours case).
   Expected cost about 5 s. Run `"${G}" "${M}" "${MW}" --build noindex` then
   `"${G}" "${M}" "${MW}" --e2e noindex`. Mutation checks, each on a scratch edit, rebuilt:
   - inline SVG replaced by `<img src="/favicon.svg">` in `BrandMark` -> flow 1 red (no `path`);
   - `og:image` made relative (`/og.png`) -> flow 2 red;
   - `public/favicon-32.png` replaced by `icon-192.png` -> flow 3 red (IHDR 192, not 32).
   Existing `locale.spec.ts` header flow (3 links, at least 24x24, wordmark at the inline start)
   and `site.spec.ts` axe/reflow sweeps must stay green unchanged.

7. [ ] **Full gate and hand-back.** `"${G}" "${M}" "${MW}"` rc 0 (coverage 100/100/100, both
   `PUBLIC_INDEXING` e2e runs). Then runbook section 3: merge `origin/main` (never rebase), clean
   tree, `gitleaks-range.sh "${M}" origin/main..HEAD` CLEAN, floor grep empty. Commits:
   `feat(marketing): brand mark, icons and OG card from tokens v0.3.0` (explicit paths:
   `package.json pnpm-lock.yaml public src tests e2e`). Hand-back `needs: dependency change;
   lands with inf-brand-release-deploy (G3)`.

8. [ ] **Meta docs (in this meta worktree, landed by the conductor with the release PR).**
   `docs/architecture/marketing.md`: the brand is the mark (header) and the locale's lockup (home
   `<h1>`), icons, `og:image` and the hosted email headers; remove "there is no `og:image` until
   brand assets ship". A D3 row for `marketing` — brand (via `_tools/add-d3-row.py`), stating the
   three flows and the "not covered" list from the spec.

## Risks

- **G3 makes a marketing-only meta proof PR red.** By design: the proof is the
  `inf-brand-release-deploy` meta PR, which moves tokens, dashboard and marketing together. If
  `inf-brand-dashboard` is late, this branch waits; it does not land alone.
- **`?raw` through the package `exports` map** (`./brand/*`) might not resolve under Vite or
  `astro check`. Fallback: read the file at build time with `readFileSync` from
  `new URL(import.meta.resolve("@kaleem/tokens/brand/src/mark.svg"))` inside the component
  frontmatter. Do not copy the SVGs into `src/`: that is a second source that drifts.
- **Tailwind `*:` child variant not emitted** (or the SVG sizing to 300x150). Verify in the built
  CSS and in the e2e box; if needed, size the span and give the svg `h-full w-auto` through an
  `[&>svg]:` arbitrary variant. Never `style=""` (CI refuses it).
- **Duplicate ids.** The lockups carry `id="ar"` and `id="la"`; one lockup per page is fine, and
  the header uses `mark.svg`, which has no ids. A future page with two lockups would duplicate
  them; note it in `marketing.md`.
- **The inner `<title>kaleem</title>`** shows as a hover tooltip in Arabic too. The accessible name
  comes from the span (children of `role="img"` are presentational); axe in the sweep confirms. Not
  stripped: the asset stays byte-identical to the package.
- **Lockfile conflict** with another marketing dependency change: take main's lockfile and re-add,
  never hand-merge.

## Verification

Each step's unit test seen red, then green; the mutation checks in steps 1, 3, 4 and 6 each seen
red, then green with the fix restored. The whole: `marketing-gate.sh` full run rc 0, gitleaks
CLEAN, and on staging after `inf-brand-release-deploy` a browser check of `/` and `/ar/` (mark
colour, favicon in the tab, `og.png` and both email headers answering 200) as the D9 click-through.
