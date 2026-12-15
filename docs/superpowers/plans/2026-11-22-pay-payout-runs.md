---
spec: docs/superpowers/specs/2026-11-22-pay-payout-runs-design.md
status: approved
---

## Preconditions

- The owner has approved the spec and answered its Open questions. Where the owner's answers
  differ from the recommendations, the steps change to match before any code is written.
- `sched-teacher-no-show` has merged. Its `billing/0009` adds `TeacherEarning.reverses`, which
  this unit's `billing/0010` depends on.
- The conductor has allocated:
  - the migration number;
  - the beat slot (proposed: daily 05:23 UTC, clear of the existing 02:43–04:41 jobs);
  - the e2e accounts (`e2e.payout.priced@`, `e2e.payout.unpriced@kaleem.test`);
  - the `payouts` locale namespace.
- Worktrees are `backend-pay-payout-runs` and `dashboard-pay-payout-runs`, on branch
  `feat/pay-payout-runs` (runbook §1). Gates run only through `_tools/*.sh` (runbook §2).

## Steps

Each step starts with its failing test, and each regression test is mutation-checked (revert
the fix, see red). Commits use explicit paths and Conventional Commits.

### Part 1, backend (`backend-pay-payout-runs`)

1. [ ] **Models and migration.** Write `billing/tests/test_payouts_models.py` first:
   - a line cannot be in two runs;
   - an adjustment of 0 is refused;
   - `UNIQUE (run, teacher)` holds;
   - `UNIQUE carried_from` holds;
   - `PROTECT` from a line to its earning holds.

   Then add the five models to `billing/models.py`, and generate `billing/0010_payout_runs.py`
   (additive only). Also add `test_migration_0010.py`: it applies on top of 0009 and touches
   no existing table.
2. [ ] **Pricing.** Write `test_earnings.py::test_price_unpriced_lines_*` first:
   - an original is filled from the rate at lesson start;
   - a reversal is filled from its original;
   - a priced line is unchanged;
   - with no rate, the line stays unpriced.

   Mutation-check: drop the `rate__isnull=True` filter, and the "priced unchanged" test goes
   red. Then add `price_unpriced_lines` in `earnings.py` (a conditional `UPDATE`, originals
   before reversals).
3. [ ] **Prepare and refresh.** Write `test_payouts.py` claim tests first:
   - the month-end edge, with a line one second before the end;
   - an earlier month's straggler is claimed;
   - a line already claimed is not;
   - a reversal of a paid line is claimed;
   - totals are right;
   - the four prepare refusals.

   Then add `billing/payouts.py` with `prepare_payout_run` and `refresh_payout_run`
   (`select_for_update` on the run, `revision += 1` on every change), one audit event each.
   Re-export them from `services.py`.
4. [ ] **Adjustments and the rate action.** Write the tests first:
   - add and remove, with a remove refused for `carry_forward`;
   - validation, each refusal with its `field`;
   - the rate action calls `set_teacher_rate`, refreshes, and logs `rate_set`;
   - a teacher with no lines gets a row.

   Then implement.
5. [ ] **Approve and mark paid.** Write the tests first:
   - `payout_unpriced_lines`;
   - the settle edge at end + 7 d − 1 s and at end + 7 d;
   - `payout_run_stale`, for a revision mismatch and for a new eligible line;
   - `payout_not_approved`;
   - `payout_run_locked` for every write on an approved or paid run;
   - a paid run's totals are unchanged after later lines arrive.

   Then implement.
6. [ ] **Carry-forward.** Write the tests first:
   - a negative net pays 0;
   - the next prepare adds one `carry_forward` adjustment;
   - preparing again adds none (the unique `carried_from`).

   Then implement.
7. [ ] **Nightly job.** Write the tests first:
   - `prepare_due_payout_runs` creates the run for the month just ended, only when none
     exists and no run is open, and refreshes an open draft;
   - two concurrent calls create one run (`transaction=True`);
   - its events have a null actor.

   Then add `tasks.prepare_payout_runs`, a thin wrapper. **No beat entry in this part.**
