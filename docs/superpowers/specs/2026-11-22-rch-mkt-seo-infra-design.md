---
name: rch-mkt-seo-infra
phase: v1
modules: [marketing (seo), dashboard (head, public), meta CI (lighthouse, security-headers check)]
status: approved
created: 2026-11-22
approved: 2026-11-22
closed: null
---

## Goal

Give every marketing page the head a search engine and a link preview need (canonical URL,
`hreflang` alternates, Open Graph, and JSON-LD on the home page), give the site a `robots.txt`
and a sitemap, keep staging and the app out of search indexes, and make the weekly Lighthouse
run assert per URL instead of one global floor held down by the app. Every later `rch-mkt-*`
page unit gets all of this by passing `locale` and `path` to `Layout`, which it already does.

Decisions cited: `dec-indexing` (**open, `during-build`**; this spec adopts its recommended
option, "noindex app and staging", and the owner's approval of this spec records it). No new
visible copy: the head reuses each page's existing `title` and `description` strings, so
`hg-arabic-review` gets nothing new.

## State at `origin/main` (marketing `0376fd9`, dashboard `c7bce31`, meta `1c4d492`)

- `marketing/src/layouts/Layout.astro` emits `lang`, `dir`, `<title>` and a required
  `<meta name="description">`. No canonical, `hreflang`, Open Graph, robots meta or JSON-LD.
- Two pages: `/` and `/ar/`, each a thin wrapper of `HomePage.astro`. Every page exists in both
  locales by rule (marketing `CLAUDE.md`).
- `astro.config.mjs` requires `PUBLIC_SITE_URL` and `PUBLIC_APP_URL` (no default) and sets
  `vite.build.assetsInlineLimit: 0`. `src/lib/urls.ts` has `appUrl()`; there is no site-URL
  helper.
- **Measured on staging today:** `staging.kaleem.academy/robots.txt` and `/sitemap.xml` are
  `404`. `app-staging.kaleem.academy/robots.txt` is `200 text/html`: the SPA fallback answers
  with the app shell, which Lighthouse's `robots-txt` audit reads as an invalid file. That is
  what holds the global SEO floor at 0.82 (`ISSUES.md`, "Lighthouse findings"). Neither host
  sends `noindex` in a header or a meta tag.
- `.lighthouserc.json` asserts one set of floors across both URLs (SEO 0.82); `ISSUES.md`
  already names `assertMatrix` as the fix. Marketing measured 1.00 SEO on 2026-09-13.
- `.github/scripts/check-security-headers.sh` fails on any `<script>` without `src`, which
  includes a JSON-LD block.
- The marketing CSP being landed by `rch-security-headers` is `default-src 'self'; ...` with no
  `script-src` of its own, so scripts fall back to `'self'`.
- `infra/docker-compose.production.yml` serves staging and production from one file; nothing in
  it is touched (see "Indexing" for why).

## User flow

Search engines and link previews are the users here.

1. A crawler fetches `/robots.txt` on the marketing host: `User-agent: *`, `Allow: /` and
   `Sitemap: <PUBLIC_SITE_URL>/sitemap.xml`. The sitemap lists every page in both locales, each
   with its `hreflang` alternates.
2. Each page declares `<link rel="canonical">` (its own absolute URL) and three alternates:
   `en`, `ar` and `x-default` (the English URL).
3. Shared on a chat app or social network, a page previews with its own title and description
   (`og:title`, `og:description`, `og:url` = canonical, `og:type=website`, `og:site_name=kaleem`,
   `og:locale` `en_US` / `ar_AR` plus the other as `og:locale:alternate`, and
   `twitter:card=summary`). No image yet: brand assets have not shipped (ADR-0043).
4. The home page in both locales carries one JSON-LD block: an `@graph` of `Organization`
   (`name`, `url`) and `WebSite` (`name`, `url`, `inLanguage: ["en","ar"]`). No logo and no
   claims of any kind.
5. On staging, every marketing page also says `<meta name="robots" content="noindex">`, so a
   crawler that finds staging drops it. Crawling stays allowed: a crawler blocked by `robots.txt`
   never sees the `noindex` and can still list the bare URL.
6. The app (`app-*` hosts) is never indexed, in any environment: its `index.html` carries the
   same robots meta, and it serves a real `robots.txt` (`User-agent: *`, `Allow: /`, no sitemap)
   instead of the SPA shell.

## Indexing (`dec-indexing`)

- **Marketing:** a new build variable `PUBLIC_INDEXING`, `index` or `noindex`, **required with
  no default**, validated in `astro.config.mjs` exactly like the two URLs (the
  `rch-mkt-foundation` rule: each image is built for one environment and says so). `noindex`
  adds the robots meta to every page. CI's test build, the CI scan build, the staging image and
  local compose all pass `noindex`. Only the production build passes `index`, and that is listed
  on `_ops/programme/setup-and-deployment-checklist.md` for the production deploy workflow. A
  forgotten value fails the build rather than indexing the wrong host.
- **App:** unconditional, because it is the same answer in every environment, so no variable.
- **Why a meta tag and not an `X-Robots-Tag` header:** the marketing image is built per
  environment anyway, so the tag is set where the environment is already known, and it is
  provable in CI against the build. A header would need either a per-environment Traefik
  middleware (staging and production share one compose file) or a templated nginx config, and
  neither is visible to any CI test. Search engines treat the two the same for HTML.
- The API host serves JSON, not pages, and is out of scope.

## JSON-LD and the Content-Security-Policy

**Neither a hash nor a nonce.** A `<script type="application/ld+json">` is a data block: the
HTML standard's "prepare the script element" stops at the type check before it reaches the CSP
inline check, so the block is never executed and never subject to `script-src`. A nonce is
impossible on a static site in any case (nothing generates one per response), and a hash would
have to change with every locale, page and environment for no protection gained.

- `Layout` takes an optional `structuredData` object and renders it with `is:inline` and
  `set:html`, after `JSON.stringify` and escaping every `<` as `<`, so no value can close
  the element.
- `check-security-headers.sh` exempts exactly `type="application/ld+json"` from its inline-script
  rule; every other inline `<script>` still fails. Its self-test gains both cases.
- An e2e flow serves each page under a strict policy (`default-src 'self'`) and asserts that the
  block is present and that no `securitypolicyviolation` fires. Changing the block's type to an
  executable one turns it red, which is the mutation check.

## Lighthouse (`.lighthouserc.json`, weekly, ADR-0030)

- `collect.settings.skipAudits: ["is-crawlable"]`. Both URLs are staging and are now `noindex`
  by design, so that audit's verdict is known and would only subtract from the category. A
  skipped audit leaves the category, so the SEO score keeps its meaning over every other audit.
  The `noindex` is asserted positively instead by a new step in `lighthouse.yml` that fetches
  both URLs and fails unless the robots meta is there.
- `assert.assertMatrix` replaces the global `assertions`, one entry per host:
  - **marketing** (`^https://staging\.kaleem\.academy/`): the existing floors, SEO raised
    0.82 → **1.00** (measured 1.00 on 2026-09-13; SEO audits are deterministic, and the build is
    re-measured locally before merge), plus `canonical`, `hreflang`, `robots-txt`,
    `meta-description` and `document-title` each asserted at `minScore: 1`.
  - **app** (`^https://app-staging\.kaleem\.academy/`): the existing floors unchanged, plus
    `robots-txt`, `meta-description` and `document-title` at `minScore: 1`. Its SEO floor is
    raised from the first measured run, by the conductor, not guessed here.
- No floor is lowered. Skipping an audit changes what a floor measures, so the build writes a
  short ADR amending ADR-0030 (number allocated by the conductor).
- Handed to `lb-prod-first-deploy` (it also edits `.lighthouserc.json`): production marketing
  must NOT skip `is-crawlable`; there it is the check that production is indexable.

## Data model delta

None. No personal data (ADR-0023): the head, robots file and sitemap carry public page URLs
and the existing strings only. No cookie, no request to any third party.

## API delta

None.

## Frontend

- **Marketing:** `Layout.astro` (head tags, optional `structuredData`), a new
  `src/lib/seo.ts` (pure builders: canonical and alternate URLs, Open Graph locale, structured
  data, robots text, sitemap XML from a list of page files), a `siteUrl()` helper in
  `src/lib/urls.ts` beside `appUrl()`, and two static endpoints, `src/pages/robots.txt.ts` and
  `src/pages/sitemap.xml.ts`. The sitemap reads the page files with `import.meta.glob`, so a new
  page is listed with no edit; `404` and dynamic (`[...]`) routes are left out until a unit needs
  them. `HomePage.astro` passes the structured data.
- **Dashboard:** `index.html` gains `<meta name="robots" content="noindex">`; new
  `public/robots.txt`. No route, component or bundle change.
- RTL and a11y: nothing visible changes. `og:locale` and `hreflang` follow the page's locale.

## Module boundaries

Marketing and dashboard static files, meta CI. No backend, no import-linter edge, no route
outside the existing pages. `infra` is untouched.

## Out of scope

- `og:image`, a logo in JSON-LD, and favicon or manifest changes: they follow the brand assets.
- Search Console verification and the production canonical domain: both come from
  `PUBLIC_SITE_URL` and the setup step (listed on the setup checklist).
- `noindex` on the API host; per-page structured data beyond the home page (page units add their
  own); the blog's own drafts rule (`rch-mkt-blog-scaffold`).
- An apex redirect or `www` handling (`rch-mkt-apex-hosting`).

## Test plan

Unit (marketing vitest, 100% floor unchanged):
- `seo.ts`: canonical is absolute and per locale (`/` → `<site>/`, `/ar/`; `/pricing/` →
  `<site>/ar/pricing/`); alternates are exactly `en`, `ar`, `x-default`; structured data
  escapes `</script>`; robots text names the sitemap and has no `Disallow`; the sitemap maps
  `pages/index.astro`, `pages/ar/index.astro` and a fake `pages/pricing.astro` to the right
  `<loc>` and `xhtml:link` pairs, and drops `404` and `[slug]` files.
- `Layout`: emits canonical, three alternates and the Open Graph set from its props in both
  locales; emits the robots meta only under `PUBLIC_INDEXING=noindex`; emits JSON-LD only when
  given; still refuses a blank description.
- `astro.config.mjs` (`tests/config.test.ts`): refuses a missing or unknown `PUBLIC_INDEXING`,
  naming it.
- The two endpoints return `text/plain` and XML with the real pages listed.

Dashboard unit: `index.html` has the robots meta; `public/robots.txt` is the exact text.

Meta: `test-check-security-headers.sh` passes a page with a JSON-LD block and still fails a
page with an inline `type="module"` script.

e2e (D3): see the plan. Marketing `e2e/seo.spec.ts` (head tags per route and their targets
answer 200; robots.txt; sitemap equals `e2e/routes.ts`; JSON-LD under a strict CSP; robots meta
matches the build's `PUBLIC_INDEXING`). Dashboard `e2e/indexing.spec.ts` (robots meta on
`/login`; `/robots.txt` is `text/plain` through the real nginx, not the shell).

Live, after deploy: the new `lighthouse.yml` step, and the first weekly run green on the new
matrix.

## Open questions

None. The owner approved this spec on 2026-11-22 (commit `b9353a5`) and with it recorded these
answers:

- `dec-indexing` is settled as this spec recommended: only the production marketing site is
  indexed; the dashboard app is `noindex` in every environment; the staging marketing site is
  `noindex`.
- The marketing JSON-LD is allowed by the Content-Security-Policy as a data block. It never runs
  as code, so the policy carries no hash and no nonce for it.
- Lighthouse's `is-crawlable` audit is skipped on staging. That is recorded in ADR-0076, which
  amends ADR-0030 (number allocated by the conductor). No threshold is lowered.
- `rch-security-headers` stage 2 (a report-only CSP on marketing, as a static nginx policy) is
  queued to land shortly. The JSON-LD block needs nothing from that policy, so the two do not
  conflict; the only shared surface is `check-security-headers.sh`, which this unit narrows
  (see "JSON-LD and the Content-Security-Policy").
