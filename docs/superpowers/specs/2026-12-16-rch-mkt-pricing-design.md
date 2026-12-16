---
name: rch-mkt-pricing
phase: v1 (Phase E, stream mkt)
modules: [marketing]
status: approved
created: 2026-12-16
closed: null
---

## Goal

A public pricing page at `/pricing/` and `/ar/pricing/` that states the two plans as they are
built (Individual and Family), what a month buys, and the rules that come with every plan.
Today the only list of plans is the dashboard's `/billing`, behind a login
(`GET /api/v1/billing/plans/` is `IsAuthenticated`).

Every price amount, currency and monthly lesson quota is a **placeholder** held in one data
file, `marketing/src/data/pricing.ts`. The owner sets the real figures later
(`dec-live-pricing`: "Individual and Family at owner-set amounts"). While the file says
`status: "placeholder"`, the page shows a visible notice, asks not to be indexed in every build,
stays out of the sitemap and carries no `Offer` JSON-LD. Setting `status: "final"` removes all
four. That follows the precedent the blog set for "noindex until a post is published".

Decisions cited:

- `dec-live-pricing`: two plans, owner-set amounts, so no amount is decided here.
- `rch-d-cta-trial`: trials are cut (`D-trl-exists` = Drop), so the CTA is "Get started" to the
  app's `/register`.
- `lb-dec-tax`: tax-inclusive wording is a counsel item, deferred by the owner. The page makes
  **no tax statement** until then (see Out of scope).
- `dec-indexing`: unchanged. This unit adds a per-page reason for `noindex` and never removes the
  build's.
- `dec-spec-approval`: the owner approves this spec, because it displays prices.

ADR: `needs_adr: "price source"`. The ADR is written in this unit (plan step 1).

Human gates:

- `hg-marketing-content`: the owner edits and approves the draft copy below before the unit
  lands.
- `hg-arabic-review`: deferred to the final pass and owed. The Arabic copy is a draft.
- `hg-counsel-review`: deferred. It covers the tax-inclusive wording and whether a placeholder
  price may appear on a production page.

## State at `origin/main` (marketing `5995704`, backend `71a393e`, dashboard `bbcb0ac`, meta `1ab9853`)

- **Marketing** is a static Astro site with no API calls (marketing `CLAUDE.md`).
  - Its pages are `/`, `/ar/`, `/blog/` and `/ar/blog/`, each a thin wrapper around a shared
    component with a `locale` prop.
  - Strings live in `src/i18n/en.ts` and `src/i18n/ar.ts`. `ar` `satisfies Messages`, a type
    derived from `en`. `t()` has no interpolation.
  - `Layout.astro` takes `noindex`, `structuredData` and `path`. It derives the canonical URL,
    the `hreflang` set and the Open Graph tags from those props.
  - The header holds exactly three links: the mark, the language switch and "Sign in". Sign in
    is last, and `e2e/locale.spec.ts` asserts the count of 3.
  - `sitemap.xml.ts` lists every page file. Its only exception is a blog index with no post.
  - The coverage floor is 100/100/100.
- **Plans as built** (`backend/kaleem/billing`):
  - `SubscriptionPlan` has `plan_type` (`individual` | `family`), `sessions_per_cycle`,
    `display_amount` (minor units) and `currency` (lowercase ISO-4217). Stripe's Price is the
    charge source of truth, and `services.detect_price_drift` compares the row with it nightly.
  - Individual: a student profile that is not a linked child (`_require_eligible_buyer`).
  - Family: a parent profile. The checkout is `quantity: 1`, and every linked child gets the
    plan's `sessions_per_cycle` (`get_session_allowance` resolves a child through the parent's
    family plan).
  - The allowance is per cycle. Unused lessons are not carried over: the limit is the plan's
    quota plus credits from staff remedies only.
  - Cancelling the subscription sets `cancel_at_period_end`, and the subscription stays entitled
    until the period ends.
- **Lesson rules** (`backend/kaleem/scheduling`):
  - `SESSION_DURATION_MINUTES = 60`.
  - `CANCELLATION_NOTICE = 24h`: a family cancelling at or beyond 24 hours before the lesson gets
    the lesson back. Inside 24 hours it is spent.
