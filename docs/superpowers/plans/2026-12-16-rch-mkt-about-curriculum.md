---
spec: docs/superpowers/specs/2026-12-16-rch-mkt-about-curriculum-design.md
status: draft
---

Size S. Marketing plus meta docs. No migration, no dependency change, no ADR, no floor edit
(the 100/100/100 floor stays and must stay green).

## Setup

```bash
K=/home/abdulkhalek/Projects/kaleem; R=/home/abdulkhalek/Projects/kaleem-worktrees
U=rch-mkt-about-curriculum; WT="${R}/marketing-${U}"; MW="${R}/meta-${U}"
git -C "${K}/marketing" fetch origin main
git -C "${K}/marketing" worktree add -b "feat/${U}" "${WT}" origin/main
```

TDD loop: `"${R}/_tools/marketing-gate.sh" "${WT}" -- tests/<file>.test.ts`.
Full gate: `"${R}/_tools/marketing-gate.sh" "${WT}" "${MW}"` (install, `astro check`, coverage at
the floor, build, header checks, e2e under `noindex` and `index`). Never vitest, pnpm or
playwright directly.

## Steps

1. [ ] **Claims guard first.** Write `tests/claims.test.ts`: walk every string under `about` and
   `subjects` in `en` and `ar`; refuse `[0-9٠-٩۰-۹]` and the banned words in the spec (case
   insensitive), and require both blocks to exist and be non-empty. Red (the blocks are absent).
2. [ ] **Catalogue.** Add `shell.nav.{label,about,subjects}`, `about.*` and `subjects.*` (including
   `items.quran|tafsir|arabic.{name,summary,body}`) to `en.ts`, then `ar.ts` (`satisfies
   Messages`). Draft the copy from the spec's claims table and the brief's voice (calm second
   person, plain, no hype, "kaleem" lowercase, Arabic names the brand كَلِيم only where it is the
   mark's name). Leave the gated report sentence out unless `asm-teacher-report-ui` is on
   dashboard `main` (check `git -C "${K}/dashboard" log origin/main --oneline --grep teacher-report`
   at step 8). Mutation check: add "group classes" to one string, see `claims.test.ts` red, remove.
3. [ ] **`src/lib/subjects.ts` and the JSON-LD builders.** Tests first in `tests/seo.test.ts`:
   `aboutStructuredData` and `subjectsStructuredData` as the spec lists (types, `@id` links,
   absolute per-locale URLs with `#<slug>`, `inLanguage`, exact key sets). Red, then implement in
   `src/lib/seo.ts`. `homeStructuredData` is not touched.
4. [ ] **Layout nav.** Tests first in `tests/layout.test.ts`: `<nav aria-label>` named per locale,
   About and Subjects hrefs per locale (`/about/`, `/ar/subjects/`), `aria-current="page"` only on
   the active link, none on `/`. Red, then one `NAV` array in `Layout.astro` mapped to links with
   the existing `link` class. Mutation check: drop the `aria-current` condition (always set), see red.
5. [ ] **About page.** `tests/about.test.ts` first (spec Test plan, both locales, rendered through
   `AstroContainer` like `tests/home.test.ts`). Red, then `src/components/AboutPage.astro` and the
   two page files. Steps as `<ol>`, CTA `appUrl("/register")`, `structuredData` from step 3.
6. [ ] **Subjects page.** `tests/subjects.test.ts` first, including the parity check that each
   JSON-LD `Course.name` equals the text of the `h2` inside the element with id `<slug>`, and its
   description equals that section's summary. Red, then `SubjectsPage.astro` iterating
   `SUBJECT_SLUGS`, and the two page files. Mutation check: build the JSON-LD from a different
   string than the visible one, see red.
7. [ ] **e2e.** Add the four entries to `e2e/routes.ts` (indexable, `en`/`ltr` and `ar`/`rtl`).
   Write `e2e/about-subjects.spec.ts` with the spec's three flows; read JSON-LD and ids from the
   built page, `PUBLIC_APP_URL` from the env as `seo.spec.ts` does. Run
   `marketing-gate.sh "${WT}" "${MW}" --build noindex` then `--e2e noindex`. Mutation check: remove
   `id={slug}` from the section, see flow 2 red; remove the nav, see flow 1 and the crawl red.
8. [ ] **Merge and full gate.** `git -C "${WT}" merge --no-edit origin/main` (never rebase). If a
   sibling unit landed a nav, move the two links into it; if it rewrote the home copy, keep its
   version. Re-check the gated report claim. Run the full gate; 100/100/100 must hold.
9. [ ] **Meta docs** in `${MW}`: `docs/architecture/marketing.md` gains a "Content pages" note (the
   two pages, the nav array, the claims table living in the spec, the subject list being copy that
   a new admin subject needs edited). Draft the D3 row for the conductor (marketing — about and
   subjects: what the e2e proves and what it does not, per the spec). No `CLAUDE.md` edit by the unit.
10. [ ] **Hand back.** Commit with explicit paths, Conventional Commits,
    `PIP_CONFIG_FILE=/dev/null`; runbook section 3 checks (contained, clean, `gitleaks-range.sh`,
    no floor touched). Flag: **HOLD landing until the owner approves the copy**
    (`hg-marketing-content`); the conductor shows the owner the `about` and `subjects` blocks of
    both catalogues.

## Risks

- **Parallel edits to shared files** (`Layout.astro`, `en.ts`, `ar.ts`, `e2e/routes.ts`) from
  `rch-mkt-home` and `rch-mkt-pricing`. Each edit here is a new block or appended lines; conflicts
  are resolved at step 8 by keeping both sides. A second nav is never added.
- **Header reflow at 320px** with two more links. The header already wraps (`flex-wrap`); the
  reflow sweep measures it. If it overflows, wrap the nav onto its own row with logical
  properties rather than shrinking targets below 24px.
- **A claim drifting from the product** (for example ratings or group lessons shipping later):
  the claims table and the guard test are where a later unit widens it.
- **Arabic religious terms** in the subject copy: drafts only; uncertainty is batched to the owner
  at `hg-arabic-review`, never resolved by the agent.
- **JSON-LD and visible text diverging** after an owner copy edit: both read the same catalogue
  keys, and the unit test compares them.

## Verification

- Each step's named test is red before its code and green after; the four mutation checks above
  are reverted and recorded in the hand-back.
- Full marketing gate rc 0 (coverage 100/100/100, build, header checks, e2e under both indexing
  values, including the new spec and the shared sweeps on the four routes).
- `gitleaks-range.sh "${WT}" origin/main..HEAD` ends "CLEAN".
- Manual click-through (D9) on staging after deploy: both pages in both languages, the nav, the
  register link.
