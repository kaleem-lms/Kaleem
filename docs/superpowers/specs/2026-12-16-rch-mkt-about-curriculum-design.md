---
name: rch-mkt-about-curriculum
phase: v1 (Phase E, stream mkt)
modules: [marketing]
status: draft
created: 2026-12-16
closed: null
---

## Goal

Give the marketing site two content pages in both languages: an **About** page (what kaleem is,
who it is for, how lessons work, what a parent sees) and a **Subjects** page (Quran, Tafsir and
the Arabic language, one section each), with JSON-LD that describes exactly what the page shows.
Every sentence states something the product does today. All copy lives in the string catalogues,
so the owner's edits touch copy only.

The programme calls this the "curriculum" page. Its URL and heading say **Subjects**. kaleem has
no fixed syllabus: each teacher builds their own courses (`curriculum.Course` is owned by one
teacher, dec-cur-ownership), and "curriculum" would promise one.

Decisions cited:
- `rch-d-claims-proof`: **shipped behaviour only**. The owner's 2026-12-16 instruction for
  `hg-marketing-content` settles it: no invented testimonials, statistics, student counts, teacher
  credentials, partnerships or outcome claims, and no quoted sacred text.
- `hg-marketing-content`: the conductor drafts the copy in English and Arabic from
  `docs/brand/brief.md` (approved) and the brand direction `d2-reed`
  (`docs/brand/directions/SELECTED.md`). **The owner edits and approves the copy before this unit
  lands.** It does not block the build.
- `hg-arabic-review`: deferred to the final pass by the owner's standing decision. It is recorded
  here as owed (the Arabic copy and the subject names).
- `dec-indexing`, `dec-marketing-site-start`, `D-trl-exists` (no trial lesson, so no trial is
  offered). No ADR (`needs_adr: none`).

## State at `origin/main` (marketing `5995704`, meta `1ab9853`)

- Pages: `/`, `/ar/` (`HomePage.astro`) and the blog indexes. One thin page file per locale wraps
  a shared component that takes `locale` and passes the locale-free `path` to `Layout`.
- `Layout.astro` derives canonical, `hreflang`, Open Graph and the language switch from `locale`
  and `path`. It renders `structuredData` as a JSON-LD data block. The header holds only the brand
  mark, the language switch and Sign in. **There is no site navigation.**
- `src/lib/seo.ts` has `homeStructuredData(site)`: an `Organization` and a `WebSite`, with name
  and URL only.
- The sitemap lists every `.astro` page file. `e2e/routes.ts` drives lang/dir, one `h1`, axe with
  contrast, reflow at 320/360/430, the link crawl, the head checks and the sitemap equality.
- The coverage floor is 100/100/100 over `src/**/*.{ts,astro}`.
- The backend seeds three subjects (`curriculum/migrations/0002_seed_subjects.py`): slugs
  `quran`, `tafsir` and `arabic`, which the dashboard shows in Arabic as القرآن, التفسير and
  اللغة العربية (`curriculum/locale/ar/.../django.po`).

## What the copy may claim

The implementer writes copy from these rows only. A sentence that needs a row not in this table is
left out. A guard test (Test plan) refuses digits and the banned topics below in the two blocks.

| Claim | Grounded in (backend/dashboard `origin/main`) |
| --- | --- |
| kaleem teaches Quran, Tafsir and the Arabic language to people who do not speak Arabic | seeded subjects; brief "Who this is for" |
| Lessons are live, one to one, with a teacher, in the browser | `scheduling.Session`, `Room`, `rooms.is_participant` (teacher and student only); dashboard `_call` routes |
| A student has a regular weekly lesson time | `scheduling.RecurringSlot` |
| A student is matched to a teacher who teaches the subject, at times the student is available | `scheduling.MatchRequest`, `WeeklyAvailability`, matching |
| A family may ask for a male or a female teacher | `scheduling/matching.py` `gender_allows` |
| A parent creates and manages accounts for their children | `identity.ParentStudent`; `/family` |
| A parent sees their child's lesson times; lessons are between the teacher and the student | `rooms.is_participant` (a parent may see the schedule, not enter the room) |
| Teachers build courses and set lessons, and the student marks them done | `curriculum.Course`, `LessonAssignment`; course builder and completion e2e |
| Students and their teacher can message each other | `messaging` direct messages |
| Plans are monthly, with a set number of lessons each month (no amounts) | `billing.SubscriptionPlan.sessions_per_cycle` |
| The site and the app work in English and Arabic, right to left in Arabic | dashboard and marketing locales |
| **Gated:** after a lesson the teacher writes a short report (what was covered, homework, the plan for next time) that the student and parent can read | `assessment.SessionReport`, report views. Teachers can write one only once `asm-teacher-report-ui` is on `main`. **Included only if it is on dashboard `main` when this unit merges `origin/main` before hand-back.** |