- **Dashboard** `formatPrice` divides by 100 and formats with `Intl.NumberFormat(locale,
  {style: "currency"})`. The plan names there are "Individual" / "فردي" and "Family" / "عائلي".

## User flow

**Visitor.**
1. From the header link "Pricing" on any page, or directly, they open `/pricing/` (or
   `/ar/pricing/`).
2. They see:
   - the heading and a one-line intro;
   - while the prices are placeholders, a notice saying so;
   - two plan cards (h2 each), each giving the name, who it is for, the price with "per month",
     the monthly lessons (per child for Family), and a "Get started" link to the app's
     `/register`;
   - a list, "Every plan includes", of the built rules.
3. Prices and every number are formatted in the page's language with `Intl`, so an amount reads
   differently in `en` and `ar`.
4. The language switch goes to the same page in the other language.

**Owner (in git), when real prices are set.** They edit `src/data/pricing.ts` (amounts, currency,
quotas) to match the live `SubscriptionPlan` rows and Stripe Prices, and set
`status: "final"`. They also delete `indexable: false` from the two pricing routes in
`e2e/routes.ts`. `seo.spec.ts` stays red until both edits are made, by design. The page then
drops the notice and the page-level `noindex`, joins the sitemap, and emits `Offer` JSON-LD.
The tax wording (`lb-dec-tax`, counsel) must exist before that flip, and marketing `CLAUDE.md`
says so.

**Error cases (all at build or test time):**

- a currency `Intl` does not know, a non-positive or non-integer amount or quota, or a plan type
  missing or repeated fails the unit tests;
- a `{placeholder}` in a string with no value throws at render, so the build fails rather than
  print `{count}`.

## Data model delta

None in the backend. One marketing data file:

```ts
// src/data/pricing.ts
export interface PlanPrice {
  type: "individual" | "family";
  amountMinor: number;      // minor units, Stripe's convention   PLACEHOLDER
  currency: string;         // lowercase ISO-4217, Stripe's       PLACEHOLDER
  lessonsPerMonth: number;  // per child on Family                PLACEHOLDER
}
export interface Pricing {
  status: "placeholder" | "final";
  lessonMinutes: number;            // = scheduling SESSION_DURATION_MINUTES (built: 60)
  cancellationNoticeHours: number;  // = scheduling CANCELLATION_NOTICE (built: 24)
  plans: readonly PlanPrice[];      // exactly one of each type, Individual first
}
```

The placeholder values mirror the backend's dev fixture plan (`grant_dev_subscription`: 5000
`usd`, 4 per cycle) for both plans, so staging's marketing page and its dashboard agree. They
are not a pricing decision. Each value carries a `PLACEHOLDER` comment, and the file's header
says who sets the real ones (`dec-live-pricing`).

## API delta

None. The page makes no API call (ADR, below). `plans/` stays behind login.

## Frontend

The **marketing** site. The dashboard is untouched.

- **Pages.** `src/pages/pricing.astro` and `src/pages/ar/pricing.astro` are thin wrappers:
  `<PricingPage locale=… pricing={PRICING} />`. The data comes in as a prop, so tests can render
  the final state.
- **Component.** `src/components/PricingPage.astro` renders `Layout` with
  `path="/pricing/"`, `noindex={status === "placeholder"}`, and `structuredData` only when
  final.
  - It renders one `h1` and two plan `<section>`s, each with an `h2`.
  - The notice is a `<p role="note">`, shown while the status is `placeholder`.
  - The CTA is `<a href={appUrl("/register")}>`, at least 44px tall.
  - The rules are a `<ul>`.
  - Styling uses semantic token utilities only (as in `Layout`). The layout is one column below
    `sm` and two columns above, with no sideways scroll at 320px.
