---
name: rch-mkt-home
phase: v1 (Phase E, stream mkt)
modules: [marketing]
status: approved
created: 2026-12-16
closed: null
---

## Goal

Replace the marketing home page's placeholder (the lockup and one tagline) with a real home page
at `/` and `/ar/`: a hero with the primary call to action, how kaleem works, what a parent can and
cannot do, a keyboard-operable FAQ, a short band for teachers and a closing call to action. Every
claim on the page maps to behaviour that has shipped (table below); nothing is aspirational.

Built from the design-sync mock (`dashboard` commit `c5f3447`, `.design-sync/marketing/Homepage.html`,
kept as a backup by base-02) for structure only. The mock's copy is **not** reused where it is
untrue: it says parents can sit in on lessons (they cannot), offers a free trial (dropped), and
shows invented statistics and a price.

Decisions cited:
- `rch-d-claims-proof`: applied as **shipped behaviour only**, which is what the owner's
  2026-12-16 copy instruction (`hg-marketing-content`) requires: no testimonials, statistics,
  counts, credentials, partnerships, outcome claims or sacred text.
- `rch-d-cta-trial`: `D-trl-exists` dropped trials, so the spec applies the only remaining
  option that matches the built product: **"Get started"**, linking to the dashboard's
  `/register`. The owner confirmed this on 2026-12-16 when approving the spec. The link target is in one place.
- `dec-indexing` unchanged. No ADR (`needs_adr: none`).

