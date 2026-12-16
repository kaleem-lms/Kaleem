---
spec: docs/superpowers/specs/2026-12-16-rch-mkt-home-design.md
status: approved
---

Worktrees: marketing `/home/abdulkhalek/Projects/kaleem-worktrees/marketing-rch-mkt-home`
(branch `feat/rch-mkt-home` off marketing `origin/main`, runbook section 1, then
`pnpm install --frozen-lockfile`); meta `/home/abdulkhalek/Projects/kaleem-worktrees/meta-rch-mkt-home`.
Gates only through `_tools/marketing-gate.sh` (TDD loop: `marketing-gate.sh <WT> -- tests/home.test.ts`;
full: `marketing-gate.sh <WT> <MW>`). No migrations, no dependency change, no floor edit
(100/100/100 stays; every new branch is covered by rendering both locales).

## Steps

1. [ ] **Red: unit tests.** Extend `tests/home.test.ts` (both locales, strings read from `en`/`ar`,
   never literals):
   - `renders every home string`: walk the `home` block and assert each leaf is in the HTML
     (HTML-escaped as Astro escapes it); the `h1` lockup assertion stays as is.
   - `links Get started to the dashboard's /register, twice`: two `href="https://app.kaleem.test/register"`.
   - `links the teacher band to /apply` and `See how it works to #how`, with `id="how"` present.
   - `renders one closed <details> per FAQ key`: count of `<details` equals the number of
     `home.faq` keys; no `<details open`; each has a `<summary>`.
   - `renders the steps as an ordered list` with one `<li>` per `home.steps` key.
   - `uses the display face for English headings only`: `font-display` on `h2` in `en`, absent in `ar`.
   - `home copy carries no numerals`: no `[0-9٠-٩۰-۹]` in any `home` leaf, either catalogue.
   - `description claims no group lessons`: `home.description` does not match `/group|جماع/i`.
   Run the TDD loop; all new tests red (vitest does not type-check, so missing keys fail as
   assertions).
2. [ ] **Catalogues.** Rewrite the `home` block of `src/i18n/en.ts` with named keys:
   `title, description, eyebrow, headline, lead, ctaPrimary, ctaSecondary,
   how.{heading, steps.{account, tell, match, meet}}, parents.{heading, body, room},
   faq.{heading, arabic, gender, sitIn, cancel, missed, install}` (each FAQ key `{q, a}`),
   `teach.{heading, body, link}, closing.{body}` — text from the spec's draft copy and claims
   table only. Drop `tagline` (replaced by `headline`). Mirror in `ar.ts` as drafts with the
   `hg-arabic-review` comment kept. `pnpm check` (inside the gate) proves the shapes match.
   Touch no other block.
3. [ ] **Green: `HomePage.astro`.** Six sections in `<main>`: hero (`h1` lockup unchanged,
   eyebrow, headline as the lead `<p>`, CTAs), `section#how` with `<ol>`, parents, `section#faq`
   with `<details>`/`<summary>`, teach band, closing CTA. `FAQ_ORDER`/`STEP_ORDER` as `as const`
   arrays typed `(keyof Messages["home"]["faq"])[]` etc. One `const REGISTER = appUrl("/register")`
   and one `APPLY = appUrl("/apply")`. Token utilities only (`bg-primary text-primary-foreground`,
   `border-border`, `text-muted-foreground`, `bg-card`), `min-h-11`, focus ring as `Layout`'s
   `linkShape`, logical spacing, `font-display` behind `locale === "en"`. No `style=`, no
   `<script>`. Run the TDD loop until green.
4. [ ] **e2e: `e2e/home.spec.ts`** (new file; `routes.ts` untouched). For `/` and `/ar/`:
   - guard test: `process.env.PUBLIC_APP_URL` is set;
   - CTAs: the first link named `ctaPrimary` has `href` `${new URL(PUBLIC_APP_URL).origin}/register`
     and a bounding box ≥ 44px tall; clicking `ctaSecondary` ends on `#how` and `:target` resolves to
     `how` (null before the click), then the How it works heading is in the viewport;
   - FAQ keyboard: focus `body`, press Tab up to 40 times collecting `document.activeElement`
     until every `summary` has been focused (fail naming the unreached one); on the first summary
     press Enter → its `details` has `open` and the answer is visible; press Space → closed;
   - axe with all `details` opened (set `open` via the summaries, by clicking), the same
     `AXE_TAGS` as `site.spec.ts`, asserting `color-contrast` ran and no violations.
   Names are taken from `src/i18n` imports, not literals.
5. [ ] **Mutation checks** (revert each after seeing red; record the failure line):
   CTA href → `appUrl("/login")` (unit + e2e red); FAQ `<details>` → `<div>` (unit + e2e red);
   `tabindex="-1"` on one summary (e2e keyboard red); a digit in one `ar` answer (unit red).
6. [ ] **Full gate**: `marketing-gate.sh <WT> <MW>` (check, coverage at the 100 floor, build,
   nginx and security-header checks, e2e for `index` and `noindex`). Commit in marketing:
   `feat(marketing): home page with how it works, parents and FAQ`.
7. [ ] **Meta docs** (meta worktree, explicit paths): `docs/architecture/marketing.md` gains a
   "Home page" paragraph (sections, the claims rule, the CTA targets); `ISSUES.md` one line:
   "rch-mkt-home: add the lesson-report line to the home page once asm-teacher-report-ui ships";
   the CLAUDE.md D3 row `marketing — home (rch-mkt-home)` via `_tools/add-d3-row.py`, stating
   covered/not covered as in the spec. Commit `docs: rch-mkt-home architecture, issue and D3 row`.
8. [ ] **Hand-back.** `git -C <WT> fetch origin main && git -C <WT> merge --no-edit origin/main`
   (never rebase; resolve catalogue conflicts by keeping both blocks), re-run the full gate,
   `gitleaks-range.sh <WT> origin/main..HEAD`, the floor grep, tree clean; hand-back block per
   runbook section 3. The conductor shows the owner the copy (`hg-marketing-content`) before landing.

## Risks

- **Parallel catalogue edits** (`rch-mkt-pricing`, `rch-mkt-about-curriculum` add their own
  blocks to `en.ts`/`ar.ts`): conflicts are textual and adjacent; resolve by keeping every block.
  Only `home` is ours.
- **Copy changes after review** break nothing: tests read the catalogues. The numerals guard will
  refuse a number the owner adds; that is intended (a number needs a claims-table row and a
  source), and the guard's message says so.
- **Lighthouse floors** on the staging home (performance 0.95, accessibility 1.0, nightly): no
  images, no JS and no new font files are added; if performance drops, the cause is layout size,
  checked with a local `pnpm preview` before hand-back.
- **Arabic display face gap** (Fraunces has no Arabic): headings in Arabic use the Arabic face,
  asserted by a unit test.
- **A claim goes stale** (for example the 24-hour window changes): the claims table names the
  source; the scheduling constant's owner updates the copy. Noted in `docs/architecture/marketing.md`.

## Verification

Each step's TDD loop red then green; step 5's mutation checks red with the fix reverted; step 6's
full gate green; CI's marketing-build job (unit, build, security headers, both e2e builds) is the
authority. D9 staging check after deploy (dec-d9-substitute): an agent Playwright pass over
`staging.kaleem.academy/` and `/ar/` at 320px and 1280px, the CTA leading to the staging
dashboard's `/register`, the FAQ by keyboard.
