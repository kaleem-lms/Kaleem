---
spec: docs/superpowers/specs/2026-12-15-pay-earnings-dashboard-design.md
status: draft
---

## Preconditions

- The owner has approved the spec and answered its four Open questions. Where an answer
  differs from the recommendation, the steps change to match before any code is written
  (e.g. Q1 "no" drops step 2 and the unpaid card; Q2 "no" drops `reason` from the month).
- `pay-earnings-ledger`, `pay-payout-runs` and `pay-lesson-completion` are merged (they are,
  at backend 48687e5 and dashboard a75a8d8). `ana-foundation` is merged (merge_after).
- The conductor has allocated the e2e account `e2e.earnings@kaleem.test`, the seed name
  `seed_e2e_earnings`, and the fixture session-id range `9_100_000_000+`.
- Worktrees `backend-pay-earnings-dashboard` and `dashboard-pay-earnings-dashboard` on
  `feat/pay-earnings-dashboard` (runbook §1). Tests run only through `_tools/*-gate.sh`.
- No migration, no dependency change, no settings or beat change, no floor edit.

## Steps

Each step starts with its failing test. Each regression test is mutation-checked (revert the
fix, see red). Commits use explicit paths, Conventional Commits, `PIP_CONFIG_FILE=/dev/null`.

### Part 1, backend

1. [ ] **Unpaid lines service.** Write `billing/tests/test_teacher_earnings.py` unpaid tests
   first (spec Test plan, "Unpaid", "Signs and totals", "The cap", query count). Then add
   `teacher_unpaid_earnings(teacher)` to `billing/payouts.py`:
   - base queryset: `TeacherEarning.objects.filter(teacher=teacher).exclude(
     payout_lines__payout__run__status__in=["approved", "paid"])`;
   - totals in one aggregate (`Sum` of priced originals minus priced reversals, `Count`,
     unpriced `Count`), lines `order_by("-lesson_starts_at", "-id")[:200]`, `truncated` from
     the count;
   - a shared `_line(row)` helper returning the spec's line dict with the signed amount.
   Re-export from `services.py`. Mutation-check: remove the `exclude` (the approved/paid
   tests go red).
2. [ ] **Month service.** Write the month tests first (approved, paid, negative net, carry
   forward, the four 404 cases). Then add `teacher_payout_month(teacher, period)`:
   - parse `period` with `^\d{4}-\d{2}$` and a real month, else `NotFoundError(
     pgettext_lazy("error resource", "Payout month"))` with no identifier;
   - `TeacherPayout` for this teacher whose run is approved or paid and `period_start` the
     first of that month, else the same 404;
   - lines through `PayoutLine` (`select_related("earning")`, by `lesson_starts_at, id`),
     adjustments with `carried_from__run` (no `created_by`), stored totals.
   Mutation-check: allow `draft` (the draft test goes red).
3. [ ] **Views and routes.** Write `billing/tests/test_teacher_earnings_api.py` first: 401,
   403 for parent/student/profile-less staff, exact response keys, 404 `error_code`. Then
   `MyEarningsView` and `MyPayoutMonthView` in `billing/api/views.py` (the `MyPayoutsView`
   profile check), serializers `EarningLineSerializer`, `MyEarningsSerializer`,
   `MyPayoutMonthSerializer` (+ `MyAdjustmentSerializer`), and `me/earnings/` and
   `me/payouts/<str:period>/` in `billing/api/urls.py`. Add the Arabic `msgstr` for
   "Payout month" to `billing/locale/ar/LC_MESSAGES/django.po` and compile as the module
   does today. `test_api_versioning_is_enforced.py` must stay green.
