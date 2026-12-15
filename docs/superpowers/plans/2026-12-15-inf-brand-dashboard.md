---
spec: docs/superpowers/specs/2026-12-15-inf-brand-dashboard-design.md
status: draft
---

Worktree: `/home/abdulkhalek/Projects/kaleem-worktrees/dashboard-inf-brand-dashboard` on
`feat/inf-brand-dashboard`, made from dashboard `origin/main` as runbook section 1 says. Every test
runs through `_tools/dashboard-gate.sh`, never vitest or pnpm directly. Commit with explicit paths
only.

## Steps

1. [ ] **Re-pin (dependency change, allocated by the conductor).**
   `npx -y pnpm@10.28.0 add "@kaleem/tokens@github:kaleem-lms/tokens#v0.3.0"`, then
   `pnpm install --frozen-lockfile` must pass.
   - Check that the lock resolves to `3df18bf`.
   - Check that `node_modules/@kaleem/tokens/brand/{src,dist}` exist.
   - Run the focused gate on `src/test/web-manifest.test.ts`. It must stay green: the palette is
     unchanged.
   - Commit `package.json` and `pnpm-lock.yaml`:
     `chore(deps): pin @kaleem/tokens v0.3.0 for the brand mark`.

2. [ ] **Failing tests first: `Wordmark`.** Write `src/ui/wordmark.test.tsx`, wrapped in
   `ThemeProvider` with `@/lib/i18n` loaded, as `auth-layout.test.tsx` does.
   - `getByRole("img", { name: "kaleem" })`.
   - After `i18n.changeLanguage("ar")`, the name is `كَلِيم`.
   - `svg.getAttribute("viewBox")` and every `path[d]` equal what a regex reads from
     `readFileSync("node_modules/@kaleem/tokens/brand/src/mark.svg")`.
   - `fill="currentColor"`, the class contains `text-primary-text`, a passed `className` is kept, and
     there is no `title` element.
   - `axe` has no violations.
   - Add `brand.name` to `src/locales/en/common.json` (`kaleem`) and `ar/common.json` (`كَلِيم`).
   - Run focused: **red** (module not found).

3. [ ] **`src/ui/wordmark.tsx`.**
   - `import markSvg from "@kaleem/tokens/brand/src/mark.svg?raw"`.
   - At module level, parse `viewBox` and all `d="…"` values, and throw if either is missing. That
     throw is a build-time content error, and step 2's test runs the real file.
   - Render `<svg role="img" aria-label={t("brand.name")} viewBox fill="currentColor"
     className={cn("text-primary-text", className)}>` with one `<path>` per `d`.
   - Export it from `src/ui/index.ts`.
   - Run focused: green.
   - Mutation checks: a hard-coded `aria-label="kaleem"` makes the ar case red; a changed `d` makes
     the path case red. Revert both.

4. [ ] **Use it in both places.**
   - Update `AppTopbar.test.tsx:56` and `auth-layout.test.tsx:23` to
     `getByRole("img", { name: "kaleem" })`. Run focused: red.
   - Replace `AppTopbar.tsx:45-47` with `<Wordmark className="hidden h-8 w-auto shrink-0 sm:block"
     />`. Keep the reflow comment above it, saying "mark" for "wordmark".
   - Replace `auth-layout.tsx:9-11` with `<Wordmark className="h-10 w-auto" />`.
   - Run focused: green.
   - Grep `src` for any leftover `kaleem<span`. There must be none.

5. [ ] **Drop the dead G2 exemptions.**
   - Delete `TEXT_ON_SURFACE_ALLOW`, its comment block (`scripts/check-colors.mjs:88-101`) and the
     `exempt` lookup (`:169-171`).
   - `node scripts/check-colors.mjs` must be clean.
   - Mutation check: add `<span className="text-accent">.</span>` back into `auth-layout.tsx`. The
     gate exits 1 and names the file. Revert.
   - Commit steps 2-5: `feat(ui): one Wordmark draws the كَلِيم mark from @kaleem/tokens`.

6. [ ] **Icons and head: tests first.** In `src/test/web-manifest.test.ts`:
   - Replace `expect(existsSync(… "favicon.svg")).toBe(false)` with an assertion that `icons.svg` is
     absent.
   - The head test expects two `rel="icon"` links: one `image/png` 32x32 and one `image/svg+xml`
     with href `/favicon.svg`, and every linked file exists.
   - A new `it.each` over the five icon names asserts each `public/` file is byte-equal to
     `node_modules/@kaleem/tokens/brand/dist/<name>`.
   - Run focused: **red**. The SVG is missing and the PNGs are the interim art.

