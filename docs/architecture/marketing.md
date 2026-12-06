# Marketing site architecture

The public site (`marketing/`, Astro, static). It makes no API calls and holds no state of its
own. Spec: `docs/superpowers/specs/2026-11-22-rch-mkt-foundation-design.md`.

## Locales

- English at `/`, Arabic at `/ar/` (RTL). One page file per locale per page, each a thin wrapper
  around a shared component that takes a `locale` prop. The page's locale-free `path` goes to
  `Layout`, which builds the language switch from it.
- `Layout.astro` takes a required `locale` and writes `<html lang dir>` from it, plus a header:
  the `kaleem` wordmark, the language switch (it names the other language in itself, and carries
  that language's `lang`/`hreflang`) and a Sign in link to `PUBLIC_APP_URL` + `/login`.
- Strings live in `src/i18n/en.ts` and `ar.ts`; `ar.ts` is typed `satisfies` the English shape, so
  a missing key fails `astro check`. The brand is the Latin wordmark in both locales.
- Arabic text uses IBM Plex Sans Arabic (`@fontsource`, 400 and 600), applied only under
  `[dir="rtl"]`. The faces are unicode-range subset, so the English home downloads none.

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
  `twitter:card=summary`. Titles and descriptions are the page's existing strings; there is no
  `og:image` until brand assets ship (ADR-0043). A new page gets all of it by passing the two props.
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
