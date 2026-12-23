---
spec: ../specs/2026-12-23-ci-backend-test-shards-design.md
status: approved
---

Branch `feat/ci-backend-test-shards` in backend and meta. No migration, no dependency change. The
backend worktree exists, is clean, and needs `origin/main` merged first.

## Steps

### Backend

1. [x] **The order-dependent test.** See it red:
   `backend-gate.sh <wt> kaleem/platform/tests/test_events_publish.py::test_outside_atomic_raises
   kaleem/messaging/tests/test_services.py::test_two_simultaneous_opens_make_one_chat` (in that
   order; `Subject.DoesNotExist`). Then in `kaleem/messaging/tests/conftest.py`, `assign()`:
   `subject, _ = Subject.objects.get_or_create(slug=subject_slug)`, with a comment saying why.
   Do not import scheduling's `reseed_after_transactional_flush`: `lint-imports` refuses it.
2. [x] **The shard function.** `tests/test_sharding.py` first, then `tests/sharding.py`:
   `parse_shard("2/4") -> (2, 4)` and `in_shard(nodeid, index, total)`, using
   `zlib.crc32(nodeid.encode())` (never `hash()`, which differs per process).
   - every id of a few hundred samples, some non-ASCII, is in exactly one of four shards;
   - one pinned id has a pinned shard;
   - `0/4`, `5/4`, `1/0`, `x/4`, `4` and an empty string are refused.
3. [x] **The options.** In `tests/test_sharding.py`, subprocess runs in the style of
   `tests/test_marker_deselection.py`, on `signaling/tests/test_tokens.py` (no database):
   - the four `--shard=N/4 --collect-only -q` lists partition the plain list, each in its order;
   - `--ran-file` holds exactly the ids that ran;
   - a bad `--shard` exits with a usage error, not a traceback.

   Then in the root `conftest.py`: `pytest_addoption` (`--shard`, `--ran-file`);
   `pytest_collection_modifyitems` with **`trylast=True`**, so it runs after pytest-django's ordering
   and the `-m` filter, reporting through `pytest_deselected`; `pytest_runtest_logfinish` collects
   ids and `pytest_sessionfinish` writes them, one per line.
   Mutations, each red: `% total` replaced by `% (total + 1)`; `--ran-file` writing the selected ids
   without running them (use a run stopped by `--maxfail`, or assert on a deselected id).
4. [x] One paragraph in the `pyproject.toml` coverage comment: CI measures in shards and combines;
   the floor is compared with the combined figure. `fail_under` is not touched.

### Meta

5. [x] **The list checker.** `.github/scripts/test-check-test-shards.sh` first, then
   `check-test-shards.sh <full-list> <ran-file>...`: refuse an empty or missing full list, no ran
   files, or any empty ran file; then compare `LC_ALL=C sort` of both sides with `diff`, without
   `uniq`, so a repeated id fails too. Print the differing ids and the count per shard.
   Cases: equal; missing id; extra id; id in two shards; empty shard; empty full list; no files; ids
   with spaces. Mutations: `sort -u` turns the repeated-id case red; dropping the empty-file check
   turns that case red.
