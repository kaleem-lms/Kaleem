---
name: inf-brand-dashboard (close-out)
phase: v1 (wave 5, brand stream)
modules: [design-system, shell]
status: shipped
created: 2026-12-17
closed: 2026-12-17
---

## Goal

The unit's build has already shipped. The design is
`2026-12-15-inf-brand-dashboard-design.md`. The dashboard branch `feat/inf-brand-dashboard`
(`647d00a`) is in dashboard `main`, and meta PR #375 (`inf-brand-release-deploy`, merge `1ab9853`)
pinned it with tokens v0.3.0. That PR's CI was all green, and its push run deployed to staging.
Checked on dashboard `origin/main` `706100f`:

- `src/ui/wordmark.tsx` is exported from `src/ui/index.ts`.
- `AppTopbar.tsx:45` and `auth-layout.tsx:10` render `<Wordmark>`.
- `TEXT_ON_SURFACE_ALLOW` is gone from `scripts/check-colors.mjs`.
- `index.html:15` links `/favicon.svg`.
- `public/icons.svg` and `scripts/render-interim-icons.mjs` are deleted.
- `@kaleem/tokens` is pinned at `#v0.3.0`.

One part of the shipped spec was not done: the end-to-end proof. `e2e/wordmark.spec.ts` and the
SVG-favicon flow in `e2e/manifest.spec.ts` were never run before landing. Their first run was CI
on PR #375 (run 49638936268, all five wordmark flows and the four manifest flows passed). The
three mutation checks the 2026-12-15 plan named (step 8) were "owed to CI" and never run, so a
green result there has never been shown to go red on a broken build. This close-out does those
checks and then closes the unit's docs. It adds no behaviour.

## User flow

Unchanged from the 2026-12-15 spec. No user-visible change.

## Data model delta

None. No personal data (ADR-0023: none collected, no retention, no viewers).

## API delta

None.

## Frontend

No production code changes. Each mutation is applied to a working tree, built, measured and
reverted. Only a test can change, and only if a mutation stays green. That would be a test-only
commit on `feat/inf-brand-dashboard` in dashboard.

Mutation checks, each against a fresh `pnpm build` served by the shipped nginx config:

| # | Mutation | Must go red |
|---|---|---|
| M-a | `AppTopbar.tsx:45` `sm:block` to `md:block` | `wordmark.spec.ts` "hides below 640px and shows from it" (en and ar), at the 640px visible assertion |
| M-b | `AppTopbar.tsx:45` drop `hidden` | the same two tests, at the 639px `toBeHidden` |
| M-c | `wordmark.tsx:46` drop `"text-primary-text"` from `cn` | "paints in the installed primary-text colour" (light and dark) |
| M-d | delete `public/favicon.svg` | `manifest.spec.ts` "the SVG favicon is served as an SVG, not the SPA shell" |

M-a, M-c and M-d are the three the 2026-12-15 plan owed. M-b is added because the topbar test's
"hidden" half has never been shown to fail on its own.

## Module boundaries

Dashboard design system and shell, read only. No backend change, no events.

## Out of scope

- The staging click-through (M4 of `2026-12-15-inf-brand-release-deploy-design.md`, 640/639 topbar
  as a pool student). It belongs to `inf-brand-release-deploy` and is listed as owed in the
  conductor's 2026-12-16 run map.
- The two `ISSUES.md` leftovers from 2026-12-15: the stale "wordmark is exempt" comment in
  `src/index.css` (owned by `inf-brand-close`), and the design-preview coverage test that checks a
  hand-kept list (D10 backlog).
- The local-only room-route test failure (`ISSUES.md`, D10).
- Coverage floors (`dec-floor-ownership`).

## Test plan

- Positive control first: on the unmutated build, `wordmark.spec.ts` (5 flows) and
  `manifest.spec.ts` (4 flows) pass locally.
- M-a to M-d, each red on the named test and green again once reverted, with the failing
  assertion line recorded.
- If a mutation stays green, the test is strengthened (failing on the mutated build first), and the
  mutation is re-run. If it is green twice, escalate (programme escalation trigger).
- e2e time budget: no new flows. Each local run of the two files takes about 30 s.
- **Not covered**, as in the shipped spec: real tab and home-screen rendering (`hg-phone-pass`,
  deferred), forced-colours mode, Safari and iOS (no Apple device).

## Open questions

None.
