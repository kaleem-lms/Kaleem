---
name: inf-brand-release-deploy
phase: v1 programme (ADR-0045), stream brand, wave 6
modules: [design-system]
status: draft
created: 2026-12-15
closed: null
---

## Goal

Ship the brand in one meta PR. `@kaleem/tokens` v0.3.0 is tagged at tokens `3df18bf`, and the
two consumer branches that re-pin to it are built and reviewed: dashboard `feat/inf-brand-dashboard`
(head `647d00a`) and marketing `feat/inf-brand-marketing` (head `044225d`). G3
(`scripts/check-token-pin.mjs`) fails unless both consumers pin the same tag and the meta `tokens`
gitlink is that tag's commit. So no consumer can land alone: tokens, dashboard and marketing must
move in one meta PR, in one queue slot (serialization rule "@kaleem/tokens releases"). This unit
builds that PR's docs side, states the landing shape for the conductor, and defines how staging is
verified by measurement. It builds and re-reviews nothing.

## User flow

Nothing new beyond what the two consumer specs describe
(`2026-12-15-inf-brand-dashboard-design.md`, `2026-12-15-inf-brand-marketing-design.md`, carried
into this branch). After deploy, a visitor sees the كَلِيم mark and the brand icons on
`app-staging.kaleem.academy` and `staging.kaleem.academy`, in place of the interim text wordmark
and the interim icons.

## Landing shape (for the conductor)

| Repo | Move | From (master pin) | To |
| --- | --- | --- | --- |
| tokens | gitlink only, committed on this meta branch (already merged and tagged; `land-unit.sh` pins only the repos it is given) | `2a78fb0` (v0.2.4) | `3df18bf` (v0.3.0) |
| dashboard | merge `feat/inf-brand-release-deploy` (= `647d00a` plus a merge of current `origin/main`) into `main` | `389c87b` | the tested branch head |
| marketing | merge `feat/inf-brand-release-deploy` (= `044225d` plus a merge of current `origin/main`) into `main` | `c78cbb2` | the tested branch head |
| meta | this branch: both docs branches merged, D3 rows, journal lines | `0569edd` | PR into `master` |

Verified 2026-12-15: each move is a forward move (ancestry holds for all three), both consumer heads
already contain their `origin/main`, both pin `github:kaleem-lms/tokens#v0.3.0`, `v0.3.0^{commit}` is
`3df18bf`, and the two docs branches merge with no conflict. No backend or infra change, so no
migration, env var or `ship.sh` change. Consumer merges into `main` freeze for the slot.

## Data model delta / API delta

None.

## Frontend

The surfaces are the two consumer units'; their specs are the reference. No route, no API call.
"Done" = this PR's CI green (its first run of `wordmark.spec.ts` and the new `manifest.spec.ts`
flow), deployed to staging, and the staging measurements below hold.

## Staging verification by measurement

Run by the conductor after `deploy-staging` succeeds (dec-d9-substitute):

- **M1 bytes, dashboard.** `favicon.svg`, `favicon-32.png`, `apple-touch-icon.png`, `icon-192.png`
  and `icon-512.png` from `app-staging.kaleem.academy` each have the sha256 of the same file in
  tokens `3df18bf:brand/dist/`, with the declared content type (not the SPA shell).
- **M2 bytes, marketing.** `favicon.svg`, `favicon-32.png`, `apple-touch-icon.png`, `og.png`,
  `email-header.png` and `email-header@2x.png` from `staging.kaleem.academy` match
  `brand/dist/` the same way; `/favicon.ico` answers 404.
- **M3 head.** Marketing `/` and `/ar/` carry an absolute `og:image` under the staging origin that
  answers 200 `image/png`, and `twitter:card` is `summary_large_image`.
- **M4 click-through.** Agent Playwright: dashboard `/login` and marketing `/`, `/ar/` at 320px,
  English and Arabic, light and dark on the dashboard (marketing has light only): the mark is
  visible, named `kaleem` / `كَلِيم`, not black, with no sideways scroll; signed in as a staging
  pool student, the topbar mark shows at 640px and hides at 639px.
- **M5 disk.** The deploy log's `Disk now:` line is read (pause the queue below 15 GiB).

## Module boundaries

`design-system` only. No Python module, no event, `import-linter` not engaged.

## Out of scope

- Any code change in tokens, dashboard or marketing beyond merging `origin/main` into the branches.
- Re-reviewing the consumer units (done in their own units).
- Coverage floors (dec-floor-ownership: the conductor sets them from this PR's CI).
- `inf-brand-close` (ADR-0044, `usage.md`, the stale wordmark-exemption prose) and
  `inf-brand-email-header`.
- The room-route unit test failure reported by inf-brand-dashboard (see Findings).

## Owed, not blocking (owner standing decisions 2026-12)

`hg-arabic-review` (the Arabic name is owner-fixed; surrounding copy is draft), `hg-phone-pass`
(home-screen icons on a real phone), `hg-mail-client-render` (hosted email headers). Safari/iOS
remain unverifiable in this project (no Apple device).

## Findings

`src/routes/_call/sessions.$sessionId.room.test.tsx` "redirects to login when the viewer is not
authenticated" is **local-only**. It failed here too through `dashboard-gate.sh` (1 failed, 21
passed, on the `inf-brand-dashboard` worktree; the file is identical on dashboard `origin/main`).
In CI the same file passed 22 of 22 in the `dashboard-lint` job of meta run 49509875920
(feat/pay-earnings-dashboard, 2026-12-15), whose dashboard pin `389c87b` has the same tree as
dashboard `origin/main` `6dace95`; that run reported 4043 of 4043 tests passed. Not fixed here
(D10); the existing `ISSUES.md` entry gains this result.

## Test plan

No new tests: this unit adds no code. The proof is this meta PR's CI, every job green, in
particular G3 in `dashboard-lint`, both e2e shards (whose logs must name `wordmark.spec.ts`),
`marketing-build` (its e2e names `brand.spec.ts`) and `record-verified-tree`; then M1 to M5.

## Open questions

None. The brand direction, mark and assets were owner-approved in inf-brand-direction and
inf-brand-mark-assets.