6. [x] **`ci.yml`.** Rename today's job to `backend-test-shard` and add the aggregator:

   ```yaml
   backend-test-shard:
     name: backend-test (shard ${{ matrix.shard }}/${{ strategy.job-total }})
     timeout-minutes: 15
     strategy: { fail-fast: false, matrix: { shard: [1, 2, 3, 4] } }
     # needs, if, services, env and every step before the tests: unchanged
       - name: Run this shard's tests with coverage
         env:
           COVERAGE_FILE: coverage.${{ matrix.shard }}   # no leading dot: hidden files are not uploaded
         run: >-
           pytest --shard=${{ matrix.shard }}/${{ strategy.job-total }}
           --ran-file=ran-${{ matrix.shard }}.txt
           --cov=kaleem --cov=signaling --cov=inbox --cov-report= --cov-fail-under=0 -v
       - uses: actions/upload-artifact@v7
         with:
           name: backend-shard-${{ matrix.shard }}
           path: |
             backend/coverage.${{ matrix.shard }}
             backend/ran-${{ matrix.shard }}.txt
           if-no-files-found: error
           overwrite: true          # a re-run of this shard replaces its artifact
           retention-days: 7

   backend-test:
     needs: backend-test-shard
     if: always() && needs.backend-test-shard.result != 'skipped'
     timeout-minutes: 8
   ```

   Aggregator steps: every shard is `success` (as in `e2e`); checkout with submodules; Python 3.13;
   `pip install -r requirements/local.txt` (the same coverage version as the shards, and what
   collection needs); `test-check-test-shards.sh`; `pytest --collect-only -q > collected.txt`, then
   `sed -n '/^$/q;p'` into the full list; `actions/download-artifact` with
   `pattern: backend-shard-*` and `merge-multiple: true`; `check-test-shards.sh`;
   `coverage combine --keep` on the four files; `coverage report`.
   - `DATABASE_URL` only has to parse. No services, no PDF libraries (they are imported lazily).
   - Write the collection to a file before `sed`. A pipe would hide a collection error.
   - Keep the comment on `--cov=` versus a bare `--cov`, move the floor comment to the aggregator,
     and replace the old 20-minute note.
   - Do not edit `record-verified-tree`, `deploy-staging` or `deploy-outcome`.
7. [x] **`docs/runbook/ci.md`:** a short section: reading a red `backend-test`, reproducing a shard
   (`--create-db`, because a shard can end on a flushed database), changing the shard count (the
   matrix only), and the rule for a new `transaction=True` test: it creates or reseeds the rows it
   needs, checked by running it after another transactional test.
8. [ ] For the conductor at landing: backend merges first (the options do nothing until used), then
   the meta PR pins it with the workflow change. ci.yml units merge one at a time.

## As built

- Step 2 pins four ids, one per shard: with one, a change to the built-in `hash()` passed by luck
  one time in four.
- Step 3's "selected but not run" case uses `--collect-only`, which needs no failing sample.
- Step 5's tests close stdin: without its no-files guard the checker would wait for input rather
  than fail.
- The coverage step names one data file for each shard list, so missing data is an error.
- Local run of the four shards: 9,014 tests together, the same as one full run; combined
  coverage 99.27%, as the full run, over the same 17,337 statements (one line apart).

## Risks

| Risk | Answer |
| --- | --- |
| A test silently stops running | The aggregator compares what ran with its own full collection |
| The combined coverage reads differently | Prototype: same to two decimals, one line apart. The margin over the 97.8 floor is 1.49 points |
| Node ids differ between runners | Two collections in separate processes were identical. A future unstable id (a set or a clock in `parametrize`) turns the check red and names it |
| A hidden dependence between tests | Four shards passed; the 21 transactional tests passed in order, in reverse and alone, after step 1 |
| An artifact upload or download fails | The aggregator is red. Re-run failed jobs |
| A re-run more than 7 days later finds no artifacts | Red, never green. Re-run all jobs |
| A shard passes 7 minutes | Add a number to the matrix |

## Verification

- `backend-gate.sh <wt> <file>` during the loop, then the full gate (all tests in one run, floor
  enforced): it proves plain `pytest` is unchanged.
- All four shards once through the gate, then `coverage combine` and `coverage report`, compared with
  the full gate's total. The gate script takes only pytest arguments, so call its compose file
  directly with a separate `GATE_PROJECT` per shard, two at a time at most.
- `bash .github/scripts/test-check-test-shards.sh`, and a YAML parse of `ci.yml`.
- **On the PR's run:** the acceptance figures in the spec's test plan, and a skipped `backend-test`
  on the next docs-only PR.
- No e2e, no staging check, no coverage floor edit.
