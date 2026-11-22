---
spec: docs/superpowers/specs/2026-11-22-rch-mkt-seo-infra-design.md
status: approved
---

Branch `feat/rch-mkt-seo-infra` in marketing, dashboard and meta (worktrees per runbook section
1). infra is not touched. No migration, no new dependency, no lockfile change. Marketing has no
`_tools` script: run its gate as runbook section 2 says, with `PUBLIC_SITE_URL=https://kaleem.test
PUBLIC_APP_URL=https://app.kaleem.test PUBLIC_INDEXING=noindex` in the environment.

## Steps

1. [ ] **Two pre-flight measurements (no commit).** Record both results in the hand-back.
   - Lighthouse: build marketing with a throwaway robots meta, `pnpm preview`, then run
     `npx -y lighthouse@12 <url> --only-categories=seo --skip-audits=is-crawlable
     --output=json` with Playwright's Chromium as `CHROME_PATH`. Confirm
     `categories.seo.auditRefs` has no `is-crawlable` and the score is not reduced by the
     `noindex`. If a skipped audit still counts, stop and escalate: the Lighthouse design
     changes.
   - vitest: confirm `vi.stubEnv("PUBLIC_INDEXING", ...)` reaches `import.meta.env` inside a
     Layout rendered by the Astro container. If it does not, the decision moves into a
     `robotsMeta(indexing)` function in `seo.ts` that Layout calls with the env value, and the
     Layout test covers only the `noindex` case CI builds with.

2. [ ] **`PUBLIC_INDEXING` is required (marketing).** Test first in `tests/config.test.ts`:
   refuses `""` and `"maybe"` with `/PUBLIC_INDEXING must be/`, accepts `index` and `noindex`.
   Then `astro.config.mjs` validates it beside the two URLs, `vitest.config.ts` sets
   `PUBLIC_INDEXING ??= "noindex"`, and the `Dockerfile` build stage takes `ARG PUBLIC_INDEXING`.

3. [ ] **`siteUrl()` (marketing).** Test first in `tests/urls.test.ts`
   (`siteUrl("/ar/") === "https://kaleem.test/ar/"`, missing slash tolerated), then add it to
   `src/lib/urls.ts` reading `PUBLIC_SITE_URL`, the same way `appUrl` reads its variable.

4. [ ] **`src/lib/seo.ts` pure builders (marketing).** New `tests/seo.test.ts` first, with the
   cases in the spec's test plan: `canonicalUrl`, `alternates` (exactly `en`, `ar`, `x-default`),
   `ogLocale` (`en_US`, `ar_AR`), `homeStructuredData` (an `@graph` of `Organization` and
   `WebSite`), `jsonLdText` (escapes `<`, so `"</script>"` cannot close the element),
   `robotsTxt(site)` (`User-agent: *`, `Allow: /`, `Sitemap:`, no `Disallow`),
   `pagePaths(globKeys)` (`./index.astro` → `/`, `./ar/index.astro` → `/ar/`, `./pricing.astro`
   → `/pricing/`; drops `404` and `[slug]`) and `sitemapXml(site, paths)` (one `<url>` per locale
   URL, each with `xhtml:link` alternates for both locales and `x-default`).

5. [ ] **Layout head (marketing).** Extend `tests/layout.test.ts` first: canonical, three
   alternates and the Open Graph set (`og:title`, `og:description`, `og:url`, `og:type`,
   `og:site_name`, `og:locale`, `og:locale:alternate`, `twitter:card`) for `/` and `/ar/`, and
   for `path: "/pricing/"`; the robots meta present under `noindex` and absent under `index`;
   JSON-LD absent without `structuredData` and present, escaped, with it. Then edit
   `src/layouts/Layout.astro`. The block is `<script is:inline type="application/ld+json"
   set:html={jsonLdText(data)} />`.