7. [ ] **Icons and head: the change.**
   - Copy `favicon.svg`, `favicon-32.png`, `icon-192.png`, `icon-512.png` and
     `apple-touch-icon.png` from `node_modules/@kaleem/tokens/brand/dist/` into `public/`.
   - `git rm public/icons.svg scripts/render-interim-icons.mjs`.
   - Add `<link rel="icon" type="image/svg+xml" href="/favicon.svg" />` after the PNG icon link in
     `index.html`.
   - Run focused: green.
   - Mutation check: restore one interim PNG from `origin/main`. The byte-equality case goes red.
     Revert.
   - Commit: `feat: the brand favicon and app icons from @kaleem/tokens, replacing the interim k`.

8. [ ] **e2e: write `e2e/wordmark.spec.ts`, and add one flow to `e2e/manifest.spec.ts`.**
   - Signed out, `/login` at 320x800: `getByRole("img", { name: "kaleem" })` is visible.
     - With `kaleem-locale=ar` set by `addInitScript`, it is named `كَلِيم`.
     - With `kaleem-theme=light`, then `dark`, the svg's computed `fill` equals
       `resolveTheme(light|dark)["primary-text"]` from `@kaleem/tokens/build.mjs`, converted to
       `rgb()`.
   - Signed in through `login(page, <an existing seeded account>)`, on `/`:
     - At 639px the mark is hidden: `toBeHidden()` on the topbar's `img` named kaleem.
     - At 640px it is visible, in en and in ar.
     - At 640px, `widestOverflow(page)` from `e2e/support/measure.ts` reports no overflow, after
       `settle`.
   - `manifest.spec.ts`: the SVG `rel="icon"` href answers 200 with `content-type` containing
     `image/svg+xml`, and a body that starts with `<svg`.
   - Mutation checks to run if the local e2e slot is free (otherwise owed to CI and said so in the
     hand-back):
     - `sm:block` changed to `md:block` turns the 640px flow red.
     - `text-primary-text` removed turns the fill flow red.
     - `public/favicon.svg` deleted turns the manifest flow red (the SPA shell comes back as
       `text/html`).
   - Commit: `test(e2e): the mark's name, visibility, colour and favicon`.

9. [ ] **Full gate and hand-back.**
   - `_tools/dashboard-gate.sh <wt>` runs tsc, lint, `test:coverage`, build,
     `check-colors --built` and the bundle budget. The mark is about 2.6 KB in a chunk with about
     67 KB of initial-JS headroom.
   - Merge `origin/main` (a merge, never a rebase), then the five ready-for-hand-back checks.
   - Run `gitleaks-range.sh`.
   - Hand-back: `needs: dependency change`, plus the landing note in the spec (prove and land in
     the `inf-brand-release-deploy` slot with tokens `3df18bf` and the marketing pin, because of G3).

## Files

- New: `src/ui/wordmark.tsx`, `src/ui/wordmark.test.tsx`, `e2e/wordmark.spec.ts`,
  `public/favicon.svg`.
- Changed:
  - `src/ui/index.ts`, `src/ui/auth-layout.tsx` and its test
  - `src/features/shell/AppTopbar.tsx` and its test
  - `src/locales/{en,ar}/common.json`
  - `src/test/web-manifest.test.ts`
  - `scripts/check-colors.mjs`
  - `index.html`
  - `public/{favicon-32,icon-192,icon-512,apple-touch-icon}.png`
  - `e2e/manifest.spec.ts`
  - `package.json`, `pnpm-lock.yaml`
- Deleted: `public/icons.svg`, `scripts/render-interim-icons.mjs`.
- No migrations, no backend, no route-tree change.

## Risks

- **`?raw` through the package's `./brand/*` export map.** Vite and Vitest should resolve it. If
  either does not, add a `resolve.alias` for the brand directory in `vite.config.ts`. Do not copy
  the path data into `src/`, because that is the drift this unit removes.
- **`h-8 w-auto` on an inline svg.** Chromium sizes the width from the `viewBox` ratio. The 640px
  e2e flow measures the result, so a zero-width or overflowing mark fails it.
- **Locale-key gates.** `parity.test.ts` (Arabic script), `key-usage.test.ts` and
  `terminology.test.ts` must accept `brand.name`. If terminology bans the Latin name in ar, the
  value is already Arabic.
- **G3 in meta CI** would fail a proof PR that moves the dashboard alone. Land in the
  `inf-brand-release-deploy` slot, as the spec's landing note says.
- **Service worker.** `public/` files are precached, so the new icons change the build id, and
  installed clients see the "update ready" prompt once. That is expected behaviour, not a defect.

## Verification

- Each step's focused test runs red before the code and green after it. Every regression test has a
  recorded mutation check (steps 3, 5, 7 and 8).
- The full dashboard gate passes with rc 0. Floors are not touched.
- CI's e2e job runs on the release-deploy proof PR. After the staging deploy: a D9 click-through on
  `/login` and `/` in both themes and both directions; the favicon in a real tab; the manifest icon
  in DevTools.
- Owed: `hg-phone-pass`, deferred.
- The D3 table row for this area is added to `CLAUDE.md` in the meta PR that lands it.