- **Helpers.** `src/lib/pricing.ts` holds pure functions with no `import.meta.env`, so the e2e
  can import them:
  - `formatPrice(amountMinor, currency, locale)` divides by the currency's own ISO exponent
    (`resolvedOptions().maximumFractionDigits`), not a fixed 100, and does not catch an invalid
    currency;
  - `fill(template, values, locale)` formats every `{name}` number with `Intl.NumberFormat(locale)`
    and throws on a missing value;
  - `pluralForm(locale, forms, count)` uses `Intl.PluralRules`;
  - `pricingIsIndexable(pricing)`;
  - `pricingStructuredData(site, pricing)` returns a `Service` with `provider` Organization and
    one `Offer` per plan: `price` as a decimal string, `priceCurrency` upper-case, and a
    `UnitPriceSpecification` with `billingDuration: "P1M"`. It returns `undefined` while the
    status is `placeholder`.
- **Header (shared, minimal).** One link, "Pricing", is added in `Layout.astro` between the mark
  and the language switch, so Sign in stays last. It gets one key, `shell.pricing`.
- **Sitemap (shared, minimal).** `sitemap.xml.ts` drops both pricing URLs while
  `!pricingIsIndexable(PRICING)`.
- **Strings.** A `pricing` block goes in both catalogues. A plural string is an object with all
  six CLDR categories (`zero one two few many other`) in **both** catalogues: English repeats
  its forms, so the shared `Messages` shape still holds.

### Draft copy (`hg-marketing-content`: the owner edits and approves before landing)

`{count}`, `{minutes}` and `{hours}` are numbers formatted per locale. Prices are rendered from
the data file and are not in the copy.

| Key | English | Arabic (draft, `hg-arabic-review`) |
|---|---|---|
| `shell.pricing` | Pricing | الأسعار |
| `pricing.title` | Pricing — kaleem | الأسعار — kaleem |
| `pricing.description` | Monthly plans for live one-to-one lessons in Quran, Tafsir and Arabic: one for a learner on their own, one for a parent and their children. | اشتراكات شهرية لدروس مباشرة فردية في القرآن والتفسير واللغة العربية: خطة لمتعلّم يدرس بنفسه، وخطة لوليّ الأمر وأطفاله. |
| `pricing.heading` | Pricing | الأسعار |
| `pricing.intro` | Choose a monthly plan. Every lesson is live and one to one, with a teacher matched to you. | اختر اشتراكًا شهريًا. كل درس مباشر وفردي، مع معلّم يُختار ليناسبك. |
| `pricing.placeholderNotice` | These prices are placeholders, not final prices. | هذه الأسعار مؤقتة وليست الأسعار النهائية. |
| `pricing.perMonth` | per month | شهريًا |
| `pricing.cta` | Get started | ابدأ الآن |
| `pricing.individual.name` | Individual | فردي |
| `pricing.individual.audience` | For a learner who studies on their own account. | لمتعلّم يدرس من حسابه الخاص. |
| `pricing.individual.lessons` | one: {count} live lesson each month; other: {count} live lessons each month | one: درس مباشر واحد كل شهر؛ two: درسان مباشران كل شهر؛ few: {count} دروس مباشرة كل شهر؛ many: {count} درسًا مباشرًا كل شهر؛ zero/other: {count} درس مباشر كل شهر |
| `pricing.family.name` | Family | عائلي |
| `pricing.family.audience` | For a parent. Add your children to your account, and each child gets their own lessons. | لوليّ الأمر. أضف أطفالك إلى حسابك، ولكل طفل دروسه الخاصة. |
| `pricing.family.lessons` | one: {count} live lesson per child each month; other: {count} live lessons per child each month | one: درس مباشر واحد لكل طفل كل شهر؛ two: درسان مباشران لكل طفل كل شهر؛ few: {count} دروس مباشرة لكل طفل كل شهر؛ many: {count} درسًا مباشرًا لكل طفل كل شهر؛ zero/other: {count} درس مباشر لكل طفل كل شهر |
| `pricing.includes.heading` | Every plan includes | تشمل كل خطة |
| `pricing.includes.lessons` | Live one-to-one video lessons of {minutes} minutes. | دروس فردية مباشرة بالفيديو، مدة كل درس {minutes} دقيقة. |
| `pricing.includes.teacher` | A teacher matched to your subject and your preferences, including whether you want a male or a female teacher. | معلّم يُختار حسب المادة وتفضيلاتك، ومنها أن يكون المعلّم رجلًا أو امرأة. |
| `pricing.includes.subjects` | Lessons in Quran, Tafsir or the Arabic language. | دروس في القرآن أو التفسير أو اللغة العربية. |
| `pricing.includes.cancelLesson` | Cancel a lesson at least {hours} hours before it starts and it goes back into your month. | إذا ألغيت درسًا قبل موعده بـ{hours} ساعة على الأقل، يعود إلى رصيد شهرك. |
| `pricing.includes.noRollover` | Lessons you don't use in a month do not carry over to the next. | الدروس التي لا تستخدمها في شهر لا تنتقل إلى الشهر التالي. |
| `pricing.includes.cancelPlan` | Cancel your plan at any time. You keep your lessons until the end of the month you paid for. | يمكنك إلغاء اشتراكك في أي وقت، وتبقى دروسك متاحة حتى نهاية الشهر الذي دفعت عنه. |