6. [ ] **Endpoints (marketing).** New `tests/endpoints.test.ts` first: `GET` of
   `src/pages/robots.txt.ts` is `text/plain; charset=utf-8` with the sitemap line; `GET` of
   `src/pages/sitemap.xml.ts` is `application/xml` and lists `https://kaleem.test/` and
   `https://kaleem.test/ar/`. Then the two endpoints, the sitemap using
   `import.meta.glob("./**/*.astro")` and `pagePaths`.

7. [ ] **Home structured data (marketing).** Extend `tests/home.test.ts` first (one JSON-LD block
   on each locale's home, parsing to the expected `@graph`), then pass `homeStructuredData()` from
   `HomePage.astro`.

8. [ ] **Checker exemption (meta).** In `.github/scripts/test-check-security-headers.sh`, first
   add a fixture page with a `<script type="application/ld+json">` block that must PASS and keep
   one with an inline `<script type="module">` that must FAIL; run it and see the first red. Then
   narrow the inline-script pattern in `check-security-headers.sh` to exempt exactly
   `type="application/ld+json"`, and update its header comment.

9. [ ] **Marketing e2e `e2e/seo.spec.ts`.** Iterates `ROUTES`:
   - head: canonical equals `PUBLIC_SITE_URL` + the route path; alternates point at the right
     counterpart; Open Graph `og:url` equals the canonical, `og:title`/`og:description` equal
     the title and description; each canonical and alternate path answers 200 on the preview
     server (origin swapped for `baseURL`);
   - robots meta present if and only if `process.env.PUBLIC_INDEXING === "noindex"`;
   - JSON-LD (home routes): the page is fetched through `page.route` and fulfilled with an added
     `Content-Security-Policy: default-src 'self'`; a `securitypolicyviolation` listener records
     nothing, and exactly one `application/ld+json` block parses with the `Organization` URL of
     the site.
   Plus two site-wide tests: `/robots.txt` (200, `text/plain`, names the sitemap, no `Disallow`)
   and `/sitemap.xml` (200, XML, its `<loc>` pathnames equal the `ROUTES` paths as a set).
   Budget: under 10 s added on Chromium.

10. [ ] **Build inputs (meta).** `PUBLIC_INDEXING: noindex` in `ci.yml`'s `marketing-build`
    env; `--build-arg PUBLIC_INDEXING=noindex` on both marketing `docker buildx` calls in
    `ci.yml` (the scan image and the staging image); `PUBLIC_INDEXING: noindex` in
    `docker-compose.local.yml`. Grep the meta tree for `PUBLIC_APP_URL` afterwards: every place
    that sets it must now set `PUBLIC_INDEXING` too.

11. [ ] **Dashboard.** Test first in a new `src/test/indexing.test.ts`: `index.html` contains
    `<meta name="robots" content="noindex" />`, and `public/robots.txt` is exactly
    `User-agent: *\nAllow: /\n`. Then add both. New `e2e/indexing.spec.ts` (no login): `/login`
    has the robots meta; `/robots.txt` answers `200 text/plain` with those bytes through the real
    nginx (the shell answers `text/html`, which is the defect being fixed).

12. [ ] **Lighthouse (meta).** `.lighthouserc.json`: `collect.settings.skipAudits:
    ["is-crawlable"]`; `assert.assertMatrix` per host as the spec lists, with the existing
    floors copied unchanged except marketing SEO 0.82 → 1.00. Validate with
    `npx -y @lhci/cli@0.15.x assert --config=.lighthouserc.json` against the step-1 report, or
    at least `jq . .lighthouserc.json`. `lighthouse.yml`: a step before `autorun`, "Staging is
    not indexable", that `curl -fsS`es both URLs and fails unless each contains
    `name="robots" content="noindex"`. ADR amending ADR-0030 (number from the conductor):
    `is-crawlable` is skipped on staging and proven by that step instead; production must not
    skip it.

13. [ ] **Docs.** `docs/architecture/marketing.md`: a "Search and indexing" section (head tags,
    `PUBLIC_INDEXING`, robots, sitemap from the page glob, JSON-LD and the checker exemption).
    `marketing/CLAUDE.md`: `PUBLIC_INDEXING` beside the two URLs. `ISSUES.md`: update the
    Lighthouse entry (per-URL floors now exist; the app SEO floor is raised after the first
    run). Add a row to `_ops/programme/setup-and-deployment-checklist.md`: the production
    marketing build passes `PUBLIC_INDEXING=index` and `PUBLIC_SITE_URL=https://kaleem.academy`;
    Search Console verification follows once DNS exists; the production Lighthouse config must
    assert `is-crawlable`.

14. [ ] **Hand-back.** In each worktree `git merge --no-edit origin/main` (never rebase), re-run
    the gates below, `gitleaks-range.sh "${WT}" origin/main..HEAD`, the floor grep, and the
    runbook section 3 block. `needs: none` (no VPS env var: the value is a build argument in
    `ci.yml`).

## Gates

- Marketing: `pnpm install --frozen-lockfile && pnpm check && pnpm test:coverage && pnpm build
  && pnpm e2e` (100% floor unchanged), then from the meta worktree
  `.github/scripts/check-security-headers.sh <WT>/nginx.conf <WT>/dist
  <WT>/security-headers.expected` and `check-nginx-access-log.sh`.
- Dashboard: `_tools/dashboard-gate.sh "${WT}" src/test/indexing.test.ts` in the loop, the full
  gate before hand-back. Dashboard e2e is optional locally (slot rules, runbook section 2); CI is
  the authority and its log must name `indexing.spec.ts`.
- Meta: `bash .github/scripts/test-check-security-headers.sh`; `actionlint` if installed.

## Mutation checks (each red with the fix reverted, green with it restored)

- Delete `dashboard/public/robots.txt`: the e2e robots test reads `text/html`.
- Remove the robots meta from `Layout`: the e2e robots-meta test fails under `noindex`.
- Give the JSON-LD block `type="text/javascript"`: the CSP e2e records a violation.
- Revert the checker exemption: its self-test fails on the JSON-LD fixture.
- Add a page file without listing it in `e2e/routes.ts`: the sitemap-equals-routes test fails.
- Drop the `<` escaping: the `jsonLdText` unit test fails.

## e2e (D3)

Marketing `e2e/seo.spec.ts` and dashboard `e2e/indexing.spec.ts`, as above. What they do not
prove: that the deployed staging carries the tag (the `lighthouse.yml` step does, weekly), how a
real search engine or a real link preview renders the page (a human check after deploy:
paste the staging URL into one preview tool and read the result), and nothing on Safari.

## Risks

- **A skipped audit may still count in the SEO category.** Step 1 measures it before anything
  is built on it; the fallback is an escalation, not a quietly lowered floor.
- **Marketing SEO at 1.00 has no headroom.** The new `canonical` and `hreflang` audits could
  fail on staging for a reason the local run cannot see (an edge redirect). If the first weekly
  run is red on them, read the report; fix the cause, never lower the floor without an ADR.
- **`ci.yml` and `docker-compose.local.yml` are edited by other units.** The edits are one line
  each; merge `origin/master` before hand-back and re-check every marketing build call has the
  argument.
- **Another unit adds a page in parallel** (`rch-mkt-home`, `-pricing`, ...). The sitemap reads
  the page glob, so it needs no edit; that unit's `e2e/routes.ts` entry keeps the
  sitemap-equals-routes test green.
- **`index.html` is shared with the PWA units.** One added line in `<head>`; resolve by keeping
  both.

## Verification

The gates above green in all three worktrees, the mutation checks recorded, CI green with both
new e2e spec names in its log, then after the staging deploy: `curl` of
`staging.kaleem.academy/robots.txt`, `/sitemap.xml` and `app-staging.kaleem.academy/robots.txt`
show the new files; a dispatched `lighthouse.yml` run is green on the new matrix, and its app SEO
score is the conductor's input for raising the app floor.
