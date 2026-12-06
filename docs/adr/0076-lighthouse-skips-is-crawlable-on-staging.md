---
number: 0076
title: Lighthouse skips is-crawlable on staging, and a workflow step proves the noindex instead
status: accepted
date: 2026-11-22
amends: ADR-0030 (the Lighthouse thresholds are asserted per host, and one audit is skipped)
---

## Context

ADR-0030 made Lighthouse run weekly against two staging URLs, asserting one set of ratchet floors
across both, and said lowering a floor needs an ADR. `rch-mkt-seo-infra` (`dec-indexing`, approved
2026-11-22) makes both of those hosts `noindex` on purpose: only the production marketing site is
indexed. Lighthouse's `is-crawlable` audit fails on a page that says `noindex`, so from that change
on the audit fails on every run, for a reason that is the intended state, and it subtracts from the
SEO category score.

Two things were also wrong with the single set of floors. The SEO floor was 0.82 across both URLs
because the app answered `/robots.txt` with the SPA shell (`200 text/html`), which the `robots-txt`
audit reads as an invalid file, while marketing measured 1.00. A global floor can rise only to the
lower of the two sites.

## Decision

1. **`is-crawlable` is skipped** (`ci.collect.settings.skipAudits` in `.lighthouserc.json`). A
   skipped audit leaves the category, so the SEO score keeps its meaning over every other audit.
   This is not a lowered threshold: no number moves down, and what the score measures is unchanged
   for every other audit.
2. **The thing the audit would have said is proven by a step instead.** `lighthouse.yml` runs
   "Staging is not indexable" before Lighthouse: it fetches every URL in `.lighthouserc.json` and
   fails unless each says `<meta name="robots" content="noindex">` in its own head, as served
   through the edge. It is a positive check on the intended state, where the skipped audit was an
   accidental one.
3. **Floors are asserted per host** (`assert.assertMatrix`). Marketing's SEO floor rises 0.82 to
   1.00 (measured 1.00 on 2026-09-13) and `canonical`, `hreflang`, `robots-txt`, `meta-description`
   and `document-title` are each asserted at `minScore: 1`. The app keeps every existing floor,
   including SEO 0.82, and gains `robots-txt`, `meta-description` and `document-title` at 1. The
   app's SEO floor is raised from the first measured run on the new matrix, not guessed.
4. **Production must not skip the audit.** There `is-crawlable` is the check that the site is
   indexable. Whoever adds a production URL to `.lighthouserc.json` (`lb-prod-first-deploy`) puts
   it in its own matrix entry and a collect section that does not skip it.

## Alternatives considered

- **Leave the audit on and lower the SEO floor** to absorb its failure. Rejected: it is a lowered
  floor, which needs an ADR for what is the intended state, and it would hide every real SEO
  regression behind the same penalty.
- **Serve staging without `noindex` while Lighthouse runs.** Rejected: staging would be briefly
  indexable, and a header that changes by caller is a way to fool the one check that matters.
- **Assert `is-crawlable` at `minScore: 0` for staging.** Rejected: it keeps the audit in the
  category score, so the penalty stays; only the assertion would be silenced.

## Consequences

- A staging page that loses its `noindex` is caught by the step, loudly and by name, where the
  skipped audit would have gone green.
- The skip is blunt: it applies to every URL in the collect list. That is correct while the list is
  staging only, and is exactly why decision 4 exists.
- `assertMatrix` entries match by URL pattern; a new URL with no matching entry is asserted
  against nothing. A unit that adds a URL adds its entry in the same change.
- Lowering any floor still needs an ADR (ADR-0026, ADR-0030). This one lowers none.
