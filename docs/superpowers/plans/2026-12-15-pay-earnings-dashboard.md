---
spec: docs/superpowers/specs/2026-12-15-pay-earnings-dashboard-design.md
status: approved
---

## Preconditions

- The owner approved the spec on 2026-12-15 and answered its four Open questions: Q1 and Q2
  as recommended; **Q3 yes (the student's name on each line) and Q4 yes (the current rate
  on `/earnings`)**, which differ from the recommendations. The spec and the steps below were
  amended for them before any code was written. The name crosses the billing/scheduling
  boundary through a new platform port (step 0), not an import.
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

0. [ ] **The port.** `kaleem/platform/session_students.py` (modelled on `platform/teaching.py`):
   `register_provider(fn)`, `student_names(teacher_id, session_ids) -> dict[int, str]`, no
   provider raises `ImproperlyConfigured`, the same function twice is a no-op, another raises.
   Tests first in `platform/tests/test_session_students.py`. Then scheduling's provider
   `services.student_names_for_sessions(teacher_id, session_ids)` (one query, only sessions
   whose assignment names that teacher, blank names omitted) registered in
   `SchedulingConfig.ready()`; tests first in
   `scheduling/tests/test_session_students_provider.py`. Mutation-check: drop the teacher
   filter (the other-teacher test goes red).
1. [ ] **Unpaid lines service.** Write `billing/tests/test_teacher_earnings.py` unpaid tests
   first (spec Test plan, "Unpaid", "Signs and totals", "The cap", query count). Then add
   `teacher_unpaid_earnings(teacher)` to `billing/payouts.py`:
   - base queryset: `TeacherEarning.objects.filter(teacher=teacher).exclude(
     payout_lines__payout__run__status__in=["approved", "paid"])`;
   - totals in one aggregate (`Sum` of priced originals minus priced reversals, `Count`,
     unpriced `Count`), lines `order_by("-lesson_starts_at", "-id")[:200]`, `truncated` from
     the count;
   - a shared `_line(row, names)` helper returning the spec's line dict with the signed
     amount and `student_name` (`names.get(session_id)`), the names fetched once for the
     lines through the port;
   - `current_rate`: `earnings.current_teacher_rate(teacher_id, at=now)` (new, beside
     `set_teacher_rate`; the latest `TeacherRate` with `effective_from <= at`, else `None`),
     its own tests first (latest wins, future ignored, none).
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
   Names: a test per spec "Names and rate" case; mutation-check by passing every session id
   regardless of teacher (the other-teacher test goes red) and by dropping the `student_name`
   key (the name test goes red).
3. [ ] **Views and routes.** Write `billing/tests/test_teacher_earnings_api.py` first: 401,
   403 for parent/student/profile-less staff, exact response keys (including `student_name` and `current_rate`), 404 `error_code`. Then
   `MyEarningsView` and `MyPayoutMonthView` in `billing/api/views.py` (the `MyPayoutsView`
   profile check), serializers `EarningLineSerializer`, `MyEarningsSerializer`,
   `MyPayoutMonthSerializer` (+ `MyAdjustmentSerializer`), and `me/earnings/` and
   `me/payouts/<str:period>/` in `billing/api/urls.py`. Add the Arabic `msgstr` for
   "Payout month" to `billing/locale/ar/LC_MESSAGES/django.po` and compile as the module
   does today. `test_api_versioning_is_enforced.py` must stay green.
4. [ ] **Seeds.** Tests first: `billing/tests/test_seed_e2e_earnings.py` (state, convergence on
   a second run, `DEBUG=False` refusal, stored totals = lines + adjustment, the email pinned
   to identity's constant), `scheduling/tests/test_seed_e2e_earnings_lessons.py` (the
   teacher's two old sessions carry the reserved ids and the student, two closed lessons write
   two lines at the fixture rate, convergence, `DEBUG=False` refusal) and
   `tests/test_earnings_fixture_ids.py` (top level: the reserved ids agree across the two
   seed modules). Then:
   - `EARNINGS_EMAIL = "e2e.earnings@kaleem.test"` and `EARNINGS_STUDENT_EMAIL` in
     `identity/management/commands/seed_e2e.py` (a teacher profile, no subject, not in the
     pool; a student named "E2E Earnings Student"), with its existing seed test extended;
   - `billing/management/commands/seed_e2e_earnings.py`: reset (adjustment, run events,
     run, lines reversals-first, rate), a fixture rate, two held lines 36 months back under
     the reserved session ids, and a paid run for that month written with the models (one
     manual adjustment with a fixture reason by the seeded staff user, totals set);
   - `scheduling/management/commands/seed_e2e_earnings_lessons.py`, after it: the assessment
     seed's pattern (match, claim, four generated lessons) with the two old sessions created
     under the reserved ids and the other two closed out held and student absent;
   - append `seed_e2e_earnings` then `seed_e2e_earnings_lessons` to `config/e2e_seeds.txt`.
5. [ ] **Full backend gate.** `_tools/backend-gate.sh <wt>`: migrate, `makemigrations --check`
   (must show no change), pytest with coverage, ruff, format, lint-imports.

### Part 2, dashboard

6. [ ] **Schemas, API, queries.** Tests first in `schemas.test.ts`, `api.test.ts`,
   `queries.test.tsx`: `earningLineSchema` (with a nullable `student_name`),
   `myEarningsSchema` (with a nullable `current_rate`), `myPayoutMonthSchema` reject a
   renamed field; `myEarnings()` and `myPayoutMonth("2026-11")` hit `billing/me/earnings/` and
   `billing/me/payouts/2026-11/`; `useMyPayoutMonth` does not retry a 404. Then implement in
   `src/features/billing/payouts/`.
7. [ ] **Components.** Tests first: `EarningLineList.test.tsx` (labels per basis, negative
   reversal, *Rate not set yet*, the student's name present and absent, date in the viewer's
   zone, RTL, axe), `EarningRate.test.tsx` (a rate, *not set yet* and never a zero) and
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

12. [ ] ADR-0049 is the precedent for the port; if the conductor wants an ADR for it, the
    spec's Module boundaries paragraph is its text. CLAUDE.md D3 table: a `billing` — teacher earnings row (what the three flows prove,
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
- **The student's name is personal data of a child** shown on a money screen: it is served
  only for sessions the asking teacher taught, resolved at read time, never stored, and
  tested for the other-teacher case. The legal pass on it is deferred (owner standing
  decision) and owed in the spec.
- **The port is a new platform surface.** It follows `platform.teaching` exactly (ADR-0049) and
  changes no import-linter contract; a contract that had to widen would be an escalation.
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