8. [ ] **Settle-window guard.** Add `backend/tests/test_payout_settle_covers_close_out.py`:
   `billing.payouts.PAYOUT_SETTLE_DAYS` days must be at least
   `scheduling.services.CLOSE_OUT_WINDOW`. Mutation-check it with 6 days.
9. [ ] **API.** Write `test_payouts_api.py` first:
   - 401 for an anonymous user and 403 for a non-staff user on every staff route;
   - `me/payouts/` answers 403 for a non-teacher and hides drafts;
   - CSRF is enforced on the POSTs;
   - each error carries its `error_code`;
   - the response shapes are as in the spec.

   Then add the serializers, the views (`IsStaff`) and the routes in `billing/api/urls.py`.
   `test_api_versioning_is_enforced` must stay green.
10. [ ] **Strings.** Add `gettext` for every new message, with Arabic entries in
    `billing/locale/ar/LC_MESSAGES/django.po`. Compile, and test one message per refusal
    under `ar`.
11. [ ] **Personal data.** Write the tests first:
    - the `billing.payouts` export for a teacher and for a staff user;
    - the erase is a no-op;
    - the `billing.earnings` erase raises `earnings_unpaid` while a line is not in a paid run,
      and passes after the run is paid;
    - `PayoutRun` goes in `NOT_PERSONAL` in `tests/test_personal_data_hooks_cover_every_model.py`.

    Then register the hook in `apps.py`.
12. [ ] **e2e seed.** Write `test_seed_e2e_payouts.py` first: the seed is DEBUG-guarded,
    idempotent and resets only its own rows. It creates:
    - two teachers, with a rate for one only;
    - lines for both in the month 24 months back, through `record_lesson_earning` and
      `reverse_lesson_earning` (fake session ids in a reserved high range);
    - the draft run for that month.

    Then write `seed_e2e_payouts`, and append one line to `config/e2e_seeds.txt`.
13. [ ] **Full backend gate:** `_tools/backend-gate.sh <wt>`.
    - It runs migrate, `makemigrations --check`, pytest with coverage, ruff, format,
      lint-imports and mypy.
    - Never edit a coverage floor.

### Part 1, dashboard (`dashboard-pay-payout-runs`)

14. [ ] **Measure the baseline.** Run `pnpm build` and record initial-JS bytes from
    `check-bundle-budget.mjs`.
15. [ ] **Schemas and queries.** Write the tests first: zod schemas parse the spec's shapes
    and reject drift.

    Then add `features/billing/payouts/{schemas,api,queries}.ts`. Mutations invalidate the
    run detail.
16. [ ] **Text.** Add `locales/{en,ar}/payouts.json` and the `FEATURE_CATALOGUES` line. The
    parity and terminology tests must pass. Add `nav.earnings` to `common.json` in both
    languages.
17. [ ] **Staff list page.** Write the tests first: loading, empty, error, list, and the
    prepare dialog offering only allowed months, with each refusal message.

    Then add `routes/_authed/staff/payouts.index.tsx` and its `-pages/` component, with
    `loader: loadNamespace("payouts")`. Add a link card on `StaffHomePage`.
18. [ ] **Run detail page.** Write the tests first:
    - Approve is disabled, with its reason, for unpriced lines and before the settle date;
    - each confirmation dialog;
    - each refusal message;
    - a paid run renders no controls;
    - RTL rendering and axe.

    Then add `staff/payouts.$runId.tsx`, the page and the adjustment and rate dialogs, using
    existing `src/ui` primitives only.
19. [ ] **Teacher page and nav.** Write the tests first: the page states, *Earnings* shown
    only to teachers, and the route test.

    Then add `routes/_authed/earnings.tsx`, its page and the nav item. `route-exports.test.ts`
    must stay green.
