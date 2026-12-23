---
name: ci-backend-test-shards
phase: D
modules: []
status: approved (conductor, 2026-12-23)
created: 2026-12-23
closed: null
---

Approver: the conductor (dec-spec-approval). CI only: no product behaviour, personal data, money
or legal text.

## Goal

`backend-test` takes 12 to 16 minutes of its 20-minute limit and grows with every unit. Split it
into four parallel shards, each on its own runner with its own Postgres and Redis, and keep one
required check, `backend-test`, that is green only when every test ran exactly once and the combined
coverage meets the unchanged floor. Each shard should finish in under 7 minutes.

## What was measured (backend `a5b2016`, 2026-12-23)

- **CI, seven green runs:** the job took 723 to 923 s, of which the pytest step took 628 to 826 s.
  Setup is about 95 s.
- **Local gate, one run:** 8,903 tests in 396 s, 99.29% coverage.
- **A four-shard prototype,** each shard on its own Postgres and Redis: all passed, in 100 to 130 s.
  The four lists together equalled the full collection exactly, with no duplicate.
- **Expected in CI:** 4.5 to 6 minutes a shard (CI runs this suite 1.6 to 2.1 times slower than the
  gate), then about 1.5 minutes for the aggregator. Three shards could pass 7 minutes on a slow
  runner, so four.
- **Combined coverage:** 99.29%, the same as the single run to two decimals. One line of 17,139
  differs: `Room.__str__`, which no test asserts. One test reaches it incidentally in a full run and
  not when it runs alone; the reason was not traced.

## Design

**Which shard a test runs in.** A new option in the backend's root `conftest.py`:
`pytest --shard=2/4`. A test belongs to shard `crc32(node id) % 4 + 1`.

- The shard depends only on the test's own id, so a test cannot be in two shards or none, and adding
  a test moves no other test.
- It balances: 2,196 to 2,269 tests and 89 to 103 s of test time per shard. Splitting by file did
  not (74 to 146 s by hash, 59 to 116 s by count), because `test_close_out_matrix.py` alone is 41 s.
- Every shard still collects the whole suite and then deselects, so imports are as today.
- Without `--shard`, pytest behaves exactly as now. The local gate does not change.

**No new dependency.** pytest hooks, `coverage combine` and `zlib` cover it. `pytest-split` and
`pytest-xdist` were not needed. No `pip-audit` change.

**The shard job, `backend-test-shard`.** Today's job with a matrix. Every step stays, including
`migrate` and `makemigrations --check`. pytest runs with `--cov-report= --cov-fail-under=0`, because
one shard cannot meet the floor alone, and writes the ids that actually ran (`--ran-file`). The
coverage data and that list are uploaded as an artifact.

**The aggregator, `backend-test`.** The same shape as the `e2e` aggregator: skipped only when the
shards were skipped, otherwise red unless all of these hold.

1. Every shard's result is `success`.
2. The ids that ran, over all shards, equal a full collection the aggregator makes itself with plain
   `pytest --collect-only` (no `--shard`, no database). A missing, extra or repeated id fails with
   the id named, and so does an empty list. This is a separate process on a separate runner, so a
   mistake in the sharding code cannot also hide it.
3. `coverage report` on the combined data meets `fail_under` from `backend/pyproject.toml`. The
   floor and its place do not change.

`record-verified-tree`, `deploy-staging`, `deploy-outcome` and branch protection keep needing
`backend-test` and are not edited.

**`transaction=True` tests.** There are 21, and each flushes every table when it ends.

- pytest-django already orders a run: ordinary database tests, then the transactional ones, then
  tests with no database. The shard filter runs after that ordering and keeps it, so inside any
  shard no ordinary database test runs after a flush.
- What is left is one transactional test after another. All 21 were run in order, in reverse, and
  one at a time on an already flushed database. One failed:
  `messaging/tests/test_services.py::test_two_simultaneous_opens_make_one_chat` needs a subject the
  migrations seed, and passes today only because it is always first. This unit fixes it: `assign()`
  in messaging's test `conftest.py` uses `get_or_create`. With that, the reverse order passes.
- pytest-django's `serialized_rollback=True` was tried and rejected: after another test's flush it
  fails on duplicate content types.

**What becomes public.** The meta repository's artifacts are public. These hold test ids, file paths
and line numbers, which the job log already prints. No source code.

## User flow

- **A developer** opens a PR and sees four `backend-test (shard N/4)` checks and `backend-test`. A
  failing test is red in its shard's log. Low coverage, or a test that did not run, is red in
  `backend-test`, which prints the coverage table or the ids.
- **Re-run failed jobs** works: the passing shards' artifacts from the first attempt are reused.
- **Locally:** `pytest` as today, or `pytest --create-db --shard=2/4` to reproduce one shard.

## Data model delta / API delta / Frontend

None. No migration.

## Module boundaries

Backend test code (`conftest.py`, `tests/`), one meta workflow, one meta script. No application
code, no import-linter change.

## Out of scope

- Speeding up slow tests, or sharing the installed environment between jobs.
- Moving or rewriting `reseed_after_transactional_flush`.
- The floor (dec-floor-ownership) and the local gate script.
- `backend-lint` and the e2e shards.

## Test plan

Each check is shown red with its cause in place.

- **Backend unit tests:** the shard function (every id in exactly one shard, a pinned id keeps its
  shard, bad values refused) and real pytest runs on a small sample (the shards partition it, order
  is kept, the ran-file lists what ran, no option means no change).
- **The list checker's own tests**, run by the aggregator before it is trusted: equal lists pass; a
  missing, extra, repeated or empty list fails.
- **The order-dependent test** passes after another transactional test.
- **On the PR's own CI run:** four green shards under 7 minutes each, `backend-test` green, and the
  combined coverage within 0.05 points of the last single run on `master`.
- **e2e: none.** No user-facing behaviour.
- **Not covered:** a transactional test added later that relies on an earlier one. It would fail
  visibly in its shard, as it would in one job today; the runbook gives the rule and the check.

## Open questions

None.
