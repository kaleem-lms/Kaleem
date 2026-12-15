---
name: rch-mkt-blog-scaffold
phase: v1 (Phase E, stream mkt)
modules: [marketing]
status: draft
created: 2026-12-15
closed: null
---

## Goal

Give the marketing site a blog that the owner can publish to by adding one MDX file: a post per
locale at `/blog/<slug>/` and `/ar/blog/<slug>/`, an index and an RSS feed per locale, and drafts
that never reach a built page, feed or sitemap. The scaffold ships **no published post**, so until
the first one lands each locale's blog index is `noindex` and left out of the sitemap ("noindex
until a post is published"). Every page keeps the head `rch-mkt-seo-infra` built (canonical,
`hreflang`, Open Graph) and the checks `rch-mkt-test-harness` runs.

Decisions cited: `dec-indexing` (only the production build is indexed; this unit adds a second,
per-page reason for `noindex`, never removes the build's). `dec-marketing-site-start`. No ADR
(`needs_adr: none`). Human gates: `hg-arabic-review` for the new Arabic strings, deferred to the
final pass by the owner's standing decision and recorded here as owed.

## State at `origin/main` (marketing `e66830a`, meta `e29ef58`)

- Astro `7.4.14` (lockfile), static output, two pages (`/`, `/ar/`), each a thin wrapper of
  `HomePage.astro`. No content collection, no MDX, no `src/content*`.
- `Layout.astro` takes `title`, `description` (non-empty, thrown at render), `locale`, `path`
  and optional `structuredData`. It always emits `hreflang` for `en`, `ar` and `x-default`, links
  the language switch to `localePath(other, path)`, and adds `<meta name="robots"
  content="noindex">` only when the build says `PUBLIC_INDEXING=noindex`.
- `src/lib/seo.ts`: `alternates(site, path)` always lists both locales; `pagePaths()` drops
  dynamic `[...]` routes ("a unit that adds real dynamic pages adds them back"); `sitemapXml()`
  gives every URL both locales as alternates; `xmlEscape` is module-private.
- `src/pages/sitemap.xml.ts` lists every `.astro` page file via `import.meta.glob`.
- `e2e/routes.ts` drives the shared checks. `e2e/seo.spec.ts` asserts the sitemap equals the
  route list, the robots meta exists iff the build is `noindex`, and finds a route's other-locale
  twin with `ROUTES.find((r) => r.lang !== route.lang)`, which is only right while there is one
  page per locale.
- CI's `check-security-headers.sh` fails a built page with an inline `<script>` (JSON-LD
  excepted), `<style>`, `style=""` attribute or `on*=` handler.
- Coverage floor is 100/100/100 over `src/**/*.{ts,astro}` (`vitest.config.ts`).
- `@astrojs/mdx@8.1.6` (published 2026-11-13) declares `astro: ^7.2.10`; `8.2.0` needs
  `^7.5.0`, so it is out without an Astro bump.

## User flow

**Author (the owner, in git).**
1. Adds `src/content/blog/<locale>/<slug>.mdx` with frontmatter `title`, `description`,
   `pubDate` (a date) and optionally `draft: true`. A translation uses the **same slug** in the
   other locale's folder; that is what pairs them.
2. A malformed post fails the build, naming the file: a missing or blank `title`/`description`,
   a bad date, a folder other than `en/` or `ar/`, a nested folder, or a slug outside `[a-z0-9-]`.
3. With `draft: true` the file builds nothing: no page, no index entry, no feed item, no sitemap
   URL. To preview, the author flips the flag locally; there is no draft preview mode.

