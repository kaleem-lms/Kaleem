# Marketing site architecture

The public site (`marketing/`, Astro, static). It makes no API calls and holds no state of its
own. Spec: `docs/superpowers/specs/2026-11-22-rch-mkt-foundation-design.md`.

## Locales

- English at `/`, Arabic at `/ar/` (RTL). One page file per locale per page, each a thin wrapper
  around a shared component that takes a `locale` prop. The page's locale-free `path` goes to
  `Layout`, which builds the language switch from it.
- `Layout.astro` takes a required `locale` and writes `<html lang dir>` from it, plus a header:
  the brand mark (inlined, named in the page's language), the language switch (it names the other language in itself, and carries
  that language's `lang`/`hreflang`) and a Sign in link to `PUBLIC_APP_URL` + `/login`.
- Strings live in `src/i18n/en.ts` and `ar.ts`; `ar.ts` is typed `satisfies` the English shape, so
  a missing key fails `astro check`. `brand.name` is `kaleem` in English and the vocalised `كَلِيم` in Arabic: it is the accessible name of the mark and the lockup.
- **Brand (`inf-brand-marketing`, `@kaleem/tokens` v0.3.0).** `src/components/BrandMark.astro` inlines
  one SVG from the package (`?raw`, through its `./brand/*` export): the mark in the header link, the
  locale's lockup (`lockup-ltr` on `/`, the stacked `lockup-rtl` on `/ar/`) inside the home `<h1>`. It
  is inlined, never `<img src>`, because an external SVG does not inherit `currentColor` and would
  paint black; the colour is the holder's `text-primary-text`, and forced colours follow it. The span
  is `role="img"` with `aria-label`, which is its only name: the file's own Latin `<title>` is stripped
  on inlining (as in the dashboard's `Wordmark`), so `/ar/` has no English name or tooltip, and the
  document's `<title>` is the only one on the page. The `<h1>` keeps its heading role. A page with two lockups
  would repeat the lockup's `id="ar"` / `id="la"`. `public/` holds copies of `favicon.svg`,
  `favicon-32.png`, `apple-touch-icon.png`, `og.png` and the two email headers (`email-header.png`
  160x81, `@2x` 320x163) from the package's `brand/dist/`; `tests/brand-assets.test.ts` fails when a
  re-pin is not followed by a re-copy. Astro's stock `favicon.ico` is gone (no `.ico` ships).
- Arabic text uses IBM Plex Sans Arabic (`@fontsource`, 400 and 600), applied only under
  `[dir="rtl"]`. The faces are unicode-range subset, so the English home downloads none.

## Home page

`src/components/HomePage.astro` (`rch-mkt-home`; spec `docs/superpowers/specs/2026-12-16-rch-mkt-home-design.md`),
rendered by `pages/index.astro` and `pages/ar/index.astro`. Six sections in `<main>`: the hero (the
`<h1>` stays the locale's lockup, named by the brand; the headline is the lead paragraph under it),
How it works (`#how`, an ordered list of four steps), For parents, Questions (`#faq`, six native
`<details>`/`<summary>` items, closed by default, no script), a Teach with kaleem band and a closing
call to action. The primary call to action is "Get started", a link to `appUrl("/register")` (the
dashboard's registration; there is no trial). The teacher band links to `appUrl("/apply")`. Both
come from `PUBLIC_APP_URL` and are named once in the component. The section and FAQ order are
`as const` key lists typed against the catalogue; the text is the `home` block of `en.ts`/`ar.ts`
only, so an owner's copy edit touches those two files and nothing else.

**The claims rule.** Every claim on the page is a row of the spec's claims table, each pointing at
shipped behaviour (for example: a parent never enters the lesson, `scheduling/rooms.py`
`is_participant`; the 24-hour cancellation window, `scheduling/booking.py` `CANCELLATION_NOTICE`).
No testimonial, statistic, count, credential, partnership, outcome claim, price or sacred text.
A unit test fails on any digit in the `home` copy, which is how a number cannot slip in during a
copy edit. The one exception is the age 18 in the two sentences about reading a child's messages,
which a second test requires. A claim that is added must first add its row. When the behaviour behind a row changes
(the cancellation window, the lesson allowance), the copy goes stale silently, so the unit that
changes the behaviour updates the copy. Headings use the display face for English only (Fraunces
has no Arabic glyphs).

## The locale cookie

`kaleem_locale=ar`, the only cookie the site writes. A tap on the language switch writes it
(`Path=/; Max-Age=31536000; SameSite=Lax`, `Secure` on https, no `Domain`, so it is host-only and
never reaches the app or API hosts). Switching back to English deletes it. It is never written on
page load. It holds a two-letter language code: no identifier, no personal data (ADR-0023). It is
a user-interface-customisation cookie, consistent with `dec-cookies` = None. The cookie page
(`rch-mkt-legal-pages`) must list it.

On load, a deferred module script sends a returning Arabic visitor from the bare `/` to `/ar/`,
keeping the query string and hash. No other path is ever redirected. The redirect runs in the
browser, so such a visitor sees the English page briefly first; a server-side redirect is a later
option (`ISSUES.md`). Without JavaScript the switch is a plain link and both locales work.

## Build-time configuration

`PUBLIC_SITE_URL` (Astro `site`) and `PUBLIC_APP_URL` (the Sign in link) are required, absolute
http(s) URLs with **no default**; `astro.config.mjs` throws, naming the variable, when either is
missing. `PUBLIC_INDEXING` (`index` or `noindex`) is required the same way (see below). A static
site has no runtime, so each image is built for one environment: the Dockerfile takes all three as
build `ARG`s, CI passes `.test` values to the `marketing-build` job and the staging URLs to the
image builds, and local compose sets `*.localhost` values. Every build but production's says
`PUBLIC_INDEXING=noindex`.

## Content-Security-Policy readiness

No page may carry an inline script (ADR-0056; `check-security-headers.sh` fails the build on one).
Astro inlines a small processed script by default, so `vite.build.assetsInlineLimit: 0` is set in
`astro.config.mjs` to emit it as an external file. Do not remove it.

## Search and indexing

Spec: `docs/superpowers/specs/2026-11-22-rch-mkt-seo-infra-design.md`; ADR-0076 for Lighthouse.

- **Head.** `Layout` derives everything from the `locale` and locale-free `path` it already
  receives (`src/lib/seo.ts`, pure builders): `<link rel="canonical">` (the page's own absolute
  URL), `hreflang` alternates for `en`, `ar` and `x-default` (the English URL), Open Graph
  (`og:title`/`description`/`url`/`type`/`site_name`/`locale`/`locale:alternate`) and
  `twitter:card=summary_large_image`, the icon links and an absolute `og:image` (`<site>/og.png`,
  1200x630, with its type and an `og:image:alt` that is the brand name in the page's language; one
  card for both locales). Titles and descriptions are the page's existing strings. A new page gets all of it by passing the two props.
- **`PUBLIC_INDEXING` (dec-indexing).** Only the production marketing site is indexed. A
  `noindex` build adds `<meta name="robots" content="noindex">` to every page; `index` adds
  nothing. It is a meta tag, not an `X-Robots-Tag` header, because the image is built per
  environment already and the tag is provable against the build in CI. `robots.txt` is the same
  permissive file in every build (`Allow: /` and the sitemap): a crawler blocked there would never
  see the `noindex` and could still list the bare URL. The dashboard is `noindex` everywhere, as
  a constant in its `index.html`, with a real static `robots.txt` (the SPA fallback used to answer
  that path with the app shell).
- **Sitemap.** `src/pages/sitemap.xml.ts` lists every `.astro` page file (read with
  `import.meta.glob`; the 404 page and dynamic `[...]` routes are left out), each URL carrying the
  alternates for both languages. A new page needs no edit; its `e2e/routes.ts` entry keeps the
  "sitemap equals routes" test green.
- **JSON-LD.** The home page, in both languages, passes `structuredData` (an `Organization` and a
  `WebSite`, name and URL only) to `Layout`, which renders a
  `<script type="application/ld+json">` with every `<` escaped. It is a **data block**: a browser
  never executes it and a Content-Security-Policy never inspects it, so it needs no hash and no
  nonce, and the policy carries no allowance for it. `check-security-headers.sh` exempts exactly
  that `type` from its inline-script rule; any other inline script still fails.
- **Lighthouse.** `.lighthouserc.json` asserts per host (`assertMatrix`) and skips `is-crawlable`
  on staging, which is `noindex` by design (ADR-0076). The weekly workflow proves the `noindex`
  itself in a step before the run. Production must not skip that audit.

## Blog

Spec: `docs/superpowers/specs/2026-12-15-rch-mkt-blog-scaffold-design.md` (`rch-mkt-blog-scaffold`).
The scaffold ships no published post.

- **Content.** One Astro content collection, `blog` (`marketing/src/content.config.ts`): the glob
  loader over `src/content/blog/**/*.mdx` with its own `generateId` (the raw file path, because Astro's
  default slugifies file names and lets a frontmatter `slug` replace the id), so an entry id is
  `<locale>/<slug>`, and a schema of
  `title`, `description` (non-blank), `pubDate` and `draft` (default false). `@astrojs/mdx` is the
  only integration; `markdown.syntaxHighlight` is `false` because the highlighter writes `style=""`
  attributes that the ADR-0056 check refuses.
- **Rules (`src/lib/blog.ts`, pure).** A draft builds nothing; posts are listed newest first;
  the same slug in both language folders pairs a post with its translation, and only a *published*
  translation counts. A language's blog index is indexable only once it lists a post.
- **Pages.** `/blog/` and `/ar/blog/` (index plus an RSS autodiscovery link), `/blog/<slug>/` and
  `/ar/blog/<slug>/` (`getStaticPaths` over published posts only, so a draft is a 404), and an RSS 2.0
  feed per language served as `application/xml` by the endpoint (nginx's default `text/xml` for `.xml`).
  There is no header link until the first post. An indexable index names only the indexable
  languages as `hreflang` alternates, as the sitemap does.
- **Indexing.** `Layout` gained three optional props for a page that is not an ordinary
  two-language page: `noindex` (adds the robots meta even in an `index` build, never removes the
  build's), `translations` (the hreflang set and `og:locale:alternate` name only languages the page
  exists in; `x-default` only when English is one of them) and `switchPath`, plus a named `head`
  slot. The sitemap (`src/pages/sitemap.xml.ts`) is the one place that is not "every page file":
  it drops a language's `/blog/` while that language has no published post, adds each published
  post, and gives every blog URL only the alternates that are themselves listed.
- **Tests.** Unit tests mock `astro:content` and render pages through Astro's container (a fixture
  `.astro` file stands in for a post body; MDX itself is compiled by the real integration in
  `tests/mdx.test.ts`). The e2e (`e2e/blog.spec.ts`) proves a draft is never built and the empty
  blog is `noindex` in both `PUBLIC_INDEXING` modes; a published post is not exercised in a built site.

## Content pages: About and Subjects

Spec: `docs/superpowers/specs/2026-12-16-rch-mkt-about-curriculum-design.md`
(`rch-mkt-about-curriculum`).

- **Pages.** `/about/` and `/subjects/`, each with an `/ar/` twin: one thin page file per locale
  around `AboutPage.astro` / `SubjectsPage.astro`, which take `locale` and pass the locale-free
  `path` to `Layout`. The page is called Subjects, not Curriculum: kaleem has no fixed syllabus, each
  teacher builds their own courses. The Subjects page has one `<section id="<slug>">` per subject
  (`quran`, `tafsir`, `arabic`, from `src/lib/subjects.ts`, the backend seed's order).
- **Copy lives in the catalogues** (`about.*`, `subjects.*`, `shell.nav.*` in `en.ts` / `ar.ts`),
  with lists as objects of fixed keys so the key-parity test covers them. The Subjects list is
  written, not fetched (the site makes no API calls), so **a subject added later in the admin needs
  a `SUBJECT_SLUGS` entry and `subjects.items.<slug>` in both catalogues**. The Arabic is a draft
  until `hg-arabic-review`.
- **What the copy may claim** is the "What the copy may claim" table in the spec: shipped
  behaviour only (`rch-d-claims-proof`). `tests/claims.test.ts` refuses any digit and the words
  group, trial, certificate, ijazah and guarantee (and their Arabic drafts) anywhere in the two
  blocks. A unit that ships one of those widens the spec table and that list together. The
  teacher's after-lesson report is deliberately not mentioned until teachers can write one
  (`asm-teacher-report-ui`).
- **Header navigation.** `Layout.astro` has one `NAV` array (`{ path, key }`) rendered as a
  `<nav aria-label>` named from `shell.nav.label`; the link to the current page carries
  `aria-current="page"` (and an underline, so the state is not colour alone). A page unit adds one
  line to `NAV` and one string per catalogue. There is a single nav; do not add a second.
- **JSON-LD** (`src/lib/seo.ts`): `aboutStructuredData` (an `Organization` with an `@id`, and an
  `AboutPage` pointing at it) and `subjectsStructuredData` (the same `Organization` and one `Course`
  per subject, `url` = the page's canonical URL plus `#<slug>`, `provider` = the organization). Name
  and description are the strings the page shows, so a copy edit changes both; no offer, price,
  instance, level or teaching language. `homeStructuredData` is unchanged. Rendered as a data block
  through `Layout`'s `structuredData` prop, so the CSP needs no allowance.
- **Register link.** Both pages end with a link to `appUrl("/register")`.
- **Tests.** `claims`, `seo`, `layout`, `about`, `subjects` unit tests (through Astro's container,
  including that each `Course` name and description equals the visible `h2` and summary), and
  `e2e/about-subjects.spec.ts`. The four routes are in `e2e/routes.ts`, so lang/dir, axe with
  contrast, reflow at 320/360/430, the link crawl, the head set and the sitemap equality run on them.

## Pricing

Spec: `docs/superpowers/specs/2026-12-16-rch-mkt-pricing-design.md` (`rch-mkt-pricing`); ADR-0077.

- **Source.** `marketing/src/data/pricing.ts` is the only place a price, currency, monthly lesson
  quota, lesson length or cancellation notice lives. It is a hand-kept mirror of Stripe's Price, the
  `SubscriptionPlan` row and two `scheduling` constants; nothing compares them automatically. The
  page makes no API call (`plans/` stays behind login).
- **Status gate.** `status: "placeholder"` (the shipped state: every amount is a placeholder
  copying the backend dev fixture) shows a `role="note"` notice, adds the robots meta in every build,
  leaves both pricing URLs out of the sitemap and emits no `Offer` JSON-LD. `final` removes all four.
  Going final is three edits plus the `lb-dec-tax` wording (marketing `CLAUDE.md`, "Pricing").
- **Pages.** `/pricing/` and `/ar/pricing/`: thin page files over `src/components/PricingPage.astro`,
  which takes the data as a prop so the final state is unit-testable. Two plan cards (Individual and
  Family: one price per family account, lessons per child), a "Get started" link to the app's
  `/register`, and the list of built rules. "Pricing" is the last entry in the header `NAV` array, after About, Subjects and Teachers.
- **Formatting.** `src/lib/pricing.ts` (pure, no `import.meta.env`, so `e2e/` imports it):
  `formatPrice` divides by the currency's own ISO exponent and throws on a currency `Intl` does not
  know; `fill` formats every `{count}`, `{minutes}` and `{hours}` with `Intl.NumberFormat` and throws
  on a missing value; `pluralForm` picks one of the six CLDR categories, which both catalogues carry.
  One currency per plan in every language, because checkout charges one Price.
- **Tests.** Unit tests render the real component for both locales and both states. The e2e computes
  the expected text in Node (the build's own ICU), never in-page. The final state is unit-tested only.

## Teachers

Spec: `docs/superpowers/specs/2026-12-22-rch-mkt-teachers-design.md` (`rch-mkt-teachers`).

- **Pages.** `/teachers/` and `/ar/teachers/`: thin page files over `src/components/TeachersPage.astro`.
  An intro and five sections: how teachers are chosen (an ordered list), how a family is matched, once
  lessons begin, why there are no names, and Teach with kaleem (a link to the app's `/apply`), then a
  "Create an account" link to `/register`. The header `NAV` order is About, Subjects, Teachers, Pricing.
  Static: no script, no image and no JSON-LD, because the page describes no person. The `h1` uses the
  display face in English only.
- **What the copy may claim** is the claims table in the spec: shipped behaviour only
  (`rch-d-claims-proof`). `tests/claims.test.ts` refuses, in the `teachers` block, the words refused
  elsewhere plus words that claim something about a person which the product does not check or record
  (expert, experience, qualified, certified, verified, vetted, interview, background, trained, best,
  and their Arabic drafts, compared without vowel marks). The copy in the `teachers` block of
  `en.ts`/`ar.ts` states how applications, approval, matching, ratings, absence reports and the
  parent's read of messages behave, so the unit that changes one of those updates the copy. The Arabic
  is a draft until `hg-arabic-review`.
- **It names nobody** (`rch-d-teachers-page`: opt-in, with a fallback page). No teacher has agreed to
  appear, so there is no entry format, component or data file. The first teacher who agrees is a unit
  with its own spec, which starts from these rules:
  - Written consent comes first and names each item shown (name, photo, words, language).
  - The consent record is kept by the owner outside every repository. The meta repo is public and git
    history keeps what a later commit removes, so that unit also decides where the entry itself lives
    so that a withdrawal can be honoured.
  - Nothing is copied from the product (profile photo, application, ratings): it was given for another
    purpose.
  - Withdrawal means the entry comes off the site at the next deploy.
  - A photo needs alt text in both languages, and the "no names" section is rewritten. The tests that
    hold the page to no image change with it.
- **Tests.** `tests/teachers.test.ts` and `claims`, `layout`, `endpoints` unit tests, and
  `e2e/teachers.spec.ts` (the header link, the two links into the app, no image in `<main>`). Both
  routes are in `e2e/routes.ts`, so lang/dir, axe with contrast, reflow at 320/360/430, the link crawl,
  the head set and the sitemap equality run on them.