**Every claim and where it is built.** Nothing else is claimed: no testimonials, no statistics,
no "best" or "trusted by".

| Claim | Source at `origin/main` |
|---|---|
| Two plans; Individual for a learner on their own account, Family for a parent | `billing/models.py` `PlanType`; `services._require_eligible_buyer` |
| Family: every child gets the plan's lessons | `services.get_session_allowance` (child resolved through the parent's family plan) |
| Monthly; unused lessons don't carry over | `Subscription.current_period_end`; `get_session_allowance` (quota + staff credits only) |
| 60-minute live one-to-one video lessons | `scheduling/models.py` `SESSION_DURATION_MINUTES`; the video room (C3d) |
| Teacher matched to the subject and the teacher-gender preference | matching (`scheduling` matching, e2e "a child asking for a woman") |
| Quran, Tafsir, Arabic | curriculum subjects (`tafsir` is seeded by `seed_e2e_manual_match`) |
| A lesson cancelled 24h or more ahead goes back | `scheduling/booking.py` `CANCELLATION_NOTICE`, `_apply_cancellation` |
| Cancel at any time, lessons kept to the end of the paid month | `billing/services.py` `cancel_at_period_end`; the dashboard's `cancelBody` |

**Owner check while approving the copy.** The built Family plan is one price for the account,
however many children (`quantity: 1`), and the card says only "per month". If the owner means
Family to be priced per child, that is a backend change for `lb-prod-stripe-config`, not this
page.

**Approved 2026-12-16.** The owner approved the spec and answered the check above: Family is one price
per family account however many children (as built, `quantity: 1`), with lessons per child; the CTA
is "Get started" to `/register`; the claims are shipped behaviour only; every amount stays a
placeholder (status `placeholder`: noindex, a visible notice, no `Offer` JSON-LD) until the owner
sets real prices.

## Module boundaries

Marketing only. No backend module is called. A rule the page states is copied into the data
file with a comment naming its backend constant. The ADR records that there is no automated
cross-repo check for this copy.

## Personal data (ADR-0023)

None. The page is static. It sets no cookie (the only cookie is the existing `kaleem_locale`,
written by a tap on the switch) and has no form.

## Expand/contract, migrations

None.

## Out of scope

- **Any tax statement.** `lb-dec-tax` and counsel, deferred. The page shows no "incl. VAT", and
  `status: "final"` must not be set without it (marketing `CLAUDE.md`).
- **Real prices, currency and quotas** (`dec-live-pricing`, owner). There is one currency per
  plan and no per-locale currency: checkout charges one Stripe Price, so showing a different
  currency per language would quote a price nobody can pay.
- Making `plans/` public, or reading prices from the API at build or run time (ADR).
- An FAQ, a comparison table, trials (cut), a dark theme scan (the site cannot reach `.dark`),
  and Lighthouse per-URL assertions for `/pricing/`.

## Test plan

**Unit** (`tests/pricing.test.ts`, `tests/pricing-page.test.ts`, `tests/endpoints.test.ts`):