**Not claimed:** group lessons (none ship: an assignment is one teacher and one student), a free
or trial lesson (`D-trl-exists`), ratings (`asm-ratings` is not on `main`), how teachers are
chosen or qualified (`rch-mkt-teachers` owns it), certificates or ijazah, levels, outcomes, prices,
numbers of any kind, and the language lessons are taught in.

The existing home `description` (`src/i18n/en.ts`, "one-to-one and group classes") claims group
lessons. That belongs to `rch-mkt-home`, which is rewriting the home copy in parallel. The
conductor passes it on; this unit does not edit it (D10).

## User flow

1. A visitor on any page sees two new header links, **About** and **Subjects** (Arabic drafts
   "من نحن" and "المواد"), in a `<nav>` named "Main". The link to the current page carries
   `aria-current="page"`.
2. `/about/` (`/ar/about/`): one `h1`, an intro, then sections "Who it is for", "How it works" (an
   ordered list of the steps above), "For parents" and "In English and Arabic", ending with a
   **Create an account** link to the app's `/register`.
3. `/subjects/` (`/ar/subjects/`): one `h1` and an intro, then one section per subject in seed
   order, each with an `h2` (the subject's name) and `id` equal to its slug (`#quran`, `#tafsir`,
   `#arabic`), a one-line summary and a short paragraph on what lessons in that subject can work
   on. Then "How lessons run" (one to one, weekly time, monthly plan, teacher-set lessons) and the
   same register link.
4. The language switch on each page goes to the same page in the other language.

No error, loading or empty state: the pages are static.

## Data model delta

None. Static pages; no backend change. Subjects are written into the catalogue, not fetched (the
site makes no API calls). A fourth subject added in the admin needs a copy edit here; that is
accepted and noted in the architecture doc.

Personal data (ADR-0023): none. No form, cookie, third-party resource or API call.

## API delta

None. New static outputs: `/about/`, `/ar/about/`, `/subjects/`, `/ar/subjects/`. They fall in
nginx's existing `location ~ /$` block, which carries the security headers.

## Frontend

Marketing only.

- **Strings** (`src/i18n/en.ts`, `ar.ts`): `shell.nav` (`label`, `about`, `subjects`); `about`
  (`title`, `description`, `heading`, `intro`, the section headings and paragraphs, `steps` as
  keyed strings, `cta`); `subjects` (`title`, `description`, `heading`, `intro`, `items.<slug>` with
  `name`, `summary`, `body`, the "How lessons run" heading and paragraphs, `cta`). Lists are
  objects with fixed keys, not arrays, so the existing key-parity test covers them. Arabic is a
  draft until `hg-arabic-review`; Arabic subject names match the dashboard's.
- **`src/lib/subjects.ts`**: `SUBJECT_SLUGS = ["quran", "tafsir", "arabic"] as const`, the seed's
  slugs, in seed order.
