---
spec: docs/superpowers/specs/2026-12-15-rch-mkt-blog-scaffold-design.md
status: draft
---

Branch `feat/rch-mkt-blog-scaffold` in marketing (worktree per runbook section 1) and meta (docs
only). No migration. **One dependency change**: `@astrojs/mdx` pinned exactly to `8.1.6` (the
newest that accepts Astro `7.4.14`; `8.2.0` needs `^7.5.0`). Serialization rule: one
dependency-changing unit per repo at a time, so the conductor must clear marketing's lockfile slot
first. Write the lockfile with `npx -y pnpm@10.28.0 add -E @astrojs/mdx@8.1.6`, then `pnpm install
--frozen-lockfile` must pass. Never hand-merge the lockfile; on a conflict take main's and re-add.

Marketing has no `_tools` gate script. Its gate is ci.yml's `marketing-build` steps, run in the
worktree with `PUBLIC_SITE_URL=https://kaleem.test PUBLIC_APP_URL=https://app.kaleem.test
PUBLIC_INDEXING=noindex`: `pnpm check`, `pnpm test:coverage`, `pnpm build`, then the meta repo's
`.github/scripts/check-security-headers.sh nginx.conf dist security-headers.expected` and
`check-nginx-access-log.sh nginx.conf dist`, then `pnpm e2e`. **Memory rule:** the owner's
standing rule is tests only through `_tools/*-gate.sh`, and no marketing gate script exists
(runbook section 2 lists marketing's commands as unscripted). The conductor either provides one
before build starts or confirms the ci.yml commands above may be run directly, one run at a time
and never beside another unit's gate. The plan does not assume either. Never edit the floor in
`vitest.config.ts` (dec-floor-ownership); it is 100/100/100 and every new branch must be covered.

## Steps

1. [ ] **Spike, no commit: can vitest reach `astro:content` and MDX?** After adding the
   dependency and the `mdx()` integration, write a scratch test that (a) does
   `vi.mock("astro:content", () => ({ getCollection: async () => [], render: async () => ({
   Content: () => "" }) }))` and renders a page importing it through `AstroContainer`, and (b)
   imports a `.mdx` file and renders it. Record the result in the hand-back.
   - If (a) fails because the id does not resolve, add a vitest `alias` for `astro:content` to a
     test stub in `vitest.config.ts` (not the thresholds) and say so.
   - If (b) fails, drop `mdx.test.ts` and say so: `check-security-headers.sh` still guards the
     built output, but it sees no MDX until the first post is published.

2. [ ] **Dependency and config.** Test first in `tests/config.test.ts`: the config has exactly one
   integration named `@astrojs/mdx` and `markdown.syntaxHighlight === false`;
   `assetsInlineLimit` still `0`. Then `package.json`/`pnpm-lock.yaml` (step above) and
   `astro.config.mjs`: `integrations: [mdx()]`, `markdown: { syntaxHighlight: false }` with a
   comment naming the CSP check.

3. [ ] **Content collection.** `tests/content-config.test.ts` first: import `src/content.config.ts`
   with `astro:content`'s `defineCollection` mocked to identity; the collection uses the `glob`
   loader with base `./src/content/blog` and pattern `**/*.mdx`; the schema refuses `title: " "`,
   `description: ""`, `pubDate: "not a date"`; defaults `draft` to `false`; coerces
   `"2026-12-01"` to a `Date`. Then `src/content.config.ts` (`defineCollection` from
   `astro:content`, `glob` from `astro/loaders`, `z` from `astro/zod`) and the two drafts
   `src/content/blog/en/example-draft.mdx` and `src/content/blog/ar/example-draft.mdx`
   (`draft: true`; a comment block on how to write a post).

4. [ ] **`src/lib/blog.ts`.** `tests/blog.test.ts` first, every case in the spec's test plan
   (`parsePostId`, `publishedPosts`, `postPath`, `translationsOf`, `blogIsIndexable`, `rssXml`).
   Entries in tests are plain `{ id, data }` objects of the collection's shape. `rssXml` takes
   `{ site, locale, title, description, posts }`, builds every URL with `canonicalUrl` and
   escapes with `xmlEscape` (export it from `seo.ts` in this step; its existing behaviour is
   pinned by `seo.test.ts` already).

5. [ ] **`seo.ts` per-URL locales.** Extend `tests/seo.test.ts` first: `alternates(site,
   "/blog/x/", ["ar"])` is exactly `[{ ar }]`; `["en"]` gives `en` and `x-default`; the default
   is unchanged (existing tests stay green untouched); `sitemapXml(site, paths, localesOf)` gives
   a path only the alternates `localesOf` returns. Then the change: a third parameter with a
   default, no caller edited.

6. [ ] **Layout props.** Extend `tests/layout.test.ts` first: under
   `vi.stubEnv("PUBLIC_INDEXING", "index")` a `noindex` page has exactly one robots meta; under
   `noindex` env plus `noindex` prop there is still exactly ONE; `translations: ["en"]` drops the
   `ar` alternate and `og:locale:alternate`; `switchPath: "/blog/"` sends the switch to
   `/ar/blog/`; a `<link slot="head">` child lands inside `<head>`. Then `Layout.astro`:
   `{(noindex || buildNoindex) && <meta name="robots" content="noindex" />}`, `alternates(site,
   path, translations)`, `og:locale:alternate` only when `translations` includes the other
   locale, `localePath(other, switchPath ?? path)`, `<slot name="head" />` at the end of `<head>`.

7. [ ] **Strings.** Add the `blog` block to `en.ts` and `ar.ts` (the `satisfies` keeps them in
   step; `tests/i18n.test.ts` already walks every key). Arabic header comment stays "DRAFT,
   pending hg-arabic-review".

8. [ ] **Components and pages.** `tests/blog-pages.test.ts` first, `astro:content` mocked with a
   fixture of one published `en` post, one published `ar` translation of it, one `en`-only post
   and one draft per locale, swapped per test (`vi.mocked(getCollection).mockResolvedValue`):
   - index (both locales), empty: the empty line, robots meta under an `index` env, the RSS link
     and the autodiscovery `<link>`, exactly one `h1`;
   - index, populated: no draft, newest first, `<time datetime="YYYY-MM-DD">`, no robots meta
     under an `index` env;
   - `getStaticPaths` of both `[slug]` pages: published slugs of that locale only;
   - post page: `h1` is the title; switch goes to `/ar/blog/<slug>/` when translated and to
     `/ar/blog/` when not; `hreflang` restricted accordingly;
   - both `rss.xml.ts`: `application/xml; charset=utf-8`, no draft item.
   Then `src/components/BlogIndex.astro`, `src/components/BlogPost.astro` and the six page files
   (`src/pages/{,ar/}blog/{index.astro,[slug].astro,rss.xml.ts}`). Logical properties only.

9. [ ] **Sitemap.** Extend `tests/endpoints.test.ts` first (mock `astro:content`): no published
   post, no `/blog/` URL; one published `en` post, `/blog/` and `/blog/<slug>/` listed, the post
   with an `en` alternate only, and `/ar/blog/` still absent. Then `src/pages/sitemap.xml.ts`:
   filter each locale's `/blog/` by `blogIsIndexable`, append published post URLs, pass a
   `localesOf` built from `translationsOf`. Mutation check: drop the filter, see the first case
   red.

10. [ ] **MDX output is CSP-clean.** `tests/mdx.test.ts` with `tests/fixtures/code-block.mdx` (a
    heading, a paragraph, a fenced code block): rendered through the container it has a `<pre>`
    and no `style=` attribute. Mutation check: set `syntaxHighlight` back to the default and see
    it red. (Skip per step 1 if MDX does not compile under vitest.)

11. [ ] **e2e.** `e2e/routes.ts`: add `indexable?: false` to `Route` and the two blog routes with
    `indexable: false`. `e2e/seo.spec.ts`: pair a route with its twin by locale-free path (strip a
    leading `/ar`), sitemap compared to `ROUTES.filter((r) => r.indexable !== false)`, robots meta
    expected on a non-indexable route in every build. New `e2e/blog.spec.ts` with the spec's two
    flows, the draft-file control first (read with `node:fs` relative to the spec file). Run
    `pnpm build && pnpm e2e` once with `PUBLIC_INDEXING=noindex` and once with `index` (the second
    proves flow 2 is not the build's tag). Mutation checks: draft filter removed in
    `publishedPosts` (flow 1 red), `noindex` prop dropped in `BlogIndex` (flow 2 red under
    `index`). Record each red line in the hand-back.

12. [ ] **Docs.** marketing `CLAUDE.md`: a "Blog" section (file layout, frontmatter, same slug
    pairs translations, drafts never build, the three edits that come with the first post).
    Meta: `docs/architecture/marketing.md` gets a "Blog" section; the CLAUDE.md D3 table gets a
    `marketing` — blog row stating exactly the spec's covered and not-covered lists (added by the
    conductor at landing if the table is conductor-owned).

13. [ ] **Hand-back.** Full marketing gate above (both `PUBLIC_INDEXING` values for e2e), merge
    `origin/main` (never rebase), re-run the gate, `gitleaks-range.sh`, the floor-grep, the
    runbook section 3 block. `needs: dependency change (@astrojs/mdx 8.1.6)`.

## Risks

- **Astro 7 content API differs from what this plan names** (`astro/loaders`, `astro/zod`,
  `render()`): checked in the installed `astro@7.4.14` (`dist/content/loaders/glob`, the
  `./zod` export, `src/content.config.ts` lookup); exact call shapes are confirmed in step 1.
- **`getStaticPaths` returning `[]`** may warn at build; it must not fail. If it fails, escalate
  rather than ship a placeholder post.
- **`astro:content` not mockable in vitest**: step 1's alias fallback. If neither works, the page
  files cannot reach 100% and the floor would fail: escalate, never lower it.
- **e2e depends on content**: publishing a post without flipping `indexable` turns
  `seo.spec.ts` red. Intended; documented in marketing `CLAUDE.md`.
- **Lockfile conflict** with another marketing dependency unit: take main's, re-add with pnpm
  10.28.0.
- **Lighthouse**: the weekly run audits only the home pages (ADR-0076); no floor is touched.

## Verification

Each step: its test red before the code, green after. Whole unit: the
marketing gate green with coverage at 100/100/100, `check-security-headers.sh` clean over `dist`,
`pnpm e2e` green in both indexing modes, the four mutation checks red-then-green, and CI on the
meta proof PR (`blog.spec.ts` named in the e2e log). D9 staging check (conductor, after deploy):
`/blog/` and `/ar/blog/` render in both themes and at 320px with the robots meta, the feeds are
XML, `/blog/example-draft/` is a 404.

## As built (2026-12-15)

- Step 1 spike: both reachable with no vitest alias. `vi.mock("astro:content")` works when the
  mocked `render` returns an `.astro` component as `Content` (a plain function is refused as
  "no matching renderer"); an MDX file renders through `AstroContainer` after
  `container.addServerRenderer({ name: "@astrojs/mdx", renderer })` with `@astrojs/mdx/server.js`.
  `mdx.test.ts` therefore ships. The default highlighter does write `style=` under vitest, so the
  mutation check on `syntaxHighlight` is real.
- Marketing had no `_tools` gate; the unit added `_tools/marketing-gate.sh` (ci.yml's
  marketing-build steps under the shared heavy slot and the 6 GiB memory wait). It runs **Node
  22.23.5**: Astro 7 and `@astrojs/mdx` need `>=22.23.4`, which the dashboard gate's 22.19.0 is
  not. It sets `ASTRO_PREVIEW_BACKGROUND=0` for the e2e step, because Astro 7's `preview` detects an
  agent shell and backgrounds itself, which Playwright reports as "Process from config.webServer
  exited early". CI has no agent shell and is unaffected.
- `pnpm@10.28.0 add -E @astrojs/mdx@8.1.6` also dropped the `libc:` lines pnpm 12 had written into
  the lockfile (42 lines); a pnpm 10.28.0 frozen install passes with and without them.
- `getStaticPaths` returning `[]` neither warns nor fails the build.
- The sitemap also restricts a blog index's alternates to the indexable languages (not in the
  spec): `/blog/` must not name a `noindex` `/ar/blog/` as an alternate.  The page head does the same: the index pages pass the indexable languages to `BlogIndex`, which
  forwards them to `Layout` as `translations` only when the index is itself indexable.
- Astro's default glob id slugifies file names, so `parsePostId` never saw a bad name; the collection
  now sets `generateId` to the raw path (found in review).
