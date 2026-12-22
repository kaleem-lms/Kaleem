---
spec: docs/superpowers/specs/2026-12-22-rch-mkt-teachers-design.md
status: approved
---

Size S. Marketing plus meta docs. No migration, dependency, ADR or coverage-floor edit (100/100/100
must stay green). **Do not start before the owner approves the copy in the spec.**

## Setup

```bash
K=/home/abdulkhalek/Projects/kaleem; R=/home/abdulkhalek/Projects/kaleem-worktrees
U=rch-mkt-teachers; WT="${R}/marketing-${U}"; MW="${R}/meta-${U}"
git -C "${K}/marketing" fetch origin main
git -C "${K}/marketing" worktree add -b "feat/${U}" "${WT}" origin/main
```

TDD loop: `"${R}/_tools/marketing-gate.sh" "${WT}" -- tests/<file>.test.ts`.
Full gate: `"${R}/_tools/marketing-gate.sh" "${WT}" "${MW}"`. Never run vitest, pnpm or Playwright
directly.

## Steps

1. [x] **Claims guard.** In `tests/claims.test.ts`, add the `teachers` block to the walked and "has
   the block" checks, plus the spec's extra banned words for that block only (`about` and `subjects`
   keep their list). Strip Arabic vowel marks (U+064B to U+0652) before comparing. Red: no block.
2. [x] **Catalogue.** Add `shell.nav.teachers` and `teachers.*` to `src/i18n/en.ts` and `ar.ts`,
   copied exactly from the approved spec table. Mutation: put "verified" in one string, see red.
3. [x] **Page.** Write `tests/teachers.test.ts` from the spec's list, modelled on `tests/about.test.ts`.
   Red, then `src/components/TeachersPage.astro` and the two page files. Steps are an `<ol>`; `match` and
   `after` are `<ul>`s. Mutations: point the apply link at `/register`; add an `<img>` to `<main>`;
   give the Arabic `h1` `font-display`. Each must go red.
4. [x] **Nav and sitemap.** Update the expectations first: `tests/layout.test.ts` (four links in the
   order About, Subjects, Teachers, Pricing; the count of 3 becomes 4; `aria-current` on `/teachers/` and
   `/ar/teachers/`) and the three URL lists in `tests/endpoints.test.ts`. The nav tests are red; the
   sitemap tests pass at once because the page files exist, so prove them by removing one page file.
   Then add the one `NAV` line in `Layout.astro`.
5. [x] **e2e.** Add both routes to `e2e/routes.ts`. In `e2e/locale.spec.ts` change the header count from
   6 to 7 and its comment. Write `e2e/teachers.spec.ts` (the spec's flows, strings read from the
   catalogues as `pricing.spec.ts` does). Run `marketing-gate.sh "${WT}" "${MW}" --build noindex`, then
   `--e2e noindex`. Mutation: remove the `NAV` line, rebuild, see the nav flow and the header count red.
6. [x] **Merge and full gate.** `git -C "${WT}" merge --no-edit origin/main`, then the full gate.
   Re-check the claims table against backend and dashboard `origin/main`.
7. [x] **Docs.** Marketing `CLAUDE.md`: a short "Teachers" note (names nobody; the opt-in rules).
   `${MW}/docs/architecture/marketing.md`: a "Teachers" section with the rules from the spec's opt-in
   section and the nav order. Send the conductor the D3 row, an `ISSUES.md` line for the
   first-teacher follow-up, one for Home's parent-messages wording (true only while the child is under
   18), and a note that the `ISSUES.md` entry "No 'Teach with us' link on the
   marketing site" is already resolved by the home page.
8. [x] **Hand back.** Explicit paths, Conventional Commits, `PIP_CONFIG_FILE=/dev/null`; runbook
   section 3 checks, including `gitleaks-range.sh`.

## Risks

- **A claim read as more than the product does.** "Our team reviews the application" is a statement about
  the owner's staff practice as well as code. The spec's "Not claimed" list and the guard hold the line;
  the owner confirms the sentence on approval.
- **The header at 320px** gains a fourth nav link. It already wraps; the reflow sweep measures all
  routes. If it fails, put the nav on its own row; never shrink the targets.
- **Shared files** (`Layout.astro`, catalogues, `routes.ts`) with `rch-mkt-legal-pages`: the edits are
  additive; keep both sides at step 6.
- **Copy going stale** when matching, applications or ratings change: the claims table names the code.

## Verification

- Each test is red before its code, and the mutations above are reverted and listed in the hand-back.
- The full marketing gate exits 0: coverage 100/100/100, build, header checks, and e2e under both
  `PUBLIC_INDEXING` values.
- After deploy (D9): both pages on staging in both languages, the header at 320px, and both app
  links followed to `/apply` and `/register`.
