---
spec: docs/superpowers/specs/2026-12-16-rch-mkt-pricing-design.md
status: approved
---

**Repos.** marketing (branch `feat/rch-mkt-pricing`, worktree
`/home/abdulkhalek/Projects/kaleem-worktrees/marketing-rch-mkt-pricing`) and meta (the ADR and
docs, in `meta-rch-mkt-pricing`). The backend and the dashboard are not touched. There are no
migrations and no dependency changes.

**Parallel units.** `rch-mkt-home` and `rch-mkt-about-curriculum` edit the same catalogues and
may edit `Layout.astro`, `e2e/routes.ts` and `e2e/locale.spec.ts`. Edits to those files stay to
the lines named below. Merge `origin/main` (never rebase) right before hand-back, and resolve
any header-link count in `locale.spec.ts` to the merged header.

## Steps

TDD throughout. Use `_tools/marketing-gate.sh <wt> -- <test files>` for the loop. Each test is
written first and seen red, then the code is written.

1. [ ] **ADR (meta).** Write `docs/adr/NNNN-marketing-prices-are-a-hand-kept-mirror.md`, taking
   the next free number at writing (0077 is the highest free number as of `1ab9853`; the conductor
   confirms it at landing).
   - **Context:** the site is static with no API calls; `plans/` is `IsAuthenticated`; Stripe's
     Price is the charge source of truth, and `SubscriptionPlan.display_amount` is the
     dashboard's display mirror, checked nightly by `detect_price_drift`.
   - **Decision:** the price source is `marketing/src/data/pricing.ts`, kept by hand as a third
     mirror. Its `status` gates the indexing, the sitemap, the notice and the `Offer` data.
   - **Rejected:**
     - a public `plans/` read at build time: the build would depend on the API being up, and a
       staging build would bake staging's test prices into the image;
     - a client-side fetch: it breaks the static, no-API rule;
     - a per-locale currency: checkout charges one Price.
   - **Consequence:** a price change is three edits (Stripe, the row and the file), and nothing
     automated compares the file with the row. The owner checks it at the price change
     (marketing `CLAUDE.md`).
2. [ ] **Helpers, test first.** Write `tests/pricing.test.ts` for the spec's `formatPrice`,
   `pluralForm`, `fill` and `pricingStructuredData` cases. Then write `src/lib/pricing.ts`.
   It has no `import.meta.env`, so `e2e/` can import it.
3. [ ] **Data file, test first.** Add the `PRICING` invariant tests to `tests/pricing.test.ts`,
   then write `src/data/pricing.ts`:
   - `status: "placeholder"`;
   - 5000 `usd` and 4 per month for both plans, each marked `PLACEHOLDER`;
   - `lessonMinutes: 60` and `cancellationNoticeHours: 24`, each commented with its backend
     constant.
4. [ ] **Catalogues, test first.**
   - In `tests/i18n.test.ts`: every plural object in `en` and `ar` has all six CLDR keys, and
     every `{name}` in a `pricing` string is one of `count`, `minutes` or `hours`.
   - Add `shell.pricing` and the `pricing` block to `src/i18n/en.ts` and `src/i18n/ar.ts`,
     copied verbatim from the spec's draft table. Mark the Arabic as a draft pending
     `hg-arabic-review`.
5. [ ] **Page, test first.** Write `tests/pricing-page.test.ts` with the spec's placeholder (en,
   ar) and final-fixture cases, using `vi.stubEnv("PUBLIC_INDEXING", "index")` as
   `blog-pages.test.ts` does. Then write `src/components/PricingPage.astro`,
   `src/pages/pricing.astro` and `src/pages/ar/pricing.astro`.
   - Use token utilities only.
   - Use logical properties only: `tests/layout.test.ts` already bans `ml-`, `pr-` and the like
     in the header. Apply the same rule to the page and assert it in the page test.
   - The CTA is at least 44px tall.