- `formatPrice`: `5000 usd` gives `$50.00` in `en`. In `ar` it equals Node's
  `Intl.NumberFormat("ar", …)` output and differs from `en`. `5000 jpy` gives `¥5,000` (the
  exponent, not a fixed /100). `"zzz"` throws.
- `PRICING`:
  - exactly one `individual` then one `family`;
  - each `amountMinor` and `lessonsPerMonth` is a positive integer;
  - each currency is lowercase and three letters, and `Intl` accepts it;
  - `lessonMinutes === 60` and `cancellationNoticeHours === 24`;
  - `status` is `placeholder` or `final`.
- `pluralForm`: in `ar`, 1, 2, 4, 11 and 100 pick one, two, few, many and other. In `en`, 1 and
  4 pick one and other. Every plural object in both catalogues has all six keys.
- `fill` replaces every `{name}` with the locale-formatted number and throws on a missing value.
- `pricingStructuredData`: the final fixture gives a `Service` with two `Offer`s (`"50.00"`,
  `"USD"`, `P1M`). The placeholder gives `undefined`.
- **Page, placeholder data, `en` and `ar`:**
  - `lang`/`dir`, one `h1`, the title and description;
  - two `h2` plan names, each formatted price, and the lessons line in the locale's plural form;
  - the four rules with `{minutes}`/`{hours}` filled, and the notice;
  - `<meta name="robots" content="noindex">` even with `PUBLIC_INDEXING=index` stubbed;
  - no `application/ld+json`;
  - the CTA `href` is `https://app.kaleem.test/register`;
  - the header link goes to `/pricing/` or `/ar/pricing/`, and the switch goes to the other
    locale's pricing page.
- **Page, final fixture, `index` stubbed:** no notice, no robots meta, and one JSON-LD block
  whose offers match the fixture.
- **Sitemap:** without the pricing URLs while the status is placeholder, and with both when the
  data module is mocked final.
- Home and blog tests that assert the header still pass. They assert the switch and sign-in,
  not the link count.

**e2e** (`e2e/pricing.spec.ts`, Chromium against `astro preview` of the build):

1. **Prices formatted per locale.** For each locale and each plan in `PRICING` (imported), the
   plan card shows `formatPrice(…, locale)` computed in the test runner. The test runner is
   Node, the same ICU as the build. At least one plan's `en` and `ar` strings differ, so the
   locale is proven applied.
2. **Placeholder state.** The notice is visible, the robots meta is present, and there is no
   JSON-LD on either locale.
3. **Reachable and leaves for the app.**
   - The header "Pricing" link on `/` lands on `/pricing/`, and on `/ar/` it lands on
     `/ar/pricing/`.
   - The switch on `/pricing/` lands on `/ar/pricing/`.
   - Both CTAs leave for the app's `/register`.
- `e2e/routes.ts` gains `/pricing/` and `/ar/pricing/`, both `indexable: false`. The shared
  checks then run on them: lang/dir, axe WCAG 2.2 A/AA with contrast asserted to have run,
  reflow at 320/360/430, the link crawl, canonical/`hreflang`/OG, and the sitemap equality.
- `e2e/locale.spec.ts`'s header test becomes 4 links, with Sign in still last.
- Mutation checks:
  - formatting with `"en"` for every locale turns flow 1 red;
  - deleting the header link turns flow 3 red;
  - dropping `noindex` from the placeholder state turns flow 2 and `seo.spec` red.
- **e2e time budget:** about 15 s added, from the new flows plus two routes in the shared checks.

**Not covered.**

- The final state in a built site. It is unit-tested only, because the shipped data is the
  placeholder (the blog precedent).
- Whether the data file matches the live `SubscriptionPlan` rows and Stripe. The owner checks
  this by hand when setting prices (ADR).
- How a search engine reads the `Offer`.
- Safari and iOS (there is no Apple device in this project).
- The Arabic wording (`hg-arabic-review`).

## Open questions

None that block the build:

- the prices are placeholders (owner standing decision, 2026-12-16);
- the CTA follows from trials being cut;
- the tax wording is deferred to counsel and is guarded by the placeholder state.