Human gates: `hg-marketing-content` (the owner edits and approves the copy before landing; the
conductor drafts it in the catalogues and shows it) and `hg-arabic-review` (deferred to the final
pass by the owner's standing decision; recorded here as owed).

## State at `origin/main` (marketing `5995704`, meta `1ab9853`)

- `src/components/HomePage.astro` renders `<main>` with one section: an `h1` holding the locale's
  `BrandMark` lockup and `home.tagline`. `pages/index.astro` and `pages/ar/index.astro` are thin
  wrappers passing `locale`.
- `src/i18n/en.ts` holds `home.{title,description,tagline}`; `ar.ts` `satisfies Messages`, so a
  missing Arabic key fails `pnpm check`. `home.description` claims "one-to-one **and group**
  classes"; scheduling has no group lessons (only group chats), so this unit corrects it.
- `Layout.astro` owns the header (home mark, language switch, Sign in → `appUrl("/login")`).
  `src/lib/urls.ts` `appUrl()` builds dashboard URLs from `PUBLIC_APP_URL`.
- `tests/home.test.ts` and `e2e/brand.spec.ts` pin the `h1` to the lockup, named by the brand
  name. This unit keeps that: the `h1` stays the lockup and the headline is the lead paragraph
  under it, so the brand units' contract is untouched.
- `e2e/site.spec.ts` already runs lang/dir, one `h1`, axe (contrast must run), reflow at
  320/360/430 and the link crawl on `/` and `/ar/` (`e2e/routes.ts`). No routes are added.
- CI's security-header check refuses inline `<script>` (JSON-LD excepted), `<style>`, `style=""`
  and `on*=` in the built HTML, so the FAQ uses native `<details>`/`<summary>` and no script.
- Marketing has no dark theme reachable; the light theme is the only one scanned.

## Claims and their grounding

Only these claims appear. A copy edit that adds a claim must add a row here first.

| Claim on the page | Shipped behaviour |
| --- | --- |
| Subjects are Quran, Tafsir and Arabic | `backend kaleem/curriculum/migrations/0002_seed_subjects.py` |
| Live one-to-one lessons with a teacher, over video | `scheduling/rooms.py` `is_participant`: the teacher and the one student; WebRTC call (C3) |
| In the web browser, nothing to install | dashboard `_call` routes; no native app exists. (No browser list is claimed: Safari/iOS is unverified.) |
| Matched on subject, the hours you are free, and an optional preferred teacher gender | `scheduling/matching.py` `eligible_teacher_ids`, `_passes_hard_filters`; `identity` `teacher_gender_preference` |
| Teachers apply and are approved by staff before they are offered students | dashboard `/apply`, staff applications and teacher onboarding; matching requires `in_pool` |
| A regular weekly time | scheduling weekly time claim and the nightly session generator |
| Cancel 24 hours or more ahead and the lesson goes back to your allowance, and can be rebooked | `scheduling/booking.py` `CANCELLATION_NOTICE`, rebook (`sched-reschedule`) |
| If the teacher misses a lesson, report it; staff review it and the lesson is credited back or rebooked | `scheduling/models.py` `Remedy`, absence reports (`sched-teacher-no-show`) |
| A parent creates the account, adds children, books and sees the schedule for them | dashboard `/family`, booking for a child (`seed_e2e_family_booking` flows) |
| A parent can read their child's messages with the teacher until the child is 18 (limit added 2026-12-22; owner approved the wording), but cannot send in that chat | `messaging/policy.py` `is_minor`; messaging read-only parent view (`ChatThread`, no composer) |
| A parent does not enter the lesson | `scheduling/rooms.py` `is_participant` (parents excluded, Decision 3) |
| A monthly subscription gives a set number of lessons each billing month | `scheduling/services.py` `get_quota` over `billing` `get_session_allowance` |
| The site and the dashboard work in English and Arabic | marketing `/ar/`, dashboard `ar` locale |

**Not claimed, because not shipped:** group lessons, lesson reports written by teachers (the read
views shipped; the teacher form `asm-teacher-report-ui` has not), ratings (`asm-ratings`), a free
trial, changing teacher on request (staff can move a student, but the site names no way to ask),
any price, any number. A follow-up adds the reports line when the form ships (`ISSUES.md`).

## User flow

Visitor on `/` (or `/ar/`, mirrored, right to left):

1. **Hero.** `h1` lockup; an eyebrow "Quran · Tafsir · Arabic"; the headline; one lead sentence;
   **Get started** (primary, `appUrl("/register")`) and **See how it works** (secondary, `#how`).
2. **How it works** (`#how`, `h2`): an ordered list of four steps: create an account for yourself
   or your child; tell us the subjects and the hours you are free; we match a teacher; meet at
   the same time each week on a video call in the browser.
3. **For parents** (`h2`): what a parent can do (add children, book and see their schedule, read
   their messages with the teacher), and plainly that the lesson room is only the student and the
   teacher.
4. **Questions** (`#faq`, `h2`): six `<details>` items, closed by default: Does my child need
   Arabic? Can I choose a male or female teacher? Can I sit in on a lesson? What if we cannot make
   a lesson? What if the teacher misses a lesson? Do I need to install anything? Each opens with
   Enter or Space on its `<summary>`, and Tab reaches every `<summary>`.
5. **Teach with kaleem** (`h2`): one sentence and a link to `appUrl("/apply")`.
6. **Closing call to action**: one sentence and **Get started** again.

No error states: the page is static. With JavaScript off, everything works (no script is added).

### Draft English copy (owner edits in `src/i18n/en.ts`; Arabic drafted in `ar.ts`)

- Eyebrow: "Quran · Tafsir · Arabic". Headline: "A real teacher, at the same time every week."
  Lead: "Live one-to-one lessons in the Islamic sciences for people who do not speak Arabic, on a
  video call in your browser."
- Steps: "Create an account, for yourself or for your child." / "Tell us the subjects and the
  hours you are free, and whether you would like a male or female teacher." / "We match you with
  a teacher our team has approved." / "Meet at the same time each week. A monthly subscription
  gives a set number of lessons."
- Parents: "You create the account and add your children. You book their lessons, see their
  schedule and can read their messages with the teacher. The lesson itself is just your child and
  the teacher."
- FAQ answers follow the claims table, one or two sentences each; "Can I sit in on a lesson?"
  answers "No. Only your child and the teacher join the lesson. You can see the schedule and read
  their messages with the teacher."
- Description (meta): "Live one-to-one lessons in Quran, Tafsir and Arabic for non-Arabic
  speakers, with a teacher matched to your subjects and your hours."

## Data model delta / API delta

None. Static pages only; no backend, no new cookie, no personal data (ADR-0023: none collected,
none stored, none shown).

## Frontend

Marketing site, not the dashboard. Files:

- `src/components/HomePage.astro`: the six sections. The section order and the FAQ order are
  `as const` key lists in the component, typed against the catalogue, so a key the catalogue
  lacks fails `pnpm check`. Headings use `font-display` only for LTR; Arabic headings keep the
  Arabic face (Fraunces has no Arabic). Token utilities only; responsive layout with Tailwind
  breakpoints; logical properties (`ps-`/`pe-`, `text-start`) for RTL.
- `src/i18n/en.ts`, `ar.ts`: the `home` block only (named keys, no arrays, so `MessageKey` stays
  valid). Other blocks are untouched, so parallel units' edits to other blocks merge cleanly.
- `src/lib/urls.ts`: unchanged; the two CTA targets are `appUrl("/register")` and
  `appUrl("/apply")`, named once in the component.
- Calls to action are links styled as buttons, at least 44px tall, with a visible focus ring.

## Module boundaries

`marketing` only. No shared file beyond the two catalogues' `home` block. `Layout.astro`,
`e2e/routes.ts` and the header are not edited.

## Out of scope

Header navigation links, a footer, the pricing, about and curriculum pages (their own units), a
link to `/pricing/` (added by whichever unit lands second, so the link crawl never meets a 404),
FAQ JSON-LD, images or illustrations, a dark theme, any new JavaScript.

## Test plan

Unit (`tests/home.test.ts`, rendered through Astro's container, both locales; assertions read
strings from the catalogues, never literals, so copy edits do not break tests):
- every `home` string appears in the rendered page; the `h1` is still the lockup;
- the primary CTA (twice) links to `https://app.kaleem.test/register`, the teacher link to
  `/apply`, the secondary CTA to `#how`, and `id="how"` exists;
- the FAQ renders one `<details>` with a `<summary>` per FAQ key, none `open`;
- the How-it-works steps render as an `<ol>` (numbers come from the list, not the copy);
- Arabic headings carry no `font-display` class; English ones do;
- the `home` catalogue in both locales contains no digit (ASCII or Arabic-Indic): a guard against
  invented statistics or prices slipping in during copy edits;
- `home.description` does not mention group lessons (`/group|جماع/i`).

e2e (`e2e/home.spec.ts`, Chromium, built site, both locales; D3 row: "CTAs, FAQ keyboard and axe
in both locales"):
1. **CTAs:** the primary link's `href` is `${PUBLIC_APP_URL}/register` (not followed: the app
   is not served here), its box is at least 44px tall; activating **See how it works** moves to
   `#how`, and the browser's `:target` is that section (null before the click: the heading is already on screen at the default viewport, so its position proves nothing). A guard test fails if
   `PUBLIC_APP_URL` is unset (as `brand.spec.ts` does for the site URL).
2. **FAQ keyboard:** from the page top, Tab reaches each `<summary>` within a bounded number of
   presses; Enter opens it (answer visible, `open` set), Space closes it.
3. **axe with every FAQ item open**, WCAG 2.2 A/AA tags, asserting `color-contrast` ran.
Closed-state axe, reflow, lang/dir and the link crawl are already covered by `site.spec.ts`.
Budget: under 15 s added to the marketing e2e step.

Mutation checks (each must turn its test red): the CTA pointed at `/login`; the FAQ built from
`<div>`s instead of `<details>`; a summary given `tabindex="-1"`; a digit added to an answer.

**Not covered:** the Arabic wording (`hg-arabic-review`), Safari/iOS (no Apple device), the
dashboard's `/register` itself (dashboard e2e), the dark theme (unreachable), and how a search
engine shows the page.

## Open questions

None blocking. The owner confirms `rch-d-cta-trial` ("Get started" → `/register`) and edits the
copy when approving.
