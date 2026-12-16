---
spec: docs/superpowers/specs/2026-12-17-inf-brand-marketing-design.md
status: draft
---

Size XS, about 1 to 2 hours. One repo (`marketing`) plus the meta docs. No migration, no
dependency change, no new route, string or env var.

## Steps

0. [ ] **Worktree.** `/home/abdulkhalek/Projects/kaleem-worktrees/marketing-inf-brand-marketing`
   already exists on `feat/inf-brand-marketing` at `044225d`, which is already merged into
   marketing `main`. Bring it up to date with
   `git -C <wt> fetch origin main && git -C <wt> merge --ff-only origin/main`. It must be clean
   and equal to `origin/main` before step 1. The meta worktree `meta-inf-brand-marketing` is on
   `feat/inf-brand-marketing` at master `b5d5f92` plus this spec and plan.

1. [ ] **Red: unit tests.** Write these before touching `BrandMark.astro`:
   - `tests/brand-assets.test.ts`: `it.each(["mark.svg", "lockup-ltr.svg", "lockup-rtl.svg"])`
     "%s carries exactly one `<title>`", reading
     `node_modules/@kaleem/tokens/brand/src/<f>`. (This one is green today. It is the guard
     that keeps step 2's single replace sufficient.)
   - `tests/layout.test.ts`, in the `header` describe, for `en` and `ar`: "the mark carries no
     `<title>` of its own". The assertion is `html.match(/<title>/g)` has length 1, and the
     header slice (`<header` to `</header>`) does not contain `<title`.
   - `tests/home.test.ts`: in both locale blocks, `html.match(/<title>/g)` has length 1. Change
     `brandSvg(file)` to return the package text with `/<title>[^<]*<\/title>\s*/` removed, so the
     byte-exact `toContain` still pins every other byte of the lockup.
   - Run `marketing-gate.sh <wt> -- tests/layout.test.ts tests/home.test.ts tests/brand-assets.test.ts`
     and see the new title assertions red in both locales, with the "exactly one" guard green.

2. [ ] **Green.** In `src/components/BrandMark.astro`, take the chosen SVG string, apply
   `.replace(/<title>[^<]*<\/title>\s*/, "")`, and pass the result to `set:html`. Rewrite the
   comment: the span's `aria-label` is the one name, the file's own Latin `<title>` is dropped
   so that `/ar/` has no English name and no tooltip, and this matches the dashboard's
   `Wordmark`. Re-run step 1's command: all green.

3. [ ] **Mutation check (unit).** Revert the `.replace` and see the layout and home title
   assertions go red. Restore it and see them green. Record the failing line for the hand-back.

4. [ ] **e2e.** In `e2e/brand.spec.ts` flow 1, for each of the two spans (header link, `h1`),
   assert `span.locator("title")` has count 0. Build and run the e2e with
   `marketing-gate.sh <wt> <meta-wt> --build noindex`, then
   `marketing-gate.sh <wt> <meta-wt> --e2e noindex`. Mutation check: revert the `.replace`,
   rebuild, and see flow 1 red for `/` and `/ar/`. Restore, rebuild, and see it green.

5. [ ] **Full gate.** `marketing-gate.sh <wt> <meta-wt>` runs frozen install, `astro check`,
   `test:coverage` at 100/100/100 (floors untouched), build, the access-log and security-header
   checks (the change adds no inline style or script), and e2e for both `PUBLIC_INDEXING` values.

6. [ ] **Docs (meta worktree).** In `docs/architecture/marketing.md`, add one sentence to the
   Brand bullet: the inlined SVG carries no `<title>`, because the span's `aria-label` is its
   only name, as in the dashboard. In the CLAUDE.md D3 row `marketing` — brand
   (inf-brand-marketing), add "no `<title>` inside either span, in both locales" to flow 1.
   Commit as `docs(marketing): …`.

7. [ ] **Commit and hand back.** In marketing, run
   `git add src/components/BrandMark.astro tests/brand-assets.test.ts tests/layout.test.ts tests/home.test.ts e2e/brand.spec.ts`
   and commit as `fix(marketing): drop the Latin <title> from the inlined brand SVG`. Then run
   the five readiness checks from runbook section 3 (ancestry, clean tree, `gitleaks-range.sh`,
   no floor touched) and send the hand-back block with both mutation results.

## Landing

Ordinary. Tokens and dashboard stay where they are, so G3 is not affected (the tokens pin is
still `v0.3.0` in both consumers). The marketing PR is followed by a meta PR that moves only the
marketing pointer and carries the step 6 docs. After the staging deploy, open `/` and `/ar/` at
320px: there is no `<title>` inside either span (DevTools), and hovering shows no tooltip.

## Risks

- **A regex over SVG text.** This is safe here because the input is three pinned files, each
  checked by step 1's guard to hold exactly one `<title>` with no child markup. A future re-pin
  that changes that fails the guard, not the page.
- **The English tooltip disappears too.** This is intended (one name, one source), and it
  matches the dashboard. The accessible name is unchanged, and e2e flow 1 still asserts it.
- **A stale worktree.** Step 0's fast-forward has to succeed. If `--ff-only` refuses, the
  branch holds commits that are not on `main`: stop and report rather than merge.

## Verification

Each step's command is listed above. The whole unit is verified when the full marketing gate is
green (step 5), both mutation checks are recorded (steps 3 and 4), and the staging check in
Landing passes in both locales.