- **`src/lib/seo.ts`**, pure builders beside `homeStructuredData` (unchanged):
  - `aboutStructuredData(site, locale, { name, description })`: an `Organization`
    (`@id` `<site>/#organization`, `name`, `url`) and an `AboutPage` (`url` = the page's
    canonical URL, `name`, `description`, `inLanguage` = locale, `about` = the organization's `@id`).
  - `subjectsStructuredData(site, locale, subjects)`: the same `Organization` and one `Course` per
    subject (`name`, `description` = its summary, `url` = canonical `#<slug>`,
    `provider` = the organization's `@id`). No offers, prices, instances, levels or teaching
    language. Values come from the same catalogue strings the page shows, so the data matches the
    visible text. Rich-result eligibility is not a goal.
- **Components** `AboutPage.astro` and `SubjectsPage.astro` (`locale` prop); **pages**
  `pages/about.astro`, `pages/ar/about.astro`, `pages/subjects.astro`, `pages/ar/subjects.astro`.
- **`Layout.astro`**: a `<nav aria-label>` in the header, built from one `NAV` array of
  `{ path, key }`, so a later unit adds a link with one line. `aria-current="page"` when the
  page's `path` equals the link's. Same link shape as the header's existing links (`min-h-10`, a
  visible focus ring), so targets stay at least 24px. If `rch-mkt-home` or `rch-mkt-pricing` lands
  a nav first, this unit adds its two entries to that nav at the pre-hand-back merge instead.
- Register link: `appUrl("/register")` (`src/lib/urls.ts`), never a hardcoded URL.
- WCAG 2.2 AA and RTL: logical properties only, tokens only (no literal colours), headings in
  order, the steps as `<ol>`, text at the body size with the page max width the blog uses.

## Module boundaries

Marketing only. Shared files touched, each additively: `Layout.astro` (the nav), `en.ts`/`ar.ts`
(new top-level blocks plus `shell.nav`), `src/lib/seo.ts` (two new functions), `e2e/routes.ts`
(four entries). No backend, dashboard, infra, nginx or dependency change.

## Out of scope

- Home, pricing, teachers and legal pages (their own units), a footer, and any link to the blog.
- A page per subject, levels, sample lessons, teacher profiles, testimonials, FAQs.
- Adding the two URLs to `.lighthouserc.json` (the nightly per-URL Lighthouse list stays as is).
- Fetching subjects from the API.

## Test plan

Unit (vitest, `tests/`, through Astro's container):
- `seo.test.ts`: both builders: the exact `@type` list; absolute per-locale URLs (`/ar/about/`,
  `/subjects/#tafsir`); `provider`/`about` point at the organization `@id`; `inLanguage`; no keys
  beyond those listed (no `offers`, no numbers).
- `about.test.ts`, `subjects.test.ts`, per locale: `<html lang dir>`; one `h1`; title and
  description from the catalogue; every string of the page's block appears; the three section
  `id`s in seed order with each `h2` equal to the subject name; the register link's `href` is
  `https://app.kaleem.test/register`; the language switch targets the twin page; exactly one
  JSON-LD block whose `Course` names and descriptions equal the visible `h2` and summary text.
- `layout.test.ts`: the nav's accessible name per locale; both links locale-prefixed;
  `aria-current="page"` on exactly the active link, and on none on the home page.
- `claims.test.ts`: in both locales' `about` and `subjects` blocks, no ASCII or Arabic-Indic
  digit, and none of: group, trial, certificate, ijazah, guarantee (English, plus their Arabic
  drafts: جماعي, تجريبي, شهادة, إجازة, ضمان). A mutation adding "group classes"
  turns it red.
- `i18n.test.ts` (unchanged) covers key parity and blank strings for the new keys.

e2e (Playwright on the built site):
- `e2e/routes.ts` gains the four routes, so lang/dir, one `h1`, axe with contrast, reflow at
  320/360/430, the link crawl (the nav makes the pages reachable from `/`), the head checks and
  the sitemap equality run on them.
- `e2e/about-subjects.spec.ts`: (1) per locale, the header nav from `/` reaches About and
  Subjects, and the current link has `aria-current="page"`; (2) per locale, `/subjects/` has one
  JSON-LD block with three `Course` nodes whose URL fragments are element ids on the page and
  whose names equal those sections' `h2` text, and `/about/` has an `AboutPage` whose `url` equals
  the canonical link; (3) the register link targets `PUBLIC_APP_URL` + `/register`.
- Budget: about 20 s added across both indexing runs.

**Owed and not covered:** the Arabic wording and religious terms (`hg-arabic-review`); the
owner's copy approval (`hg-marketing-content`, before landing); the dark theme (the site cannot
reach it); Safari and iOS (no Apple device in this project); how search engines read the data.

## Open questions

None. Copy is drafted to the claims table and approved by the owner before landing.