20. [ ] **e2e.** Add `e2e/accounts/billing.ts` entries matching the seed constants,
    `e2e/payouts.spec.ts` (the spec's flows 1–2, serial, budget 45 s), and the route entries
    in `e2e/routes/billing.ts` for the Arabic sweep.
21. [ ] **Full dashboard gate:** `_tools/dashboard-gate.sh <wt>`, covering tsc, lint,
    coverage, build, the bundle budget and the built-CSS check. Report initial JS before and
    after, at most +1,000 bytes. If it is over, reuse an already-imported nav icon and
    re-measure.

### Part 1, meta (this worktree)

22. [ ] Update `docs/architecture/billing.md` with:
    - the payout run section and its ERD;
    - the one permitted ledger write (pricing a blank);
    - the claim rule;
    - the settle window and the carry-forward.

    Mark the reversal-netting note as done. The conductor updates the CLAUDE.md D3 row
    (`billing` — payouts: e2e flows) at close-out.

### Part 2, one release later (backend, conductor-allocated slot)

23. [x] Add the `billing-prepare-payout-runs` entry to `CELERY_BEAT_SCHEDULE` in
    `config/settings/base.py`, after Part 1 has deployed, so the task name exists on both
    colours first. Write a test asserting the entry names a registered task.
    **Done 2026-12-15** in the beat follow-ups (meta #366): the entry runs daily at 05:23 UTC.

### Hand-back (each repo)

24. [ ] Merge `origin/main` (never rebase). Re-run the full gates and `gitleaks-range.sh`.
    Check that no floor was touched, then write the runbook §3 hand-back block. Also note:
    - migration `billing/0010`;
    - no new env var;
    - the bundle before and after;
    - the shared files touched: `config/settings/base.py` (Part 2 only),
      `config/e2e_seeds.txt`, `features/shell/nav.ts`, `StaffHomePage.tsx`,
      `i18n-namespaces.ts`.
25. [ ] **The conductor** dispatches stripe-clock on the meta branch before merge (billing
    unit rule).

## Migrations and expand/contract

- `billing/0010`: five new tables, with FKs to `TeacherEarning` and `User`. Nothing existing
  is altered. Safe with the previous release running.
- The beat entry follows its task by one release (it landed 2026-12-15, meta #366).
- No contract step is owed.

## e2e

D3 requires flows for a shipped user-facing area. Payouts do not touch Stripe, so the billing
"by design" exclusion does not apply. The flows are the spec's 1–2 plus the sweep entries.
CI is the authority. A local run is optional, in a port slot.

## Risks

- **`sched-teacher-no-show` lands late, or changes the reversal shape.** Netting reads
  `reverses` and the copied lesson start. *Fallback:* do not start Part 1 until it merges;
  re-read its final `billing/0009` before step 1.
- **The e2e run claims another seed's lines.** The claim rule is global. *Mitigation:* the
  fixture month is 24 months back, and the seed test asserts the run holds exactly the seed's
  lines.
- **Bundle over +1,000 bytes.** *Mitigation:* everything is lazy except the route-tree
  entries and the nav item. Reuse an imported icon. Report if still over; never raise the
  budget.
- **Pricing writes to the ledger.** It is the one exception to append-only. *Mitigation:* the
  conditional update, a mutation-checked test, and the architecture doc. The reviewer judged
  it needs an ADR: ADR-0073 amends ADR-0066 clauses 3 and 4 (number provisional).
- **The erasure refusal blocks a departing teacher** until a run is paid. This is intended
  (the ledger spec). Staff can prepare and pay a run on request.
- **Staging has no closed month with lines before 2026-12-08.** The ledger started in
  November, and November settles on 7 December. *Mitigation:* before that date, verify
  October as an empty run, plus refusals. The non-empty click-through is owed once November
  settles, and the conductor records it.
- **Scope.** This is size L across two repos. If the run page outgrows one PR, split the
  dashboard into list+detail and teacher page PRs. Do not cut the audit trail or the locks.

## Verification

- Per step: the named tests are red first, then green. Mutation checks are listed in the
  hand-back block.
- Whole unit:
  - full gates green, and CI green including e2e (read the log for `payouts.spec.ts`);
  - the stripe-clock dispatch is green.
  - Staging click-through (`dec-d9-substitute`), with pool accounts, in both themes, in
    Arabic RTL and at 320 px: prepare the run for a closed month, adjust, approve and mark
    paid, then confirm that the pool teacher sees *Paid*.
  - Automatic transfer reads "not configured".