6. [ ] **Header link, test first.**
   - In `tests/layout.test.ts`, add "links Pricing to the locale's pricing page, in the page's
     language" and add the link to the "exactly one text colour" loop.
   - Add one `<a>` in `Layout.astro` between the mark and the switch.
   - In `e2e/locale.spec.ts`, the header count goes from 3 to 4, and the Sign-in comparisons
     use the last box rather than index 2.
7. [ ] **Sitemap, test first.**
   - In `tests/endpoints.test.ts`, add two cases: the placeholder omits `/pricing/` and
     `/ar/pricing/`, and with `vi.mock("../src/data/pricing")` set to final it lists both with
     both alternates.
   - In `sitemap.xml.ts`, add one filter on `pricingIsIndexable(PRICING)`.
8. [ ] **e2e.**
   - Add `/pricing/` and `/ar/pricing/`, both `indexable: false`, to `e2e/routes.ts`.
   - Write `e2e/pricing.spec.ts` with the spec's three flows.
   - Run the mutation checks from the spec and record each red result in the hand-back:
     - format with `"en"` everywhere;
     - delete the header link;
     - drop the placeholder `noindex`.
9. [ ] **Docs.**
   - In marketing `CLAUDE.md`, add a "Pricing" section:
     - the data file is the only place prices live;
     - going final takes three edits: real values matching the live rows, `status: "final"`,
       and deleting `indexable: false` from both routes;
     - never set `final` without the `lb-dec-tax` wording.
   - In `docs/architecture/marketing.md`, add a pricing paragraph.
   - In meta `CLAUDE.md`, add a D3 row for `marketing` pricing, including what is not covered,
     via `_tools/add-d3-row.py` if the conductor uses it.
   - Write a journal line.

## Gates

- Loop: `/home/abdulkhalek/Projects/kaleem-worktrees/_tools/marketing-gate.sh <marketing wt> -- tests/pricing.test.ts …`
- Before hand-back, the full gate:
  `/home/abdulkhalek/Projects/kaleem-worktrees/_tools/marketing-gate.sh <marketing wt> <meta wt>`.
  It runs:
  - `astro check`;
  - `test:coverage` against the 100/100/100 floor (no floor edit);
  - the build;
  - the nginx access-log and security-header checks (the JSON-LD is a data block and is allowed;
    no inline script or style);
  - e2e under both `noindex` and `index` builds. Pricing stays `noindex` in the `index` build,
    which is the point.
- Gitleaks over `origin/main..feat/rch-mkt-pricing` (`_tools/gitleaks-range.sh`).

## Risks

- **Node and Chromium ICU differ.** Prices are formatted at build time in Node, so the e2e
  compares against Node, not against in-page `Intl`. Asserting in-page would flake on ICU
  versions.
- **Arabic digits.** Bare `ar` follows the CLDR default (ADR-0020), so the digits may be
  Arabic-Indic. That is why `{minutes}`, `{hours}` and `{count}` go through `Intl` too: the
  digits on the page stay consistent. No digit shape is asserted.
- **Plural shape against the `satisfies Messages` check.** An `ar`-only `few`/`many` key would
  fail the excess-property check. Both catalogues carry all six keys (step 4).
- **Header conflicts with the parallel mkt units.** Resolve at the pre-hand-back merge. If
  `rch-mkt-home` lands a nav first, add the link to that nav instead.
- **The 100% coverage floor.** Both status branches are covered by the prop-driven final
  fixture and the mocked sitemap. The `throw` paths in `fill` and `formatPrice` have tests.
- **A placeholder visible in production.** Mitigated by the notice, the noindex and the omitted
  `Offer` data. Whether a placeholder may appear on a production page at all is on
  `hg-counsel-review` and `launch-go-no-go`, which are deferred.

## Verification

- Each step's tests are red first, then green.
- After the full gate, the conductor shows the owner `/pricing/` and `/ar/pricing/` from the
  build (`hg-marketing-content`). Copy edits go into the catalogues before landing.
- After deploy, a staging click-through of both locales: the notice, prices in each language,
  the header link, the CTA reaching the app's `/register`, and 320px. That is the D9 substitute.