4. [ ] **Seed.** Write `billing/tests/test_seed_e2e_earnings.py` first (state, convergence on
   a second run, `DEBUG=False` refusal, stored totals = lines + adjustment, the email pinned
   to identity's constant). Then:
   - `EARNINGS_EMAIL = "e2e.earnings@kaleem.test"` in
     `identity/management/commands/seed_e2e.py` (a teacher profile, no subject, not in the
     pool, so matching never sees it), with its existing seed test extended;
   - `billing/management/commands/seed_e2e_earnings.py`: reset (adjustment, run events,
     run, lines reversals-first, rate), a fixture rate, a paid run 36 months back written
     with the models (two held lines, one manual adjustment with a fixture reason by the
     seeded staff user, totals set), two unclaimed lines 1 and 2 days ago (held, late
     cancellation) via `services.record_lesson_earning`;
   - append `seed_e2e_earnings` to `config/e2e_seeds.txt`.
5. [ ] **Full backend gate.** `_tools/backend-gate.sh <wt>`: migrate, `makemigrations --check`
   (must show no change), pytest with coverage, ruff, format, lint-imports.

### Part 2, dashboard

6. [ ] **Schemas, API, queries.** Tests first in `schemas.test.ts`, `api.test.ts`,
   `queries.test.tsx`: `earningLineSchema`, `myEarningsSchema`, `myPayoutMonthSchema` reject a
   renamed field; `myEarnings()` and `myPayoutMonth("2026-11")` hit `billing/me/earnings/` and
   `billing/me/payouts/2026-11/`; `useMyPayoutMonth` does not retry a 404. Then implement in
   `src/features/billing/payouts/`.
7. [ ] **Components.** Tests first: `EarningLineList.test.tsx` (labels per basis, negative
   reversal, *Rate not set yet*, date in the viewer's zone, RTL, axe) and
   `UnpaidEarningsCard.test.tsx` (loading, empty, error, total, unpriced count, truncated
   note). Then the components.
8. [ ] **Pages and route.** Tests first in `src/routes/_authed/payouts.test.tsx` (or a new
   `earnings.test.tsx`): the list's month rows link to `/earnings/<period>` with "Open
   <month>"; the month page's states (loading, error, not found, list, negative net); no
   request for a non-teacher; jsdom axe on both. Then rename `earnings.tsx` to
   `earnings.{-$period}.tsx`, add `-pages/EarningsRoutePage.tsx` (reads the param itself, as
   `StaffPayoutsRoutePage` does) and `-pages/EarningsMonthPage.tsx`, extend `EarningsPage`
   with the unpaid card and links. Regenerate `routeTree.gen.ts` through the build.
9. [ ] **Text.** New `payouts.earnings.*` keys in `locales/en/payouts.json` and
   `locales/ar/payouts.json`; the catalogue parity test and `key-usage.test.ts` stay green.
10. [ ] **e2e.** `e2e/accounts/earnings.ts` (registered where the other account files are),
    `e2e/earnings.spec.ts` with the spec's three flows (serial, 30 s budget), `/earnings` as
    the new account in `e2e/routes/billing.ts`, `/earnings/$period` in `NOT_SWEPT` with its
    reason. Mutation checks for the two named in the spec, against a local build if the e2e
    slot is available; otherwise named as owed to CI at hand-back.
11. [ ] **Full dashboard gate.** `_tools/dashboard-gate.sh <wt>`: tsc, lint, coverage, build,
    built-CSS check. Run `node scripts/check-bundle-budget.mjs` before (on main) and after;
    initial JS growth at most +300 bytes.

### Part 3, meta (this worktree)

12. [ ] CLAUDE.md D3 table: a `billing` — teacher earnings row (what the three flows prove,
    and what they do not: Safari/iOS, real money, the Arabic wording); `docs/architecture/
    billing.md`: the two endpoints and the services. Journal line and `STATE.md` at ship.

## Gates

- Backend: `_tools/backend-gate.sh <wt> kaleem/billing/tests/test_teacher_earnings.py` in the
  loop; the full gate before hand-back.
- Dashboard: `_tools/dashboard-gate.sh <wt> <test file>` in the loop; the full gate before
  hand-back.
- Both: `git merge --no-edit origin/main` (never rebase) right before hand-back, then the
  full gates again, `_tools/gitleaks-range.sh <wt> origin/main..HEAD`, and the floor grep
  (runbook §3).

## Risks

- **The route rename** moves `/earnings` in `routeTree.gen.ts`. Old tabs during the
  blue-green window still call `me/payouts/`, which is unchanged. Fallback if the optional
  param misbehaves: `earnings_.$period.tsx` as a sibling route, at about +300 bytes more.
- **e2e interference.** The payout draft in `seed_e2e_payouts` (24 months back) claims every
  unclaimed line that started before its month ends. The fixture keeps every unclaimed line
  current and puts no reversal of an old line in the fixture, so that draft never claims it;
  a seed test asserts no fixture line is eligible for a run on the payout fixture month.
- **A paid run written by a seed** bypasses the service. The seed test asserts its stored
  totals equal what `_recompute` would give, so the page never shows numbers the service
  could not produce.
- **Unpaid list growth** if staff stop running payouts: bounded at 200 rows, totals still
  exact.
- **Coverage floors** are not edited (dec-floor-ownership); new code is fully tested.

## Verification

- Every step's tests red first, then green; mutation checks recorded at hand-back.
- Full backend and dashboard gates green; no migration produced.
- e2e green in CI (the authority) with `earnings.spec.ts` present in the run log.
- After deploy: a staging click-through as a pool teacher (D9 agent substitute), and the owed
  `hg-arabic-review` and phone pass recorded in the spec.
