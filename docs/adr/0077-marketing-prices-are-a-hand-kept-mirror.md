---
number: 0077
title: The marketing site's prices are a hand-kept mirror, gated by a status
status: accepted
date: 2026-12-16
---

## Context

The public pricing page (`rch-mkt-pricing`) has to state what each plan costs and what a month
buys. Three facts shape where those numbers can come from:

- The marketing site is static and makes no API calls (marketing `CLAUDE.md`).
- `GET /api/v1/billing/plans/` is `IsAuthenticated`, so a visitor and a build have no unauthenticated
  read of the plans.
- Stripe's Price is the source of truth for what is charged. `SubscriptionPlan.display_amount` is the
  dashboard's display mirror of it, and `billing.services.detect_price_drift` compares the two
  nightly.

The owner has not set real prices (`dec-live-pricing`), and tax-inclusive wording is a counsel item
(`lb-dec-tax`), both deferred.

## Decision

1. **The price source is one data file, `marketing/src/data/pricing.ts`, kept by hand.** It is a
   third mirror of the same facts (amount, currency and monthly lessons per plan, the lesson length
   and the cancellation notice). Each value that copies a backend constant names it in a comment.
2. **Its `status` gates everything that could mislead.** While it says `placeholder`, the page shows
   a visible notice and asks not to be indexed in every build, the sitemap omits it, and no `Offer`
   JSON-LD is emitted. `final` removes all four. Going final also needs the `lb-dec-tax` wording.
3. **One currency per plan, in every language.** Checkout charges one Stripe Price, so a different
   currency per language would quote a price nobody can pay. Amounts are formatted per locale with
   `Intl`, using the currency's own exponent.

## Rejected

- **A public `plans/` read at build time.** The build would depend on the API being up, and a
  staging build would bake staging's test prices into the image.
- **A client-side fetch.** It breaks the static, no-API rule and shows a page with no prices to
  anyone whose script or request fails.
- **A currency chosen by locale.** See decision 3.

## Consequences

- A price change is three edits: the Stripe Price, the `SubscriptionPlan` row, and the data file.
  Nothing automated compares the file with the row, and the owner checks it by hand at the price
  change (marketing `CLAUDE.md` says so).
- Unit tests pin the file's shape (one plan of each type, positive integers, a currency `Intl`
  knows) and the two rules copied from the backend, not their agreement with the live rows.
- The placeholder state means a staging or production build can ship the page safely before the
  owner sets prices. Whether a placeholder may appear on a production page at all is on
  `hg-counsel-review` and `launch-go-no-go`.