**Visitor.**
1. `/blog/` (or `/ar/blog/`) lists that locale's published posts newest first: title linked to
   the post, the date (formatted in the page's locale, UTC), the description. With none, it shows
   one empty-state line. Either way it links the locale's RSS feed.
2. A post page shows the title as the one `h1`, the date and the MDX body. The language switch
   goes to the same post in the other locale when a published translation exists, else to the
   other locale's blog index.
3. `/blog/rss.xml` and `/ar/blog/rss.xml` are RSS 2.0, one `<item>` per published post in that
   locale; empty channel when there are none.
4. A draft's URL is a 404.

No nav link to the blog ships here: an unlinked, empty, `noindex` page is the scaffold. The
first post adds the header link (with its own strings), in the unit that publishes it.

## Data model delta

None in the backend. One Astro content collection, `blog`, in `src/content.config.ts`: the `glob`
loader over `src/content/blog/**/*.mdx` with its own `generateId` (the raw file path without
`.mdx`), so an entry `id` is `<locale>/<slug>` exactly as the file is named. Astro's default id
slugifies every path segment and lets a frontmatter `slug` replace it, which would hide a bad file
name from the check in step 2 of the user flow. Schema (from
`astro/zod`): `title` and `description` non-empty strings, `pubDate` coerced to a date, `draft`
boolean defaulting to `false`. Locale and slug are parsed from the `id`, never repeated in
frontmatter.

Personal data (ADR-0023): none. No cookie, no form, no third-party resource, no API call.

## API delta

None (static site; no `/api/v1/` route). New static outputs: `/blog/`, `/ar/blog/`,
`/blog/<slug>/`, `/ar/blog/<slug>/`, `/blog/rss.xml`, `/ar/blog/rss.xml`. The feeds are served
as `application/xml; charset=utf-8` by the endpoint; nginx serves `.xml` as `text/xml` by its
default `mime.types`; never `application/rss+xml`, which Chromium downloads instead of showing,
breaking the link crawl.

## Frontend

Marketing only (no dashboard slice).

- **`src/lib/blog.ts`** (pure): `parsePostId(id)` → `{ locale, slug }` or throws;
  `publishedPosts(entries, locale)` (drafts out, newest first); `postPath(slug)` → `/blog/<slug>/`
  (locale-free); `translationsOf(slug, entries)` → locales with a published post of that slug;
  `blogIsIndexable(entries, locale)` → at least one published post; `rssXml(...)`.
- **`src/lib/seo.ts`**: `alternates(site, path, locales = LOCALES)` lists only the given locales,
  and `x-default` only when English is among them; `sitemapXml(site, urlPaths, localesOf?)` takes
  the same per-URL restriction; `xmlEscape` exported for the feed.
- **`Layout.astro`**, three optional props, each defaulting to today's behaviour:
  `noindex` (adds the robots meta even in an `index` build), `translations` (restricts the
  `hreflang` alternates and `og:locale:alternate`), `switchPath` (the language switch's target
  path when the other locale lacks this page); plus a named `head` slot, used for the RSS
  autodiscovery `<link rel="alternate" type="application/rss+xml">`.
- **Components** `BlogIndex.astro` (`locale`, `posts`, `indexable`) and `BlogPost.astro`
  (`locale`, the entry, its rendered `Content`, `translations`); **pages** as thin wrappers that
  call `getCollection("blog")`: `pages/blog/index.astro`, `pages/blog/[slug].astro`
  (`getStaticPaths` over published posts only), `pages/blog/rss.xml.ts`, and the same three under
  `pages/ar/blog/`.
- **Sitemap**: drops a locale's `/blog/` while that locale has no published post; adds each
  published post's URL with its real translations as alternates.
- **Strings**: a `blog` block in `en.ts`/`ar.ts` (index title, description, heading, empty state,
  RSS link text, feed title/description). Arabic is a draft until `hg-arabic-review`.
- **Config**: `@astrojs/mdx` in `integrations`; `markdown.syntaxHighlight: false`, because the
  default highlighter writes `style=""` attributes that the CSP check refuses. Code blocks render
  as plain `<pre><code>`.
- **Repo template**: one draft per locale, `src/content/blog/{en,ar}/example-draft.mdx`. It is the
  author's template and the e2e fixture for "drafts are hidden". It is never built.
- States: empty (no posts) and populated. There is no loading or error state on a static page; a
  bad post is a build error.
- WCAG 2.2 AA and RTL: logical properties only; posts list as a `<ul>` of `<article>`s with an
  `h2` link each; dates in `<time datetime>`.

## Module boundaries

Marketing only. No backend, dashboard or infra change; nginx is untouched (the new paths fall in
the existing `location /` and `location ~ /$` blocks, which carry the security headers).
`astro.config.mjs` is a shared file; the change is additive (an integration and one `markdown`
key).

## Out of scope

- Any real post, the header/footer link to the blog, tags, categories, authors, pagination,
  search, comments, images in posts, `og:image`, per-post JSON-LD, and `og:type=article`
  (`seo.spec.ts` asserts `website` on every route; the first post's unit may change both).
- A draft preview mode and scheduled (future-dated) publishing.
- Syntax highlighting (needs a CSP-clean highlighter; `ISSUES.md` if wanted).

## Test plan

Unit (vitest, `tests/`):
- `blog.test.ts`: `parsePostId` accepts `en/a-b-1`, refuses `fr/x`, `x`, `en/a/b`, `en/A_B`;
  `publishedPosts` drops drafts and the other locale and sorts newest first (ties by slug);
  `translationsOf` and `blogIsIndexable` with zero, one-locale and paired posts; `rssXml` is RSS
  2.0 with channel `link`, `language`, `atom:link rel="self"`, one item per post (`title`, `link`,
  `guid isPermaLink="true"`, RFC 822 `pubDate`, `description`), and escapes `&<>"` in every field.
- `seo.test.ts`: `alternates` with `["ar"]` has no `en` and no `x-default`; default unchanged;
  `sitemapXml` honours `localesOf`.
- `layout.test.ts`: each new prop's both branches (robots meta from `noindex` under an `index`
  env, restricted alternates, switch to `switchPath`, the `head` slot rendered).
- `blog-pages.test.ts` with `vi.mock("astro:content")`: both indexes empty (empty line, robots
  meta, RSS link and autodiscovery link) and populated (draft absent, order, no robots meta from
  the page); both `getStaticPaths` return published posts only; a post page's `h1`, `<time>`,
  switch target with and without a translation; both feed endpoints.
- `endpoints.test.ts`: sitemap without published posts has no `/blog/`; with a published `en`
  post it lists `/blog/` and the post with only the `en` alternate and no `ar`.
- `mdx.test.ts`: a fixture MDX file (`tests/fixtures/`, never in `src/content`) with a code block
  compiles through the real integration and renders with no `style=` attribute.
- `content-config.test.ts`: the schema refuses a blank title and a bad date, and defaults
  `draft` to `false`.

e2e (Playwright, built site, `e2e/blog.spec.ts`, new; budget under 10 s plus the shared sweeps on
two more routes):
1. **Drafts are hidden.** Control first: read `src/content/blog/{en,ar}/example-draft.mdx` from
   disk and assert it exists with `draft: true` (so a 404 cannot come from a missing or misnamed
   file). Then `/blog/example-draft/` and `/ar/blog/example-draft/` answer 404; neither index nor
   feed contains `example-draft`; the sitemap has no `/blog/` URL.
2. **The empty blog is not indexable.** `/blog/` and `/ar/blog/` carry the robots meta whatever
   `PUBLIC_INDEXING` says, and each feed is XML with an empty channel.
- `e2e/routes.ts` gains `/blog/` and `/ar/blog/` (lang/dir, axe with contrast, reflow at
  320/360/430, link crawl, head) with a new `indexable: false` field; `seo.spec.ts` compares the
  sitemap to indexable routes only, expects the robots meta on a non-indexable route in every
  build, and pairs a route with its twin by locale-free path.
- Mutation checks (each must go red): the draft filter removed (flow 1); the page-level `noindex`
  removed (flow 2); the sitemap's empty-blog rule removed (sitemap test).

**Not covered:** a published post in a built site (the scaffold ships none; unit tests render
one through the container, and the first post's unit adds its route to `e2e/routes.ts`, flipping
`indexable`); how feed readers display the feed; Arabic wording (`hg-arabic-review`, owed); Safari
and iOS (no Apple device in this project).

## Open questions

None blocking. Publishing the first post means: add the file, add the blog link to the header,
and flip the two blog routes to indexable in `e2e/routes.ts` (the e2e goes red until then, by
design).
